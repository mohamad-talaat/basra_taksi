'use strict';
/**
 * scripts/dest_change_route_test.js — Batch 1.2: runs the REAL /update-destination and /driver-approve-changes
 * handlers against in-memory fakes (no DB, no network).
 *   node scripts/dest_change_route_test.js
 */
process.env.JWT_SECRET = 'a'.repeat(48); process.env.API_SECRET = 'k'; process.env.NODE_ENV = 'test';
const assert = require('assert');
const makeRouter = require('../tripRoutes');
const fareCalc = require('../lib/fare_calc');
const { normalizePaymentMethod, isElectronic } = require('../lib/payment_method');

const plain = (o) => JSON.parse(JSON.stringify(o));
const chain = (fn) => { const p = Promise.resolve().then(fn); p.select = () => p; p.lean = () => p; return p; };
const SETTINGS = { pricing: { perKmRate: 750, minimumFare: 1500 }, surcharges: { urgentMode: 2000 } };
// ~11 km straight line in Basra (0.1 degree of longitude at 30.5N ≈ 9.6 km)
const PICKUP = { lat: 30.5, lng: 47.78, address: 'A' };
const FAR = { lat: 30.5, lng: 47.88, address: 'B' };
const NEAR_DEST = { lat: 30.51, lng: 47.79, address: 'C' };

function setup(trip, { settings = SETTINGS } = {}) {
    const T = new Map([[trip._id, plain(trip)]]);
    const wrap = (d) => d && Object.assign(plain(d), {
        get(k) { return this[k]; },
        toObject() { return plain(this); },
        async save() { const { get, toObject, save, ...rest } = this; T.set(this._id, plain(rest)); },
    });
    const Trip = {
        findOne: ({ _id }) => chain(() => wrap(T.get(_id))),
        findOneAndUpdate: (f, u) => chain(() => {
            const d = T.get(f._id);
            if (!d || d.pendingChanges == null || d.paymentStatus === 'paid' || d.paymentLock === true || d.paymentPlan) return null;
            Object.assign(d, plain(u.$set)); for (const k of Object.keys(u.$unset || {})) delete d[k];
            return wrap(d);
        }),
    };
    const models = {
        Trip,
        User: { findOne: () => chain(() => null) },
        AppSettings: { findById: () => chain(() => settings) },
    };
    const router = makeRouter(models, null, null, { sendFCM: () => Promise.resolve() });
    const find = (path) => router.stack.filter((l) => l.route && l.route.path === path && l.route.methods.post).pop().route.stack.pop().handle;
    const call = (handler) => async (body) => {
        let status = 200, json = null;
        const res = { status(s) { status = s; return this; }, json(j) { json = j; return this; } };
        await handler({ body, params: {}, user: { uid: 'x' }, ip: '127.0.0.1' }, res);
        return { s: status, j: json };
    };
    return { T, update: call(find('/update-destination')), approve: call(find('/driver-approve-changes')) };
}
const base = (o = {}) => ({
    _id: 't1', riderId: 'r', driverId: 'd', status: 'in_progress', fare: 3000, originalFare: 3000, discountAmount: 0,
    paymentMethod: 'cash', pickupLocation: PICKUP, destinationLocation: NEAR_DEST, additionalStops: [], waitingTime: 0, distance: 2, ...o,
});
// Mirrors what POST /update-destination passes to fareCalc: the route BEFORE the edit, so the fare moves by (new route - old route).
const previousOf = (trip) => ({
    dest: fareCalc.cleanPoint(trip.destinationLocation),
    stops: JSON.parse(JSON.stringify(trip.additionalStops || [])),
    km: trip.distance,
    waitingMinutes: trip.waitingTime ?? 0,
});
const quoteFor = (trip, km, extra = {}) => fareCalc.quoteTripFare({
    settings: SETTINGS, pickup: fareCalc.cleanPoint(trip.pickupLocation), dest: fareCalc.cleanPoint(FAR), stops: [], clientKm: km, waitingMinutes: 0,
    trip: { isPlusTrip: false, isRoundTrip: false, discountAmount: trip.discountAmount, fare: trip.fare }, previous: previousOf(trip), ...extra,
});

let pass = 0;
const t = async (n, fn) => { try { await fn(); pass++; console.log('  ✅', n); } catch (e) { console.log('  ❌', n, '→', e.stack.split('\n').slice(0, 3).join(' | ')); process.exitCode = 1; } };
const mute = () => { if (process.env.H_DEBUG) return () => {}; const o = { l: console.log, w: console.warn, e: console.error }; console.log = console.warn = console.error = () => {}; return () => Object.assign(console, { log: o.l, warn: o.w, error: o.e }); };

(async () => {
    await t('payment_method: cash/app/wallet/unknown', () => {
        assert.strictEqual(normalizePaymentMethod(undefined), 'cash'); assert.strictEqual(normalizePaymentMethod('wallet'), 'app');
        assert.strictEqual(normalizePaymentMethod(' APP '), 'app'); assert.strictEqual(normalizePaymentMethod('zaincash'), null);
        assert.strictEqual(isElectronic('wallet'), true); assert.strictEqual(isElectronic('app'), true);
        assert.strictEqual(isElectronic('cash'), false); assert.strictEqual(isElectronic('zaincash'), false); assert.strictEqual(isElectronic(undefined), false);
    });
    await t('fare_calc: bounds — tiny/huge client distance are clamped around the straight line', () => {
        const from = fareCalc.cleanPoint(PICKUP), to = fareCalc.cleanPoint(FAR);
        const low = fareCalc.sanitizeDistanceKm({ clientKm: 0.1, from, to }); const high = fareCalc.sanitizeDistanceKm({ clientKm: 900, from, to });
        assert.ok(low.km >= low.straightKm * 0.9 - 0.01 && low.notes.includes('raised'), JSON.stringify(low));
        assert.ok(high.km <= high.straightKm * 3 + 2.01 && high.notes.includes('capped'), JSON.stringify(high));
        assert.strictEqual(fareCalc.sanitizeDistanceKm({ clientKm: 'abc', from: null, to: null }).km, null);
    });
    await t('forged low fare + tiny distance for a far destination → server fare, same response shape', async () => {
        const trip = base(); const x = setup(trip);
        const un = mute(); const r = await x.update({ tripId: 't1', newDestination: FAR, estimatedFare: 500, estimatedDistance: 0.1 }); un();
        const expected = quoteFor(trip, 0.1).fare;
        assert.strictEqual(r.s, 200, JSON.stringify(r)); assert.deepStrictEqual(Object.keys(r.j).sort(), ['message', 'newFare', 'success']);
        assert.strictEqual(r.j.newFare, expected); assert.ok(r.j.newFare >= 3000);
        assert.strictEqual(x.T.get('t1').pendingChanges.newFare, expected);
        assert.strictEqual(x.T.get('t1').fare, 3000, 'fare itself must not change before the driver approves');
    });
    await t('forged inflated fare + inflated distance → corrected down', async () => {
        const trip = base(); const x = setup(trip);
        const un = mute(); const r = await x.update({ tripId: 't1', newDestination: FAR, estimatedFare: 999000, estimatedDistance: 900 }); un();
        assert.strictEqual(r.j.newFare, quoteFor(trip, 900).fare); assert.ok(r.j.newFare < 50000);
    });
    await t('honest client (server-computed numbers) → same fare back', async () => {
        const trip = base(); const x = setup(trip); const km = 12; const fare = quoteFor(trip, km).fare;
        const un = mute(); const r = await x.update({ tripId: 't1', newDestination: FAR, estimatedFare: fare, estimatedDistance: km }); un();
        assert.strictEqual(r.j.newFare, fare);
    });
    await t('rush trip keeps its urgent fee; coupon trip keeps fare = gross - discount', async () => {
        const rush = base({ isRush: true, fare: 5000, originalFare: 5000 }); const xr = setup(rush);
        const un = mute(); const r1 = await xr.update({ tripId: 't1', newDestination: FAR, estimatedDistance: 12 }); un();
        assert.strictEqual(r1.j.newFare, quoteFor(rush, 12, { urgentFee: 2000 }).fare);
        // Consistent fixture: the 2 km trip costs the 1500 minimum, so a 500 coupon leaves fare 1000 (gross 1500). The fare then moves by the route difference.
        const disc = base({ fare: 1000, originalFare: 1500, discountAmount: 500 }); const xd = setup(disc);
        const un2 = mute(); const r2 = await xd.update({ tripId: 't1', newDestination: FAR, estimatedDistance: 12 }); un2();
        assert.strictEqual(r2.j.newFare, quoteFor(disc, 12).fare); assert.strictEqual(r2.j.newFare, quoteFor(base(), 12).grossFare - 500);
    });
    await t('locked trips (completed / payment lock / payment plan / paid) and bad destination are rejected', async () => {
        for (const patch of [{ status: 'completed' }, { paymentLock: true }, { paymentPlan: { riderDelta: 0 } }, { paymentStatus: 'paid' }]) {
            const x = setup(base(patch)); const un = mute(); const r = await x.update({ tripId: 't1', newDestination: FAR, estimatedDistance: 12 }); un();
            assert.strictEqual(r.s, 409, JSON.stringify(patch));
        }
        const x = setup(base()); const un = mute(); const bad = await x.update({ tripId: 't1', newDestination: { lat: 'x', lng: 1 } }); un();
        assert.strictEqual(bad.s, 400);
    });
    await t('second request while pending keeps the ORIGINAL snapshot; reject restores it (fare untouched)', async () => {
        const x = setup(base()); const un = mute();
        await x.update({ tripId: 't1', newDestination: FAR, estimatedDistance: 12, newWaitingTime: 5 });
        await x.update({ tripId: 't1', newDestination: { lat: 30.7, lng: 47.9 }, estimatedDistance: 30, newWaitingTime: 9 });
        const rej = await x.approve({ tripId: 't1', approved: false }); un();
        const tr = x.T.get('t1');
        assert.strictEqual(rej.s, 200, JSON.stringify(rej)); assert.strictEqual(tr.destinationLocation.lat, NEAR_DEST.lat); assert.strictEqual(tr.destinationLocation.lng, NEAR_DEST.lng);
        assert.strictEqual(tr.fare, 3000); assert.strictEqual(tr.waitingTime, 0); assert.strictEqual(tr.pendingChanges, undefined);
    });
    await t('approve: tampered pendingChanges.newFare is corrected; originalFare = fare + discount; double approve → 409', async () => {
        const trip = base({ fare: 4500, originalFare: 5000, discountAmount: 500 }); const x = setup(trip); const un = mute();
        await x.update({ tripId: 't1', newDestination: FAR, estimatedDistance: 12 });
        const stored = x.T.get('t1'); const server = stored.pendingChanges.newFare;
        stored.pendingChanges.newFare = 100; // tampered after the driver saw the dialog
        const a1 = await x.approve({ tripId: 't1', approved: true }); const a2 = await x.approve({ tripId: 't1', approved: true }); un();
        const tr = x.T.get('t1');
        assert.strictEqual(a1.s, 200, JSON.stringify(a1)); assert.strictEqual(tr.fare, server);
        assert.strictEqual(tr.originalFare, server + 500); assert.strictEqual(tr.driverApproved, true); assert.strictEqual(tr.pendingChanges, undefined);
        assert.strictEqual(a2.s, 400); // pendingChanges already consumed
    });
    await t('approve: inflated stored fare is corrected down; string "false" is NOT an approval', async () => {
        const x = setup(base()); const un = mute();
        await x.update({ tripId: 't1', newDestination: FAR, estimatedDistance: 12 });
        const server = x.T.get('t1').pendingChanges.newFare; x.T.get('t1').pendingChanges.newFare = 999999;
        const rej = await x.approve({ tripId: 't1', approved: 'false' });
        assert.strictEqual(rej.j.approved, false); assert.strictEqual(x.T.get('t1').fare, 3000);
        await x.update({ tripId: 't1', newDestination: FAR, estimatedDistance: 12 }); x.T.get('t1').pendingChanges.newFare = 999999;
        const ok = await x.approve({ tripId: 't1', approved: true }); un();
        assert.strictEqual(ok.s, 200); assert.strictEqual(x.T.get('t1').fare, server);
    });
    await t('FARE_SERVER_AUTHORITY=0 → legacy: client fare accepted (floor = current fare)', async () => {
        process.env.FARE_SERVER_AUTHORITY = '0';
        const x = setup(base()); const un = mute(); const r = await x.update({ tripId: 't1', newDestination: FAR, estimatedFare: 9000, estimatedDistance: 12 }); un();
        delete process.env.FARE_SERVER_AUTHORITY;
        assert.strictEqual(r.j.newFare, 9000);
    });
    await t('waiting time is editable ONCE: a rejected change does not consume it, an approved one locks it', async () => {
        const x = setup(base()); const un = mute();
        await x.update({ tripId: 't1', newDestination: FAR, estimatedDistance: 12, newWaitingTime: 5 });
        await x.approve({ tripId: 't1', approved: false });
        assert.notStrictEqual(x.T.get('t1').waitingTimeEdited, true);
        await x.update({ tripId: 't1', newDestination: FAR, estimatedDistance: 12, newWaitingTime: 5 });
        const ok = await x.approve({ tripId: 't1', approved: true });
        assert.strictEqual(ok.s, 200, JSON.stringify(ok));
        assert.strictEqual(x.T.get('t1').waitingTimeEdited, true); assert.strictEqual(x.T.get('t1').waitingTime, 5);
        const blocked = await x.update({ tripId: 't1', newDestination: FAR, estimatedDistance: 12, newWaitingTime: 10 });
        const same = await x.update({ tripId: 't1', newDestination: FAR, estimatedDistance: 12, newWaitingTime: 5 }); un();
        assert.strictEqual(blocked.s, 409); assert.strictEqual(blocked.j.code, 'WAITING_TIME_ALREADY_EDITED');
        assert.strictEqual(same.s, 200); // unchanged waiting value is not an edit
        assert.strictEqual(x.T.get('t1').waitingTime, 5);
    });
    console.log(`\n══ ${pass} passed${process.exitCode ? ' — WITH FAILURES' : ''} ══`);
})();
