const mongoose = require('mongoose');




const AppSettingsSchema = new mongoose.Schema({
  _id: { type: String, default: 'app_pricing' },
  
  
  pricing: {
    baseFare: { type: Number, default: 0, required: true },
    perKmRate: { type: Number, default: 750, required: true },
    minimumFare: { type: Number, default: 1500, required: true },
    maximumFare: { type: Number, default: 100000, required: true },
  },
  
  
  surcharges: {
    plusTrip: { type: Number, default: 500, required: true },
    roundTripPercentage: { type: Number, default: 50, required: true },
    additionalStop: { type: Number, default: 500, required: true },
    waitingPerMinute: { type: Number, default: 100, required: true },
    rushHour: { type: Number, default: 1500, required: true },
    urgentMode: { type: Number, default: 2000, required: true },
    
    multiStopRates: {
      type: [{
        stopNumber: { type: Number },          
        perKmRate:  { type: Number },          
        discountPct:{ type: Number, default: 0 }, 
      }],
      default: [],
    },
  },
  
  
  commission: {
    thresholdIqD: { type: Number, default: 10000, required: true },
    belowThreshold: { type: Number, default: 10, required: true }, 
    aboveThreshold: { type: Number, default: 8, required: true },  
    minimumIqD: { type: Number, default: 500, required: true },
    maximumIqD: { type: Number, default: 5000, required: true },
  },
  
  
  driver: {
    debtLimitIqD: { type: Number, default: 50000, required: true },
    autoRushEnabled: { type: Boolean, default: false },
    autoRushThreshold: { type: Number, default: 5 },
    maxCancellationsBeforeBan: { type: Number, default: 3 },
    banDurationHours: { type: Number, default: 24 },
  },
  
  
  geography: {
    supportedGovernorates: { type: [String], default: ['البصرة'] },
    customRates: { type: Map, of: Number, default: new Map() },
  },
  
  
  system: {
    isActive: { type: Boolean, default: true },
    lastUpdated: { type: Date, default: Date.now },
    updatedBy: { type: String, default: 'system' },
  },
  
  latestAppVersion: { type: String, default: '1.0.0' },
  isUpdateMandatory: { type: Boolean, default: false },
  playStoreUrl: { type: String, default: '' },
  iosStoreUrl: { type: String, default: '' },
}, { timestamps: true, strict: false });


AppSettingsSchema.methods.toLegacyFormat = function() {
  return {
    id: this._id,
    _id: this._id,
    baseFare: this.pricing?.baseFare || 2000,
    pricePerKm: this.pricing?.perKmRate || 750,
    perKmRate: this.pricing?.perKmRate || 750,   
    minimumFare: this.pricing?.minimumFare || 1500,
    maximumFare: this.pricing?.maximumFare || 100000,
    
    plusTripFee: this.surcharges?.plusTrip || 1000,                      
    roundTripPercentage: this.surcharges?.roundTripPercentage || 80,
    additionalStopFee: this.surcharges?.additionalStop || 1000,          
    waitingTimeFeePerMinute: this.surcharges?.waitingPerMinute || 50,    
    rushHourExtraFee: this.surcharges?.rushHour || 1500,
    urgentModeExtraFee: this.surcharges?.urgentMode || 2000,
    multiStopRates: this.surcharges?.multiStopRates || [],               
    
    commissionThresholdIqD: this.commission?.thresholdIqD || 5000,
    adminCommissionPercentageBelow: this.commission?.belowThreshold || 10,
    adminCommissionPercentageAbove: this.commission?.aboveThreshold || 20,
    adminCommissionMinIqD: this.commission?.minimumIqD || 250,
    adminCommissionMaxIqD: this.commission?.maximumIqD || 2000,
    
    driverDebtLimitIqD: this.driver?.debtLimitIqD || 15000,
    autoRushEnabled: this.driver?.autoRushEnabled || false,
    autoRushThreshold: this.driver?.autoRushThreshold || 50,
    maxCancellationsBeforeBan: this.driver?.maxCancellationsBeforeBan || 3, 
    banDurationHours: this.driver?.banDurationHours || 24,                  
    
    supportedGovernorates: this.geography?.supportedGovernorates || ['البصرة'],
    governorateRates: Object.fromEntries(this.geography?.customRates || new Map()),
    
    isActive: this.system?.isActive ?? true,
    lastUpdated: this.system?.lastUpdated || new Date(),
    updatedBy: this.system?.updatedBy || 'system',
    latestAppVersion: this.latestAppVersion || '1.0.0',
    isUpdateMandatory: this.isUpdateMandatory || false,
    playStoreUrl: this.playStoreUrl || '',
    iosStoreUrl: this.iosStoreUrl || '',
  };
};


AppSettingsSchema.statics.fromLegacyFormat = function(legacy) {
  
  const getVal = (newKey, oldKey, fallback) => {
    if (legacy[newKey] !== undefined) return legacy[newKey];
    if (oldKey && legacy[oldKey] !== undefined) return legacy[oldKey];
    return fallback;
  };

  return {
    _id: legacy.id || legacy._id || 'app_pricing',
    pricing: {
      baseFare: getVal('baseFare', null, 2000),
      perKmRate: getVal('pricePerKm', 'perKmRate', 800), 
      minimumFare: getVal('minimumFare', null, 3000),
      maximumFare: getVal('maximumFare', null, 100000),
    },
    surcharges: {
      plusTrip: getVal('plusTripFee', 'plusTripSurcharge', 1000),
      roundTripPercentage: getVal('roundTripPercentage', null, 80),
      additionalStop: getVal('additionalStopFee', 'additionalStopCost', 1000),
      waitingPerMinute: getVal('waitingTimeFeePerMinute', 'waitingMinuteCost', 50),
      rushHour: getVal('rushHourExtraFee', null, 1500),
      urgentMode: getVal('urgentModeExtraFee', null, 2000),
      multiStopRates: legacy.multiStopRates || [],
    },
    commission: {
      thresholdIqD: getVal('commissionThresholdIqD', null, 5000),
      belowThreshold: getVal('adminCommissionPercentageBelow', null, 10),
      aboveThreshold: getVal('adminCommissionPercentageAbove', null, 20),
      minimumIqD: getVal('adminCommissionMinIqD', null, 250),
      maximumIqD: getVal('adminCommissionMaxIqD', null, 2000),
    },
    driver: {
      debtLimitIqD: getVal('driverDebtLimitIqD', null, 15000),
      autoRushEnabled: getVal('autoRushEnabled', null, false),
      autoRushThreshold: getVal('autoRushThreshold', null, 50),
      maxCancellationsBeforeBan: getVal('maxCancellationsBeforeBan', null, 3), 
      banDurationHours: getVal('banDurationHours', null, 24),                  
    },
    geography: {
      supportedGovernorates: legacy.supportedGovernorates || ['البصرة'],
      customRates: new Map(Object.entries(legacy.governorateRates || {})),
    },
    system: {
      isActive: legacy.isActive !== undefined ? legacy.isActive : true,
      lastUpdated: new Date(),
      updatedBy: legacy.updatedBy || 'Admin',
    },
    latestAppVersion: legacy.latestAppVersion ?? '1.0.0',
    isUpdateMandatory: legacy.isUpdateMandatory ?? false,
    playStoreUrl: legacy.playStoreUrl ?? '',
    iosStoreUrl: legacy.iosStoreUrl ?? '',
  };
};

module.exports = mongoose.models.AppSettings || mongoose.model('AppSettings', AppSettingsSchema);
