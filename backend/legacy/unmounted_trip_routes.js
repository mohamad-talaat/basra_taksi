// legacy/unmounted_trip_routes.js — كانت معرّفة بعد معالج 404 (غير قابلة للوصول أصلاً). محفوظة للمرجع فقط، لا تُربط.
// إن أردت تفعيلها: انقلها إلى routes/ وأضف requireTripRole(['rider','driver'])
module.exports = function register(ctx) {
  const { app, models } = ctx;



app.patch('/api/trips/:id/status', async (req, res) => {
  try {
    const { status } = req.body;
    
    
    const validStatuses = ['pending', 'accepted', 'driver_arrived', 'in_progress', 'completed', 'cancelled'];
    
    if (!status || !validStatuses.includes(status)) {
      return res.status(400).json({ 
        error: 'Invalid status', 
        validStatuses 
      });
    }
    
    const trip = await models.Trip.findOneAndUpdate(
      { $or: [{ _id: req.params.id }, { tripCode: req.params.id }] },
      { 
        status,
        updatedAt: new Date(),
        ...(status === 'driver_arrived' && { arrivedAt: new Date() }),
        ...(status === 'in_progress' && { startedAt: new Date() }),
        ...(status === 'completed' && { completedAt: new Date() }),
      },
      { new: true, runValidators: true }
    );
    
    if (!trip) {
      return res.status(404).json({ error: 'Trip not found' });
    }
    
    
    if (status === 'driver_arrived' && trip.riderId) {
      notificationService.sendToUser(
        trip.riderId,
        {
          title: 'السائق وصل!',
          body: 'السائق في انتظارك الآن',
        },
        {
          type: 'driver_arrived',
          tripId: trip._id.toString(),
        }
      ).catch(err => console.error('Notification error:', err));
    }
    
    
    io.to(trip._id.toString()).emit('trip_status_changed', {
      tripId: trip._id.toString(),
      status,
      timestamp: Date.now(),
    });
    
    
    if (redisManager.isConnected) {
      await redisManager.client.del(`trip:${trip._id}`);
    }
    
    console.log(`✅ Trip ${trip._id} status updated to: ${status}`);
    
    res.json({ success: true, trip });
  } catch (error) {
    console.error('❌ Status update error:', error);
    res.status(500).json({ error: error.message });
  }
});


app.patch('/api/trips/:id/edit-location', async (req, res) => {
  try {
    const { pickupLocation, destinationLocation, additionalStops, riderId } = req.body;
    
    
    const trip = await models.Trip.findOne({
      $or: [{ _id: req.params.id }, { tripCode: req.params.id }]
    });
    
    if (!trip) {
      return res.status(404).json({ error: 'Trip not found' });
    }
    
    
    if (trip.riderId !== riderId) {
      return res.status(403).json({ error: 'Unauthorized' });
    }
    
    
    if (!['pending', 'accepted', 'driver_arrived'].includes(trip.status)) {
      return res.status(400).json({ 
        error: 'Cannot edit trip in current status',
        currentStatus: trip.status
      });
    }
    
    
    const newPickup = pickupLocation || trip.pickupLocation;
    const newDestination = destinationLocation || trip.destinationLocation;
    const newStops = additionalStops || trip.additionalStops || [];
    
    
    const newDistance = calculateDistanceWithStops(newPickup, newDestination, newStops);
    const newDuration = estimateDuration(newDistance);
    
    
    const settings = await AppSettings.get();
    const newFare = calculateFare(newDistance, newDuration, {
      baseFare: settings.baseFare,
      perKm: settings.perKmRate,
      perMinute: settings.perMinuteRate,
      isRush: trip.isRush,
      isPlusTrip: trip.isPlusTrip,
    });
    
    
    const updatedTrip = await models.Trip.findOneAndUpdate(
      { _id: trip._id },
      {
        pickupLocation: newPickup,
        destinationLocation: newDestination,
        additionalStops: newStops,
        distance: newDistance,
        estimatedDuration: newDuration,
        fare: newFare,
        oldFare: trip.fare, 
        wasEdited: true,
        editedAt: new Date(),
        updatedAt: new Date(),
      },
      { new: true }
    );
    
    
    if (trip.driverId) {
      notificationService.sendToUser(
        trip.driverId,
        {
          title: 'تعديل على الرحلة',
          body: `تم تعديل الوجهة - الأجرة الجديدة: ${newFare} د.ع`,
        },
        {
          type: 'trip_edited',
          tripId: trip._id.toString(),
          oldFare: trip.fare,
          newFare,
          newDistance,
        }
      ).catch(err => console.error('Notification error:', err));
    }
    
    
    io.to(trip._id.toString()).emit('trip_edited', {
      tripId: trip._id.toString(),
      newPickup,
      newDestination,
      newFare,
      newDistance,
      timestamp: Date.now(),
    });
    
    console.log(`✅ Trip ${trip._id} edited - New fare: ${newFare}`);
    
    res.json({ 
      success: true, 
      trip: updatedTrip,
      changes: {
        oldFare: trip.fare,
        newFare,
        fareChange: newFare - trip.fare,
        distanceChange: newDistance - trip.distance,
      }
    });
  } catch (error) {
    console.error('❌ Trip edit error:', error);
    res.status(500).json({ error: error.message });
  }
});
};
