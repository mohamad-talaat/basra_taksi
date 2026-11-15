

const express = require('express');
const router = express.Router();
const mongoose = require('mongoose');
const G = require('./middleware/trip_security_guard');
const fareCalc = require('./lib/fare_calc');
const { toIqd } = require('./lib/payment_ledger');
const { urgentFeeFromSettings } = require('./lib/trip_rush_routes');

// Payment started / trip over → no more route or fare changes (plan + lock are written by processTripPayment).
const isLocked = (trip) =>
  ['completed', 'cancelled'].includes(trip.status) ||
  trip.get('paymentStatus') === 'paid' ||
  trip.get('paymentLock') === true ||
  !!trip.get('paymentPlan');

// Server fare for a changed destination (same authority as /update-destination). null → pricing unavailable.
async function quoteFor(trip, dest, clientKm) {
  let settings;
  try {
    settings = await mongoose.model('AppSettings').findById('app_pricing').lean();
  } catch (e) {
    console.warn('[FARE] pricing settings unavailable:', e.message);
    return null;
  }
  return fareCalc.quoteTripFare({
    settings,
    pickup: fareCalc.cleanPoint(trip.pickupLocation),
    dest,
    stops: fareCalc.cleanStops(trip.additionalStops),
    clientKm,
    waitingMinutes: fareCalc.clampWaiting(trip.waitingTime),
    trip: { isPlusTrip: trip.isPlusTrip, isRoundTrip: trip.isRoundTrip, discountAmount: trip.discountAmount, fare: trip.fare },
    urgentFee: trip.isRush ? urgentFeeFromSettings(settings) : 0,
  });
}


router.post('/api/trips/:id/request-destination-change', G.riderOnly((r) => r.params.id), async (req, res) => {
  try {
    const { id: tripId } = req.params;
    const { newFare, estimatedDistance } = req.body;
    const newDestination = fareCalc.cleanPoint(req.body.newDestination);
    if (!newDestination) {
      return res.status(400).json({ error: 'Invalid destination' });
    }
    
    const Trip = mongoose.model('Trip');
    const trip = await Trip.findById(tripId).select('+paymentPlan');
    
    if (!trip) {
      return res.status(404).json({ error: 'Trip not found' });
    }
    
    
    if (trip.status !== 'in_progress') {
      return res.status(400).json({ 
        error: 'Can only change destination during active trip' 
      });
    }
    if (isLocked(trip)) {
      return res.status(409).json({ error: 'Trip can no longer be modified' });
    }
    
    // The client fare is a hint only: the server price wins (FARE_SERVER_AUTHORITY=0 restores the legacy behaviour).
    const quote = await quoteFor(trip, newDestination, estimatedDistance);
    const currentFare = toIqd(trip.fare);
    const clientFare = toIqd(newFare);
    let serverFare;
    if (!quote) serverFare = currentFare;
    else if (fareCalc.serverAuthority()) serverFare = quote.fare;
    else serverFare = Math.max(clientFare || quote.fare, currentFare);
    if (quote && clientFare > 0 && !fareCalc.isWithinTolerance(clientFare, serverFare)) {
      console.warn(`[FARE-CORRECTED] request-dest trip=${tripId} client=${clientFare} server=${serverFare} notes=${quote.notes.join('|') || '-'}`);
    }
    
    trip.pendingDestinationChange = {
      newDestination,
      newFare: serverFare,
      newDistance: quote ? quote.distanceKm : undefined,
      requestedAt: new Date(),
      status: 'pending',
    };
    await trip.save();
    
    
    if (global.io) {
      global.io.to(trip.driverId.toString()).emit('destination_change_request', {
        tripId: trip._id,
        newDestination,
        oldDestination: trip.destinationLocation,
        oldFare: trip.fare,
        newFare: serverFare,
      });
    }
    
    res.json({ 
      success: true, 
      message: 'Request sent to driver',
      pendingChange: trip.pendingDestinationChange 
    });
  } catch (error) {
    console.error('❌ Error requesting destination change:', error);
    res.status(500).json({ error: 'Failed to request destination change' });
  }
});


router.post('/api/trips/:id/respond-destination-change', G.driverOnly((r) => r.params.id), async (req, res) => {
  try {
    const { id: tripId } = req.params;
    const approved = req.body.approved === true || req.body.approved === 'true';
    
    const Trip = mongoose.model('Trip');
    const trip = await Trip.findById(tripId).select('+paymentPlan');
    
    if (!trip) {
      return res.status(404).json({ error: 'Trip not found' });
    }
    
    if (!trip.pendingDestinationChange) {
      return res.status(400).json({ error: 'No pending change request' });
    }
    if (isLocked(trip)) {
      return res.status(409).json({ error: 'Trip can no longer be modified' });
    }
    
    let message = '';
    
    if (approved) {
      // Re-derive the fare at approval time: the stored pending value is never trusted blindly.
      const pending = trip.pendingDestinationChange;
      const dest = fareCalc.cleanPoint(pending.newDestination);
      if (!dest) return res.status(409).json({ error: 'Pending destination is invalid' });
      const quote = await quoteFor(trip, dest, pending.newDistance);
      let newFare = toIqd(pending.newFare);
      if (quote && fareCalc.serverAuthority() && !fareCalc.isWithinTolerance(newFare, quote.fare)) {
        console.warn(`[FARE-CORRECTED] respond-dest trip=${tripId} stored=${newFare} server=${quote.fare}`);
        newFare = quote.fare;
      }
      newFare = Math.max(newFare, toIqd(trip.fare));
      if (newFare <= 0) return res.status(409).json({ error: 'Pending fare is invalid' });
      
      trip.destinationLocation = dest;
      trip.fare = newFare;
      // Payment reads originalFare for commission/driver earnings: keep originalFare = fare + discount.
      if (toIqd(trip.originalFare) > 0) trip.originalFare = newFare + toIqd(trip.discountAmount);
      trip.destinationChanged = true;
      message = 'Destination updated successfully';
    } else {
      message = 'Destination change rejected';
    }
    
    
    trip.pendingDestinationChange = undefined;
    await trip.save();
    
    
    if (global.io) {
      global.io.to(trip.riderId.toString()).emit('destination_change_response', {
        tripId: trip._id,
        approved,
        newFare: approved ? trip.fare : null,
      });
    }
    
    res.json({ 
      success: true, 
      approved,
      message,
      trip 
    });
  } catch (error) {
    console.error('❌ Error responding to destination change:', error);
    res.status(500).json({ error: 'Failed to respond to destination change' });
  }
});

module.exports = router;
