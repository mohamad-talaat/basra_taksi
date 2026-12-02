const mongoose = require('mongoose');




const UserSchema = new mongoose.Schema({
  _id: { type: String, required: true },
  uid: { type: String, required: true, unique: true, index: true },
  name: { type: String, required: true },
  email: String,
  phone: { type: String },
  userType: { type: String, enum: ['rider', 'driver'], required: true, index: true },
  
  profileImage: String,
  fcmToken: { type: String, index: { sparse: true } },
  balance: { type: Number, default: 0 },
  // idempotency markers for trip payments (last 25 tripIds whose balance effect was applied) - internal, hidden by default
  paidTrips: { type: [String], select: false, default: undefined },
  
  isActive: { type: Boolean, default: true, index: true },
  isApproved: { type: Boolean, default: false, index: true },
  isBanned: { type: Boolean, default: false, index: true },
  isBlocked: { type: Boolean, default: false, index: true },
  isSuspended: { type: Boolean, default: false, index: true },
  isVerified: { type: Boolean, default: false },
  isOnline: { type: Boolean, default: false, index: true },
  isAvailable: { type: Boolean, default: true },

  
  isCommissionExempt: { type: Boolean, default: false, index: true },
  commissionExemptUntil: { type: Date, default: null },
  stickerStatus: { type: String, enum: ['none', 'pending', 'approved', 'rejected', 'refused'], default: 'none' },
  stickerImageUrl: { type: String, default: null },
  stickerSubmittedAt: { type: Date, default: null },
  stickerApprovedAt: { type: Date, default: null },
  stickerApprovedBy: { type: String, default: null },
  stickerRejectionReason: { type: String, default: null },
  
  currentLat: Number,
  currentLng: Number,
  geohash: { type: String, index: true },
  lastLocationUpdate: Date,
  lastSeen: { type: Date },   // الفهرس معرَّف أسفل بـ UserSchema.index({ lastSeen: -1 }) (تعريفه هنا أيضاً كان يسبب تحذير Duplicate schema index)
  lastTokenUpdate: Date,
  
  riderType: String,
  paymentMethod:String,
  vehicleType: String,
  carColor: String,
  carModel: String,
  carImage: String,
  vehicleYear: Number,
  plateLetter: String,
  provinceCode: String,
  provinceName: String,
  emergencyContact: String,
  
  drivingLicenseImage: String,
  drivingLicenseImageBack: String,
  nationalIdImage: String,
  nationalIdImageBack: String,
  vehicleRegistrationImageFront: String,
  vehicleRegistrationImageBack: String,
  ownershipDocumentImage: String,
  
  isVehicleOwned: { type: Boolean, default: false },
  isProfileComplete: { type: Boolean, default: false },
  isEditing: { type: Boolean, default: false },
  
  status: String,
  approvedAt: Date,
  approvedBy: String,
  submittedForApprovalAt: Date,
  lastUpdatedAt: Date,
  updatedBy: String,
  
  totalTrips: { type: Number, default: 0 },
  averageRating: { type: Number, default: 0 }
}, { timestamps: true, strict: false });

UserSchema.index({ userType: 1, isActive: 1, isApproved: 1 });
UserSchema.index({ userType: 1, isOnline: 1, isAvailable: 1 });
UserSchema.index({ geohash: 1, isOnline: 1 });
// PERFORMANCE FIX: the hot-path nearby-drivers query in advanced_features.js
// (findBestDriver) actually filters on the NESTED 'additionalData.isOnline'
// and 'additionalData.isAvailable' fields (kept live by the
// /api/drivers/:driverId/status and /heartbeat endpoints) — NOT the
// top-level isOnline/isAvailable fields above, which are effectively dead
// for this query. Without this index, Mongo can only use the `geohash`
// prefix and must then scan+filter every matching-geohash document in
// memory for the additionalData fields, which is a major contributor to
// slow /api/drivers/nearby responses (and therefore to the map feeling
// frozen on launch while it waits on this call).
UserSchema.index({ geohash: 1, 'additionalData.isOnline': 1, 'additionalData.isAvailable': 1 });

UserSchema.index({ lastSeen: -1 });
UserSchema.index({ createdAt: -1 });
UserSchema.index({ 'currentLat': 1, 'currentLng': 1, 'isOnline': 1 });




const TripSchema = new mongoose.Schema({
  _id: { type: String, required: true },
  tripCode: { type: String, unique: true, sparse: true },
  riderId: { type: String, required: true, index: true },
  driverId: { type: String, index: true },
  status: { type: String, index: true },
  pickupLocation: { lat: Number, lng: Number, address: String },
  destinationLocation: { lat: Number, lng: Number, address: String },
  fare: Number,
  distance: Number,
  paymentMethod: { type: String, default: 'cash' },
  driverLocation: { lat: Number, lng: Number },
  lastLocationUpdate: Date,
  nearbyDriverIds: [String],
  
  
  riderType: { type: String, default: 'regularTaxi' },
  tripType: { type: String, default: 'taxi' },
  isPlusTrip: { type: Boolean, default: false },
  isRoundTrip: { type: Boolean, default: false },
  waitingTime: { type: Number, default: 0 },
  // Set when the driver approves a route change that altered the waiting time: the rider gets exactly one such edit.
  waitingTimeEdited: { type: Boolean, default: false },
  // Live-share token (routes/trip_share_routes.js): hidden from every normal query, read only with .select('+shareToken').
  shareToken: { type: String, select: false, index: true, sparse: true },
  additionalStops: [{
    id: String,
    location: { lat: Number, lng: Number },
    address: String,
    stopNumber: Number,
    segmentDistanceKm: Number // destination → stop road km; later route edits price the removed / moved stop from it
  }],
  isRush: { type: Boolean, default: false },
  riderName: String,
  riderPhone: String,
  driverName: String,
  estimatedDuration: Number,
  notes: String,
  discountCode: String,
  promoCode: String,
  discountAmount: { type: Number, default: 0 },
  
  originalFare: { type: Number, default: null },
  
  
  destinationChanged: { type: Boolean, default: false },
  destinationChangedAt: Date,
  driverApproved: Boolean,
  pendingChanges: mongoose.Schema.Types.Mixed
}, { timestamps: true, strict: false });

TripSchema.index({ riderId: 1, status: 1 });
TripSchema.index({ driverId: 1, status: 1 });
TripSchema.index({ status: 1, createdAt: -1 });




const AdminSchema = new mongoose.Schema({
  _id: { type: String, required: true },
  uid: { type: String, unique: true, sparse: true },
  email: { type: String, required: true, unique: true },
  password: { type: String, required: true },
  name: { type: String, default: 'Admin' },
  role: { type: String, default: 'admin' },
  permissions: { type: [String], default: ['*'] },
  token: String,
  lastLogin: Date,
  SessionCreatedAt: Date,
  isActive: { type: Boolean, default: true }
}, { timestamps: true, strict: false });




const AppSettingsSchema = new mongoose.Schema({
  _id: { type: String, default: 'app_pricing' },
  
  pricing: {
    baseFare: { type: Number, default: 0 },
    perKmRate: { type: Number, default: 750 },
    minimumFare: { type: Number, default: 1500 },
    maximumFare: { type: Number, default: 100000 },
  },
  surcharges: {
    plusTrip: { type: Number, default: 500 },
    roundTripPercentage: { type: Number, default: 50 },
    additionalStop: { type: Number, default: 500 },
    waitingPerMinute: { type: Number, default: 100 },
    rushHour: { type: Number, default: 1500 },
    urgentMode: { type: Number, default: 2000 },
    extraStopFlatRate: { type: Number, default: 500 },
  },
  commission: {
    thresholdIqD: { type: Number, default: 10000 },
    belowThreshold: { type: Number, default: 10 },
    aboveThreshold: { type: Number, default: 8 },
    minimumIqD: { type: Number, default: 500 },
    maximumIqD: { type: Number, default: 5000 },
  },
  driver: {
    debtLimitIqD: { type: Number, default: 50000 },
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
    baseFare: this.pricing?.baseFare || 2000,
    pricePerKm: this.pricing?.perKmRate || 800,
    minimumFare: this.pricing?.minimumFare || 3000,
    maximumFare: this.pricing?.maximumFare || 100000,
    plusTripFee: this.surcharges?.plusTrip || 1000,
    roundTripPercentage: this.surcharges?.roundTripPercentage || 80,
    additionalStopFee: this.surcharges?.additionalStop || 1000,
    waitingTimeFeePerMinute: this.surcharges?.waitingPerMinute || 50,
    rushHourExtraFee: this.surcharges?.rushHour || 1500,
    urgentModeExtraFee: this.surcharges?.urgentMode || 2000,
    extraStopFlatRate: this.surcharges?.extraStopFlatRate ?? 500,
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
  const getVal = (newKey, oldKey, fallback) => legacy[newKey] ?? legacy[oldKey] ?? fallback;
  return {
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
      extraStopFlatRate: legacy.extraStopFlatRate ?? legacy.additionalStopFlatRate ?? 500,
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
    system: {
      isActive: legacy.isActive ?? true,
      lastUpdated: new Date(),
      updatedBy: legacy.updatedBy || 'Admin',
    },
    latestAppVersion: legacy.latestAppVersion ?? '1.0.0',
    isUpdateMandatory: legacy.isUpdateMandatory ?? false,
    playStoreUrl: legacy.playStoreUrl ?? '',
    iosStoreUrl: legacy.iosStoreUrl ?? '',
  };
};



const VoucherSchema = new mongoose.Schema({
  _id: { type: String, required: true },
  code: { type: String, required: true, unique: true, index: true },
  amount: { type: Number, default: 0 },
  type: { type: String, default: 'fixed' },
  expiryDate: Date,
  maxUses: { type: Number, default: 1 },
  usedCount: { type: Number, default: 0 },
  isActive: { type: Boolean, default: true }
}, { timestamps: true, strict: false });




const NotificationSchema = new mongoose.Schema({
  _id: { type: String, required: true },
  userId: { type: String, required: true, index: true },
  userType: { type: String, enum: ['driver', 'rider', 'admin'], required: true },
  type: { 
    type: String, 
    required: true,
    enum: [
      'new_trip',
      'trip_accepted',
      'trip_status',
      'trip_cancelled',
      'chat_message',
      'account_status',
      'payment',
      'admin_broadcast',
      'general'
    ]
  },
  title: { type: String, required: true },
  body: { type: String, required: true },
  data: { type: mongoose.Schema.Types.Mixed, default: {} },
  
  delivered: { type: Boolean, default: false },
  deliveredAt: { type: Date },
  read: { type: Boolean, default: false },
  readAt: { type: Date },
  
  priority: { 
    type: String, 
    enum: ['low', 'normal', 'high', 'critical'], 
    default: 'normal' 
  }
}, { timestamps: true, strict: false });

NotificationSchema.index({ userId: 1, delivered: 1, createdAt: -1 });
NotificationSchema.index({ userId: 1, read: 1, createdAt: -1 });


const AdminNotificationSchema = new mongoose.Schema({
  _id: { type: String, required: true },
  title: String,
  body: String,
  target: String,  
  userId: String,
  userType: String, 
  type: { type: String, default: 'admin_notification' },
  sentBy: String,
  createdAt: Date,
  expiresAt: Date,
  isRead: { type: Boolean, default: false },
}, { timestamps: true, strict: false });




const AdminEarningSchema = new mongoose.Schema({
  _id: { type: String, required: true },
  amount: { type: Number, required: true },
  source: String,
  tripId: String,
  date: Date
}, { timestamps: true, strict: false });

const AdminExpenseSchema = new mongoose.Schema({
  _id: { type: String, required: true },
  amount: { type: Number, required: true },
  title: String,
  description: String,
  category: String,
  date: Date,
  attachmentUrl: String
}, { timestamps: true, strict: false });




const RatingSchema = new mongoose.Schema({
  _id: { type: String, required: true },
  tripId: { type: String, index: true },
  driverId: String,
  riderId: String,
  rating: { type: Number, min: 0, max: 5 },
  comment: String,
  ratedBy: String
}, { timestamps: true, strict: false });
// PERFORMANCE (Captain ratings breakdown, 2026-08-12): the actual runtime
// documents are written with 'ratedUserId'/'ratingValue' (see
// trip_rating_service.dart), not the 'driverId'/'rating' fields declared
// above — strict:false lets both shapes coexist. This compound index
// matches the REAL query shape used by GET /api/captain/ratings/breakdown/
// :driverId (filter by ratedUserId + range-scan createdAt for the rolling
// 6-month window) so Mongo can do this with an index scan instead of a
// full collection scan.
RatingSchema.index({ ratedUserId: 1, createdAt: -1 });




const TransactionSchema = new mongoose.Schema({
  _id: { type: String, required: true },
  userId: { type: String, index: true },
  amount: Number,
  type: String,
  reason: String,
  status: String,
  timestamp: Date
}, { timestamps: true, strict: false });

const WithdrawalRequestSchema = new mongoose.Schema({
  _id: { type: String, required: true },
  userId: { type: String, required: true, index: true },
  amount: { type: Number, required: true },
  method: { type: String, default: 'zaincash' },
  accountNumber: String,
  status: { type: String, default: 'pending' },
  rejectionReason: String,
  requestedAt: Date,
  processedAt: Date
}, { timestamps: true, strict: false });

const ZainCashWithdrawalSchema = new mongoose.Schema({
  _id: { type: String, required: true },
  userId: { type: String, required: true, index: true },
  amount: { type: Number, required: true },
  method: { type: String, default: 'zaincash' },
  accountNumber: String,
  status: { type: String, default: 'pending' },
  rejectionReason: String,
  requestedAt: Date,
  processedAt: Date
}, { timestamps: true, strict: false });

const ZainCashTransactionSchema = new mongoose.Schema({
  _id: { type: String, required: true },
  transactionId: String,
  amount: Number,
  msisdn: String,
  status: String,
  reference: String
}, { timestamps: true, strict: false });

const PaymentTransactionSchema = new mongoose.Schema({
  _id: { type: String, required: true },
  tripId: { type: String, index: true },
  riderId: String,
  driverId: String,
  amount: Number
}, { timestamps: true, strict: false });




const DiscountCodeSchema = new mongoose.Schema({
  _id: { type: String, required: true },
  code: { type: String, required: true, unique: true, index: true },
  discountAmount: { type: Number, required: true },
  minimumAmount: { type: Number, default: 0 },
  maxUses: { type: Number, required: true },
  currentUses: { type: Number, default: 0 },
  usagesPerUser: { type: Number, default: 1 },
  startDate: { type: Date, default: null },        // كود لا يبدأ قبل هذا التاريخ
  endDate: { type: Date, default: null },          // تاريخ انتهاء بديل لـ expiryDate
  expiryDate: { type: Date, required: true },
  requireAccountBefore: { type: Date, default: null }, // حساب المستخدم لازم يكون قبل هذا التاريخ
  isActive: { type: Boolean, default: true },
  createdBy: String,
  description: String,
  applicableUserIds: [String]
}, { timestamps: true, strict: false });

const DiscountCodeUsageSchema = new mongoose.Schema({
  _id: { type: String, required: true },
  userId: { type: String, required: true, index: true },
  codeId: { type: String, required: true, index: true },
  code: String,
  tripId: { type: String, index: true },
  discountAmount: Number,
  usedAt: { type: Date, default: Date.now }
}, { timestamps: true, strict: false });




const SupportChatSchema = new mongoose.Schema({
  _id: { type: String, required: true },
  userId: { type: String, required: true, index: true },
  userName: String,
  userType: { type: String, enum: ['rider', 'driver'] },
  status: { type: String, default: 'active', index: true },
  lastActivity: { type: Date, default: Date.now, index: -1 },
  lastMessage: String,
  unreadAdminMessages: { type: Number, default: 0 }
}, { timestamps: true, strict: false });

const TripChatSchema = new mongoose.Schema({
  _id: { type: String, required: true },
  tripId: { type: String, required: true, index: true },
  participants: mongoose.Schema.Types.Mixed,
  status: { type: String, default: 'active' },
  lastActivity: { type: Date, default: Date.now, index: -1 },
  lastMessage: String
}, { timestamps: true, strict: false });

const SupportChatMessageSchema = new mongoose.Schema({
  _id: { type: String, required: true },
  chatId: { type: String, required: true, index: true },
  senderType: { type: String, required: true },
  senderId: String,
  senderName: String,
  message: { type: String, required: true },
  timestamp: { type: Date, default: Date.now, index: -1 },
  read: { type: Boolean, default: false }
}, { timestamps: true, strict: false });

const TripChatMessageSchema = new mongoose.Schema({
  _id: { type: String, required: true },
  chatId: { type: String, required: true, index: true },
  senderType: { type: String, required: true },
  senderId: String,
  senderName: String,
  message: { type: String, required: true },
  timestamp: { type: Date, default: Date.now, index: -1 },
  read: { type: Boolean, default: false }
}, { timestamps: true, strict: false });





const MessageSchema = new mongoose.Schema({
  chatId: { type: String, required: true, index: true },
  senderId: { type: String, required: true },
  receiverId: { type: String, required: true },
  message: { type: String, required: true },
  tripId: { type: String, required: true },
  timestamp: { type: Date, default: Date.now, index: -1 },
  read: { type: Boolean, default: false },
  readAt: { type: Date },
  clientMessageId: { type: String } // idempotency key from the app (optional; old clients omit it)
}, { timestamps: true });

const ChatSchema = new mongoose.Schema({
  chatId: { type: String, required: true, unique: true, index: true },
  tripId: { type: String, required: true },
  participants: [{ type: String }],
  lastMessage: { type: String },
  lastMessageTime: { type: Date },
  updatedAt: { type: Date, default: Date.now }
}, { timestamps: true });




const WalletTransactionSchema = new mongoose.Schema({
  _id: { type: String, required: true },
  userId: { type: String, index: true },
  amount: Number,
  type: String,
  description: String,
  status: { type: String, default: 'completed' },
  createdAt: Date,
}, { timestamps: true, strict: false });

const AdminActionSchema = new mongoose.Schema({
  _id: { type: String, required: true },
  adminId: String,
  adminEmail: String,
  Name: String,
  Id: String,
  newState: mongoose.Schema.Types.Mixed,
  type: String,
  actionType: String,
  reason: String,
  timestamp: Date,
}, { timestamps: true, strict: false });

const ServiceSchema = new mongoose.Schema({
  _id: { type: String, required: true },
  name: String,
  description: String,
  price: Number,
  status: { type: Boolean, default: true },
  isActive: { type: Boolean, default: true },
  createdBy: String,
}, { timestamps: true, strict: false });

// NEW: trip reports (rider / driver / admin)
const ReportSchema = new mongoose.Schema({
  tripId: { type: String, index: true },
  tripCode: String,
  userId: { type: String, index: true },
  userType: { type: String, enum: ['rider', 'driver', 'admin'], default: 'rider' },
  reportText: { type: String, required: true, maxlength: 1000 },
  category: String,
  adminNote: String,
  status: { type: String, enum: ['open', 'reviewed', 'closed'], default: 'open' }
}, { timestamps: true });

// ═══════ Phase 2.5: additive compound indexes (no schema/response change; built in the background on startup) ═══════
// Each one matches a real query: trip history/active lookups sorted by createdAt, driver pending requests,
// payment sweeper scan, chat pagination/unread counts, and wallet/withdrawal listings.
const BG = { background: true };
TripSchema.index({ riderId: 1, createdAt: -1 }, BG);                    // GET /trips/history + 24h abuse check (rider side)
TripSchema.index({ driverId: 1, createdAt: -1 }, BG);                   // GET /trips/history + driver stats (driver side)
TripSchema.index({ driverId: 1, status: 1, completedAt: -1 }, BG);      // GET /trips/earnings/:driverId (completed trips since Baghdad month/week start)
TripSchema.index({ status: 1, nearbyDriverIds: 1, createdAt: -1 }, BG); // driver_pending_routes: pending trips offered to a driver
TripSchema.index({ paymentState: 1 }, { ...BG, sparse: true });          // lib/payment_sweeper.js (runs every minute)
MessageSchema.index({ chatId: 1, timestamp: 1 }, BG);                   // chat history sorted by time
MessageSchema.index({ chatId: 1, receiverId: 1, read: 1 }, BG);         // unread count + mark-as-read
MessageSchema.index({ chatId: 1, senderId: 1, clientMessageId: 1 }, { ...BG, unique: true, partialFilterExpression: { clientMessageId: { $type: 'string' } } }); // idempotent chat send (2.9)
TripChatMessageSchema.index({ chatId: 1, timestamp: 1 }, BG);
SupportChatMessageSchema.index({ chatId: 1, timestamp: 1 }, BG);
TransactionSchema.index({ userId: 1, createdAt: -1 }, BG);              // GET /transactions/:userId (sort createdAt, limit 50)
WalletTransactionSchema.index({ userId: 1, createdAt: -1 }, BG);
WithdrawalRequestSchema.index({ status: 1, createdAt: -1 }, BG);        // admin pending list / badge counts
RatingSchema.index({ createdAt: -1 }, BG);                              // dashboard ratings (sort createdAt desc, limit)

// ═══════ سياسة عدم الحذف النهائي (Soft Delete) + حارس الاستعلامات الشاملة ═══════
const { softDeletePlugin, queryGuard } = require('./middleware/soft_delete');
mongoose.plugin(queryGuard, { deduplicate: true });
[
  UserSchema, TripSchema, TransactionSchema, WalletTransactionSchema,
  WithdrawalRequestSchema, ZainCashWithdrawalSchema, ZainCashTransactionSchema,
  PaymentTransactionSchema, AdminEarningSchema, AdminExpenseSchema,
  VoucherSchema, DiscountCodeSchema, DiscountCodeUsageSchema, AdminActionSchema,
].forEach((s) => s.plugin(softDeletePlugin, { deduplicate: true }));

// Admin: حقل tokenVersion لإبطال الجلسات
AdminSchema.add({ tokenVersion: { type: Number, default: 0 } });
// قفل ذري لمنع الدفع المزدوج (Double-spend) على نفس الرحلة
TripSchema.add({ paymentLock: { type: Boolean, default: false }, paymentLockAt: { type: Date, default: null } });
// payment plan persisted BEFORE balances move (safe retry after a crash) + paymentState: applying | done
TripSchema.add({ paymentState: { type: String }, paymentPlan: { type: mongoose.Schema.Types.Mixed, select: false } });

module.exports = {
  Report: mongoose.models.Report || mongoose.model('Report', ReportSchema),
  User: mongoose.models.User || mongoose.model('User', UserSchema),
  Trip: mongoose.models.Trip || mongoose.model('Trip', TripSchema),
  Admin: mongoose.models.Admin || mongoose.model('Admin', AdminSchema),
  AppSettings: mongoose.models.AppSettings || mongoose.model('AppSettings', AppSettingsSchema),
  Voucher: mongoose.models.Voucher || mongoose.model('Voucher', VoucherSchema),
  Notification: mongoose.models.Notification || mongoose.model('Notification', NotificationSchema),
  AdminNotification: mongoose.models.AdminNotification || mongoose.model('AdminNotification', AdminNotificationSchema),
  AdminEarning: mongoose.models.AdminEarning || mongoose.model('AdminEarning', AdminEarningSchema),
  AdminExpense: mongoose.models.AdminExpense || mongoose.model('AdminExpense', AdminExpenseSchema),
  Rating: mongoose.models.Rating || mongoose.model('Rating', RatingSchema, 'ratings'), // explicit collection name
  Transaction: mongoose.models.Transaction || mongoose.model('Transaction', TransactionSchema),
  WithdrawalRequest: mongoose.models.WithdrawalRequest || mongoose.model('WithdrawalRequest', WithdrawalRequestSchema),
  ZainCashWithdrawal: mongoose.models.ZainCashWithdrawal || mongoose.model('ZainCashWithdrawal', ZainCashWithdrawalSchema),
  ZainCashTransaction: mongoose.models.ZainCashTransaction || mongoose.model('ZainCashTransaction', ZainCashTransactionSchema),
  PaymentTransaction: mongoose.models.PaymentTransaction || mongoose.model('PaymentTransaction', PaymentTransactionSchema),
  DiscountCode: mongoose.models.DiscountCode || mongoose.model('DiscountCode', DiscountCodeSchema),
  DiscountCodeUsage: mongoose.models.DiscountCodeUsage || mongoose.model('DiscountCodeUsage', DiscountCodeUsageSchema),
  SupportChat: mongoose.models.SupportChat || mongoose.model('SupportChat', SupportChatSchema),
  TripChat: mongoose.models.TripChat || mongoose.model('TripChat', TripChatSchema),
  SupportChatMessage: mongoose.models.SupportChatMessage || mongoose.model('SupportChatMessage', SupportChatMessageSchema),
  TripChatMessage: mongoose.models.TripChatMessage || mongoose.model('TripChatMessage', TripChatMessageSchema),
  
  Message: mongoose.models.Message || mongoose.model('Message', MessageSchema),
  Chat: mongoose.models.Chat || mongoose.model('Chat', ChatSchema),
  
  WalletTransaction: mongoose.models.WalletTransaction || mongoose.model('WalletTransaction', WalletTransactionSchema),
  AdminAction: mongoose.models.AdminAction || mongoose.model('AdminAction', AdminActionSchema),
  Service: mongoose.models.Service || mongoose.model('Service', ServiceSchema),
};