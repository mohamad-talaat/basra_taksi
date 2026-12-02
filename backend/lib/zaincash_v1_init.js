'use strict';
/**
 * lib/zaincash_v1_init.js — legacy ZainCash v1 `transaction/init` with bounded retries.
 * The v1 host is flaky: for the same valid request it alternates between a Cloudflare 503 page and
 * `{"err":{"msg":"الرمز غير صحيح"}}`. An init that failed created no transaction, so retrying is safe
 * (a fresh JWT is signed on every attempt).
 * HTTP client is injectable so the module is unit-testable without a network.
 */
const axios = require('axios');

const RETRY_DELAYS_MS = [600, 1500]; // → at most 3 attempts
const ATTEMPT_TIMEOUT_MS = 7000;
const sleep = (ms) => new Promise((resolve) => setTimeout(resolve, ms));

/**
 * @returns {Promise<{ok:true,id:string,attempts:number}|{ok:false,attempts:number,status:(number|null),data:any,error:(Error|null)}>}
 */
async function initWithRetry({ baseUrl, merchantId, makeToken, http = axios, delays = RETRY_DELAYS_MS }) {
  let last = { ok: false, attempts: 0, status: null, data: null, error: null };
  for (let attempt = 0; attempt <= delays.length; attempt += 1) {
    try {
      const r = await http.post(
        `${baseUrl}/transaction/init`,
        { token: makeToken(), merchantId, lang: 'ar' },
        { headers: { 'Content-Type': 'application/json' }, timeout: ATTEMPT_TIMEOUT_MS }
      );
      if (r.data && r.data.id) return { ok: true, id: r.data.id, attempts: attempt + 1 };
      last = { ok: false, attempts: attempt + 1, status: r.status || null, data: r.data, error: null };
    } catch (error) {
      const status = error.response ? error.response.status : null;
      last = { ok: false, attempts: attempt + 1, status, data: error.response ? error.response.data : null, error };
      // A 4xx (other than 429) is a request problem: repeating it will not help.
      if (status && status < 500 && status !== 429) break;
    }
    if (attempt < delays.length) await sleep(delays[attempt]);
  }
  return last;
}

module.exports = { initWithRetry, RETRY_DELAYS_MS };
