// lib/helpers.js — دوال مساعدة منقولة حرفياً من server.js (calculateDistance, toRad, ...)
function calculateDistance(lat1, lng1, lat2, lng2) {
  const R = 6371;
  const dLat = toRad(lat2 - lat1);
  const dLng = toRad(lng2 - lng1);
  
  const a =
    Math.sin(dLat / 2) * Math.sin(dLat / 2) +
    Math.cos(toRad(lat1)) *
      Math.cos(toRad(lat2)) *
      Math.sin(dLng / 2) *
      Math.sin(dLng / 2);
  
  const c = 2 * Math.atan2(Math.sqrt(a), Math.sqrt(1 - a));
  return R * c;
}

function toRad(deg) {
  return (deg * Math.PI) / 180;
}


function calculateDistanceWithStops(pickup, destination, stops) {
  
  
  let totalDistance = calculateDistance(
    pickup.lat, pickup.lng,
    destination.lat, destination.lng
  );
  
  let currentPoint = pickup;
  for (const stop of stops) {
    totalDistance += calculateDistance(
      currentPoint.lat, currentPoint.lng,
      stop.lat, stop.lng
    );
    currentPoint = stop;
  }
  
  totalDistance += calculateDistance(
    currentPoint.lat, currentPoint.lng,
    destination.lat, destination.lng
  );
  
  return totalDistance;
}

function estimateDuration(distanceKm) {
  
  return Math.ceil((distanceKm / 40) * 60); 
}

function calculateFare(distance, duration, settings) {
  const baseFare = settings.baseFare || 2000;
  const perKm = settings.perKm || 500;
  const perMinute = settings.perMinute || 50;
  
  let fare = baseFare + (distance * perKm) + (duration * perMinute);
  
  if (settings.isRush) {
    fare *= 1.5; 
  }
  
  if (settings.isPlusTrip) {
    fare *= 1.3; 
  }
  
  return Math.round(fare);
}

module.exports = { calculateDistance, toRad, calculateDistanceWithStops, estimateDuration, calculateFare };
