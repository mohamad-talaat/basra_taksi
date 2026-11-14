// lib/deps.js — كل الـ require + تهيئة Firebase (منقول حرفياً من server.js الأسطر 1-58)
require('dotenv').config();
const express = require('express');
const http = require('http');
const socketLib = require('socket.io'); 
const mongoose = require('mongoose');
const cors = require('cors');
const compression = require('compression');
const helmet = require('helmet');
const rateLimit = require('express-rate-limit');
const multer = require('multer');
const sharp = require('sharp');
const fs = require('fs').promises;
const path = require('path');


const admin = require('firebase-admin');
const serviceAccount = require('../firebase-service-account.json');

if (!admin.apps.length) admin.initializeApp({ credential: admin.credential.cert(serviceAccount) });

const models = require('../models');

const AppSettings = models.AppSettings;
const SecurityMiddleware = require('../security');
// ── طبقة الأمان الجديدة (انظر middleware/) ──
const {
  attachIdentity, requireAdmin, requireUser, requireSelfOrAdmin, requireStrongSelfOrAdmin,
  requireRecentFirebaseAuth, invalidateUserStateCache,
  requireTripRole, bindBodyIdentity, blocked,
} = require('../middleware/auth_middleware');
const { limiters, mongoSanitize, corsMiddleware, isSafeId, str } = require('../middleware/http_hardening');
const { sanitizeUserWrite, auditClientBalanceWrite, publicUser } = require('../middleware/field_guards');
const { installSocketAuth, canJoinRoom, guardedJoinTrip } = require('../middleware/socket_guard');
// يوقّع هوية الأدمن على إجراءات الحظر بدل الاعتماد على body
const stampAdmin = (req, res, next) => {
  const by = (req.admin && req.admin.email) || 'dashboard-legacy';
  if (req.body) { req.body.bannedBy = by; req.body.unbannedBy = by; req.body.suspendedBy = by; }
  next();
};
const AdvancedFeatures = require('../advanced_features');
const TripLocking = require('../trip_locking');
const redisManager = require('../redis_manager');
const notificationService = require('../notifications_master.js');


const imageUploadRouter = require('../image_upload');
const imageUploadBase64Router = require('../image_upload_base64');
const collectionsRouter = require('../collections_routes');
const additionalEndpoints = require('../additional_endpoints');
const zaincashRoutes = require('../zaincash_routes'); 
const discountCodesRoutes = require('../discount_codes_routes');
const adminSettingsRouter = require('../admin_settings_routes')(AppSettings, redisManager);
const riderTypesRouter = require('../rider_types_routes');
const adminAuthRouter = require('../admin_auth_routes');
const authRouter = require('../auth_routes');
const adminChatRouter = require('../admin_chat_routes')(models);
const destinationChangeRoutes = require('../destination_change_backend');
require('../driver_cleanup_cron');
require('../cron/retention_purge').start(); // مسح دائم للتقييمات الأقدم من نافذة الاحتفاظ (3 أشهر) — انظر cron/retention_purge.js
const dashboardEndpoints = require('../dashboard_endpoints')(models);

module.exports = {
  express,
  http,
  socketLib,
  mongoose,
  cors,
  compression,
  helmet,
  rateLimit,
  multer,
  sharp,
  fs,
  path,
  admin,
  serviceAccount,
  models,
  AppSettings,
  SecurityMiddleware,
  attachIdentity,
  requireAdmin,
  requireUser,
  requireSelfOrAdmin,
  requireStrongSelfOrAdmin,
  requireRecentFirebaseAuth,
  invalidateUserStateCache,
  requireTripRole,
  bindBodyIdentity,
  blocked,
  limiters,
  mongoSanitize,
  corsMiddleware,
  isSafeId,
  str,
  sanitizeUserWrite,
  auditClientBalanceWrite,
  publicUser,
  installSocketAuth,
  canJoinRoom,
  guardedJoinTrip,
  stampAdmin,
  AdvancedFeatures,
  TripLocking,
  redisManager,
  notificationService,
  imageUploadRouter,
  imageUploadBase64Router,
  collectionsRouter,
  additionalEndpoints,
  zaincashRoutes,
  discountCodesRoutes,
  adminSettingsRouter,
  riderTypesRouter,
  adminAuthRouter,
  authRouter,
  adminChatRouter,
  destinationChangeRoutes,
  dashboardEndpoints,
};
