

const express = require('express');
const router = express.Router();
const mongoose = require('mongoose');
const G = require('./middleware/trip_security_guard');


router.post('/api/trips/:id/request-destination-change', G.riderOnly((r) => r.params.id), async (req, res) => {
  try {
    const { id: tripId } = req.params;
    const { newDestination, newFare } = req.body;
    
    const Trip = mongoose.model('Trip');
    const trip = await Trip.findById(tripId);
    
    if (!trip) {
      return res.status(404).json({ error: 'Trip not found' });
    }
    
    
    if (trip.status !== 'in_progress') {
      return res.status(400).json({ 
        error: 'Can only change destination during active trip' 
      });
    }
    
    
    trip.pendingDestinationChange = {
      newDestination,
      newFare,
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
        newFare,
      });
    }
    
    res.json({ 
      success: true, 
      message: 'Request sent to driver',
      pendingChange: trip.pendingDestinationChange 
    });
  } catch (error) {
    console.error('❌ Error requesting destination change:', error);
    res.status(500).json({ error: error.message });
  }
});


router.post('/api/trips/:id/respond-destination-change', G.driverOnly((r) => r.params.id), async (req, res) => {
  try {
    const { id: tripId } = req.params;
    const { approved } = req.body;
    
    const Trip = mongoose.model('Trip');
    const trip = await Trip.findById(tripId);
    
    if (!trip) {
      return res.status(404).json({ error: 'Trip not found' });
    }
    
    if (!trip.pendingDestinationChange) {
      return res.status(400).json({ error: 'No pending change request' });
    }
    
    let message = '';
    
    if (approved) {
      
      trip.destinationLocation = trip.pendingDestinationChange.newDestination;
      trip.fare = trip.pendingDestinationChange.newFare;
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
    res.status(500).json({ error: error.message });
  }
});

module.exports = router;
