'use strict';
/**
 * lib/payment_method.js — one place that decides what a trip's `paymentMethod` means.
 * Values seen in the wild: the rider app sends 'cash' | 'app'; older/other clients may send 'wallet'.
 * 'wallet' and 'app' are the same thing (wallet-funded, electronic). Anything else is unknown.
 * ('zaincash' only appears in wallet top-up transaction metadata, never on a trip.)
 */
const CASH = 'cash';
const APP = 'app';
const CANON = { cash: CASH, app: APP, wallet: APP };

/** 'cash' | 'app', or null for an unknown value. Missing/empty → 'cash' (schema default). */
function normalizePaymentMethod(raw) {
  if (raw === undefined || raw === null || raw === '') return CASH;
  if (typeof raw !== 'string') return null;
  return CANON[raw.trim().toLowerCase()] || null;
}

/** True only for wallet-funded methods ('app' / legacy 'wallet'). */
function isElectronic(raw) {
  return typeof raw === 'string' && CANON[raw.trim().toLowerCase()] === APP;
}

module.exports = { normalizePaymentMethod, isElectronic, CASH, APP };
