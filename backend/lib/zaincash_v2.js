'use strict';
/**
 * lib/zaincash_v2.js — ZainCash Payment Gateway v2 client (OAuth2 client_credentials + hosted redirect checkout).
 * Docs: https://docs.zaincash.iq — UAT host https://pg-api-uat.zaincash.iq, production host is issued at onboarding.
 * (The legacy v1 API — test.zaincash.iq / api.zaincash.iq with merchantId + secret — is no longer served reliably.)
 *
 * Flow: POST /oauth2/token → POST /api/v2/payment-gateway/transaction/init → customer pays on `redirectUrl`
 *       → GET /api/v2/payment-gateway/transaction/inquiry/{transactionId} is the server-side source of truth.
 * The HTTP client is injectable so the module is unit-testable without a network.
 */
const crypto = require('crypto');
const axios = require('axios');

const DEFAULT_BASE = 'https://pg-api-uat.zaincash.iq';
const DEFAULT_SCOPE = 'payment:read payment:write';
const tokenCache = new Map(); // `${base}|${clientId}` → { token, exp }

/** v2 credentials present (client id + secret). The API key only verifies callback JWTs. */
const isV2Config = (c) => !!(c && c.clientId && c.clientSecret);
const baseOf = (c) => String((c && c.baseUrl) || DEFAULT_BASE).replace(/\/+$/, '');
const cacheKey = (c) => `${baseOf(c)}|${c.clientId}`;

/** ZainCash rejects `+` and `,` in serviceType. */
const safeServiceType = (v) => String(v || '').replace(/[+,]/g, ' ').replace(/\s+/g, ' ').trim().slice(0, 50) || 'TopUp';

async function getAccessToken(config, http = axios) {
  const key = cacheKey(config);
  const hit = tokenCache.get(key);
  if (hit && hit.exp > Date.now() + 30000) return hit.token;

  const body = new URLSearchParams({
    grant_type: 'client_credentials',
    client_id: String(config.clientId),
    client_secret: String(config.clientSecret),
    scope: config.scope || DEFAULT_SCOPE,
  });
  const r = await http.post(`${baseOf(config)}/oauth2/token`, body.toString(), {
    headers: { 'Content-Type': 'application/x-www-form-urlencoded' },
    timeout: 10000,
  });
  const token = r.data && r.data.access_token;
  if (!token) {
    const e = new Error('ZainCash token response has no access_token');
    e.providerBody = r.data;
    throw e;
  }
  const ttl = Number(r.data.expires_in) > 0 ? Number(r.data.expires_in) : 300;
  tokenCache.set(key, { token, exp: Date.now() + ttl * 1000 });
  return token;
}

/** Runs `fn(token)`; a 401 means the cached token expired early → fetch a new one and retry once. */
async function withToken(config, http, fn) {
  const token = await getAccessToken(config, http);
  try {
    return await fn(token);
  } catch (e) {
    if (e && e.response && e.response.status === 401) {
      tokenCache.delete(cacheKey(config));
      return fn(await getAccessToken(config, http));
    }
    throw e;
  }
}

/**
 * Creates the payment session. Returns { transactionId, redirectUrl, expiryTime, raw }.
 * transactionId / redirectUrl are null when ZainCash answered without them (caller must treat that as a failure).
 */
async function initPayment(config, p, http = axios) {
  const payload = {
    language: 'Ar',
    externalReferenceId: p.externalReferenceId || crypto.randomUUID(),
    orderId: String(p.orderId),
    serviceType: safeServiceType(config.serviceType || p.serviceType),
    amount: { value: String(p.amountIqd), currency: 'IQD' },
    redirectUrls: { successUrl: p.successUrl, failureUrl: p.failureUrl },
  };
  if (p.customerPhone) payload.customer = { phone: String(p.customerPhone) };

  const r = await withToken(config, http, (token) =>
    http.post(`${baseOf(config)}/api/v2/payment-gateway/transaction/init`, payload, {
      headers: { Authorization: `Bearer ${token}`, 'Content-Type': 'application/json' },
      timeout: 15000,
    })
  );
  const d = r.data || {};
  const det = d.transactionDetails || d;
  const id = det.transactionId || d.transactionId || d.id || null;
  return {
    transactionId: id ? String(id) : null,
    redirectUrl: d.redirectUrl || det.redirectUrl || null,
    expiryTime: d.expiryTime || det.expiryTime || null,
    raw: d,
  };
}

const STATUS_MAP = {
  SUCCESS: 'success',
  FAILED: 'failed',
  EXPIRED: 'expired',
  REFUNDED: 'refunded',
  PARTIALLY_REFUNDED: 'refunded',
  PENDING: 'pending',
  OTP_SENT: 'pending',
  CUSTOMER_AUTHENTICATION_REQUIRED: 'pending',
};

/** Provider payload → the shape lib/zaincash_credit.js expects: { status, id, orderId, amount? }. */
function normalizeInquiry(d) {
  const x = d || {};
  const det = x.transactionDetails || x;
  const raw = String(det.status || x.status || x.currentStatus || '').toUpperCase();
  const a = det.amount !== undefined ? det.amount : x.amount;
  const amountRaw = a && typeof a === 'object' ? a.value : a;
  const amount = amountRaw === undefined || amountRaw === null || amountRaw === '' ? NaN : Number(amountRaw);
  return {
    status: STATUS_MAP[raw] || raw.toLowerCase(),
    id: det.transactionId || x.transactionId || x.id,
    orderId: det.orderId || x.orderId,
    amount: Number.isFinite(amount) ? amount : undefined,
  };
}

async function inquire(config, txId, http = axios) {
  const r = await withToken(config, http, (token) =>
    http.get(`${baseOf(config)}/api/v2/payment-gateway/transaction/inquiry/${encodeURIComponent(txId)}`, {
      headers: { Authorization: `Bearer ${token}` },
      timeout: 10000,
    })
  );
  return normalizeInquiry(r.data);
}

const clearTokenCache = () => tokenCache.clear();

module.exports = { isV2Config, getAccessToken, initPayment, inquire, normalizeInquiry, safeServiceType, clearTokenCache, DEFAULT_BASE };
