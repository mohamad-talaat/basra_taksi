'use strict';

const isTruthy = (value) => value === true || value === 'true';

/** Title/body shown by the native heads-up / full-screen notification on the driver's phone. */
function buildNewTripNotification(tripData) {
  const pickup = tripData.pickupAddress || tripData.pickupLocation?.address || 'موقع الراكب';
  const fare = Math.round(Number(tripData.fare) || 0);
  const fareText = fare > 0 ? ` • الأجرة: ${fare} د.ع` : '';

  return {
    title: isTruthy(tripData.isRush) ? '⚡ طلب رحلة مستعجلة' : '🚖 طلب رحلة جديد',
    body: `من: ${pickup}${fareText}`,
  };
}

module.exports = { buildNewTripNotification };
