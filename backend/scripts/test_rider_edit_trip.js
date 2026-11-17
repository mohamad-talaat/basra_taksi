#!/usr/bin/env node
/**
 * test_rider_edit_trip.js
 * يحاكي: راكب يدخل رحلة مقبولة → يعدل الوجهة → يراقب السعر الجديد
 * الراكب: pFuyd8fTESZKSTH7VNbcTftgZZJ3 (mo mo)
 */

const axios = require('axios');

const BASE_URL = process.env.BASE_URL || 'http://5.9.160.113:3000';
const API_KEY  = process.env.API_SECRET || ''; // never hardcode: export API_SECRET=... before running
if (!API_KEY) { console.error('API_SECRET env var is required (this script hits a live server).'); process.exit(1); }
const headers  = { 'Content-Type': 'application/json', 'x-api-key': API_KEY };


const RIDER = {
    uid:   'pFuyd8fTESZKSTH7VNbcTftgZZJ3',
    name:  'mo mo',
    phone: '07683838383',
    lat:   30.825173,
    lng:   29.0058017,
};


const DRIVER = {
    uid: '0JR2I73HPmSjkvqsqHAcqMQKi6k1',
    lat: 31.028173,
    lng: 30.606012,
};


const PER_KM_RATE  = 400;   
const MIN_FARE     = 1000;  

function ts() {
    const n = new Date();
    return `[${n.toISOString().substring(11,19)}]`;
}

function roundUp250(val) {
    return Math.ceil(val / 250) * 250;
}

function calcIncrementalFare(origFare, origDistKm, newDistKm, origWait, newWait) {
    const extraDistKm  = Math.max(0, newDistKm - origDistKm);
    const extraDistFare= roundUp250(extraDistKm * PER_KM_RATE);
    const extraWait    = Math.max(0, newWait - origWait);
    const extraWaitFare= extraWait > 0 ? roundUp250(extraWait * 100) : 0; 
    return origFare + extraDistFare + extraWaitFare;
}


async function activateDriver() {
    try {
        await axios.patch(`${BASE_URL}/api/collections/users/${DRIVER.uid}`, {
            uid: DRIVER.uid, isOnline: true, isApproved: true, userType: 'driver',
            lastLocation: { lat: DRIVER.lat, lng: DRIVER.lng },
        }, { headers });
        console.log(`${ts()} ✅ السائق مفعَّل (online + approved)`);
    } catch (e) {
        console.log(`${ts()} ⚠️  تفعيل السائق: ${e.response?.data?.error || e.message}`);
    }
}

async function createTrip() {
    const tripId  = `trip_edit_test_${Date.now()}`;
    const origFare = 2500;
    const origDist = 3.0; 

    const tripData = {
        _id: tripId,
        riderId:    RIDER.uid,
        riderName:  RIDER.name,
        riderPhone: RIDER.phone,

        pickupLocation: {
            lat: RIDER.lat, lng: RIDER.lng,
            address: 'موقع الراكب - الإسكندرية (اختبار)',
        },
        destinationLocation: {
            lat: RIDER.lat + 0.027, lng: RIDER.lng + 0.027,  
            address: 'الوجهة الأصلية (اختبار)',
        },

        fare:              origFare,
        originalFare:      origFare,
        discountAmount:    500,
        discountCode:      'TEST50',
        distance:          origDist,
        estimatedDuration: 8,

        paymentMethod:     'cash',
        tripType:          'taxi',
        riderType:         'regularTaxi',
        isRush:            false,
        isPlusTrip:        false,
        isRoundTrip:       false,
        waitingTime:       0,
        additionalStops:   [],
        notes:             'رحلة اختبار — تعديل الوجهة',
        status:            'pending',
        nearbyDriverIds:   [DRIVER.uid],
    };

    const res  = await axios.post(`${BASE_URL}/api/trips`, tripData, { headers });
    const trip = res.data?.trip || res.data;
    const id   = trip?._id || trip?.id || tripId;

    console.log(`${ts()} ✅ رحلة أُنشئت → ID: ${id}`);
    console.log(`${ts()} 💰 السعر الأصلي: ${origFare} | الخصم: ${tripData.discountAmount} | المسافة: ${origDist} كم`);
    return { id, origFare, origDist, waitingTime: 0 };
}

async function acceptTrip(tripId) {
    await axios.patch(`${BASE_URL}/api/trips/${tripId}/status`,
        { status: 'accepted', driverId: DRIVER.uid }, { headers });
    console.log(`${ts()} ✅ السائق قبل الرحلة (accepted)`);

    await axios.patch(`${BASE_URL}/api/trips/${tripId}/status`,
        { status: 'in_progress' }, { headers });
    console.log(`${ts()} 🚗 الرحلة بدأت (in_progress)`);
}

async function editDestination(tripId, origFare, origDist, editLabel, newLat, newLng, newAddr, newDistKm, extraStops = []) {
    console.log(`\n${ts()} ─── تعديل: ${editLabel} ───`);

    
    const expectedFare = calcIncrementalFare(origFare, origDist, newDistKm, 0, 0);
    console.log(`${ts()} 📐 الحساب المتوقع: origFare=${origFare} + extra=${newDistKm - origDist >= 0 ? roundUp250(Math.max(0, newDistKm - origDist) * PER_KM_RATE) : 0} = ${expectedFare}`);

    try {
        const res = await axios.post(`${BASE_URL}/api/trips/update-destination`, {
            tripId,
            newDestination:     { lat: newLat, lng: newLng, address: newAddr },
            additionalStops:    extraStops,
            estimatedFare:      expectedFare,
            estimatedDistance:  newDistKm,
            estimatedDuration:  Math.round(newDistKm / 0.5), 
            newWaitingTime:     0,
        }, { headers });

        const serverFare = res.data?.newFare;
        const match = serverFare === expectedFare ? '✅ مطابق' : `❌ خطأ (السيرفر: ${serverFare})`;
        console.log(`${ts()} 📩 رد السيرفر → newFare: ${serverFare} ${match}`);
        return { expectedFare, serverFare };
    } catch (e) {
        console.error(`${ts()} ❌ فشل التعديل:`, e.response?.data || e.message);
        return null;
    }
}

async function approveChange(tripId, approve = true) {
    try {
        const res = await axios.post(`${BASE_URL}/api/trips/driver-approve-changes`, {
            tripId, approved: approve,
        }, { headers });
        const finalFare = res.data?.trip?.fare;
        console.log(`${ts()} ${approve ? '✅ السائق وافق' : '❌ السائق رفض'} → fare بعد الموافقة: ${finalFare}`);
        return finalFare;
    } catch (e) {
        console.error(`${ts()} ❌ فشل الموافقة:`, e.response?.data || e.message);
        return null;
    }
}

async function getTripFare(tripId) {
    try {
        const res = await axios.get(`${BASE_URL}/api/trips/${tripId}`, { headers });
        return res.data?.trip?.fare || res.data?.fare;
    } catch (_) { return null; }
}


async function run() {
    console.log('\n' + '═'.repeat(60));
    console.log('🧪 TEST: تعديل الوجهة داخل الرحلة — فحص دقة السعر');
    console.log(`👤 الراكب : ${RIDER.name} (${RIDER.uid})`);
    console.log(`🚕 السائق : ${DRIVER.uid}`);
    console.log('═'.repeat(60));

    
    await activateDriver();
    await new Promise(r => setTimeout(r, 1000));

    
    const { id: tripId, origFare, origDist } = await createTrip();
    await new Promise(r => setTimeout(r, 1000));

    
    await acceptTrip(tripId);
    await new Promise(r => setTimeout(r, 500));

    
    
    
    const editA = await editDestination(
        tripId, origFare, origDist,
        'وجهة جديدة بدون نقاط (5 كم)',
        RIDER.lat + 0.045, RIDER.lng + 0.045,
        'الوجهة الجديدة A (5 كم)',
        5.0, 
    );
    await new Promise(r => setTimeout(r, 500));

    
    const fareAfterA = await approveChange(tripId, true);
    console.log(`${ts()} 📊 السعر الفعلي بعد الموافقة A: ${fareAfterA}`);
    console.log(`${ts()} ${fareAfterA === editA?.expectedFare ? '✅ السعر صح' : `❌ فرق: متوقع ${editA?.expectedFare} ، فعلي ${fareAfterA}`}`);

    await new Promise(r => setTimeout(r, 500));

    
    
    
    const currentFare = fareAfterA || origFare;
    const currentDist = 5.0; 
    const editB = await editDestination(
        tripId, currentFare, currentDist,
        'إضافة نقطة توقف ثانية (7 كم)',
        RIDER.lat + 0.063, RIDER.lng + 0.063,
        'الوجهة النهائية B (7 كم)',
        7.0,
        
        [{ id: 'stop1', location: { lat: RIDER.lat + 0.04, lng: RIDER.lng + 0.04 }, address: 'نقطة توقف 1', stopNumber: 2 }]
    );
    await new Promise(r => setTimeout(r, 500));

    const fareAfterB = await approveChange(tripId, true);
    console.log(`${ts()} 📊 السعر الفعلي بعد الموافقة B: ${fareAfterB}`);
    console.log(`${ts()} ${fareAfterB === editB?.expectedFare ? '✅ السعر صح' : `❌ فرق: متوقع ${editB?.expectedFare} ، فعلي ${fareAfterB}`}`);

    await new Promise(r => setTimeout(r, 500));

    
    
    
    const fareBeforeC = await getTripFare(tripId);
    await editDestination(
        tripId, fareAfterB || currentFare, 7.0,
        'تعديل سيُرفض (10 كم)',
        RIDER.lat + 0.09, RIDER.lng + 0.09,
        'وجهة سيتم رفضها',
        10.0,
    );
    await new Promise(r => setTimeout(r, 500));

    const fareAfterReject = await approveChange(tripId, false); 
    const rollbackOk = fareAfterReject === fareBeforeC;
    console.log(`${ts()} 🔄 بعد الرفض → fare: ${fareAfterReject} (قبله: ${fareBeforeC})`);
    console.log(`${ts()} ${rollbackOk ? '✅ Rollback صح' : `❌ Rollback خطأ — متوقع ${fareBeforeC}`}`);

    
    
    
    console.log('\n' + '═'.repeat(60));
    console.log('📋 ملخص النتائج:');
    console.log(`   A (وجهة جديدة):      ${editA?.expectedFare === fareAfterA ? '✅' : '❌'} expected=${editA?.expectedFare}, got=${fareAfterA}`);
    console.log(`   B (نقطة ثانية):       ${editB?.expectedFare === fareAfterB ? '✅' : '❌'} expected=${editB?.expectedFare}, got=${fareAfterB}`);
    console.log(`   C (رفض/rollback):     ${rollbackOk ? '✅' : '❌'} fare=${fareAfterReject}`);
    console.log('═'.repeat(60));
    console.log('\n💡 لمراقبة الـ logs:');
    console.log('   pm2 logs --lines 50 | grep "UPDATE DEST\\|APPROVAL"');
}

run().catch(err => {
    console.error('\n❌ FATAL:', err.message);
    process.exit(1);
});
