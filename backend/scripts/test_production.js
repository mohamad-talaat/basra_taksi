#!/usr/bin/env node
const axios = require('axios');

const BASE_URL = process.env.BASE_URL || 'http://5.9.160.113:3000';
const API_KEY  = process.env.API_SECRET || ''; // never hardcode: export API_SECRET=... before running
if (!API_KEY) { console.error('API_SECRET env var is required (this script hits a live server).'); process.exit(1); }
const headers  = { 'Content-Type': 'application/json', 'x-api-key': API_KEY };


const RIDER = {
    uid: 'XVTXWHegNQS9BFf1qqbJFQg7q5S2', 
    name: 'منه طلعت', 
    phone: '07545425255',
    lat: 30.824200, 
    lng: 28.953000,
    address: 'أبراج العلمين الجديدة - أبراج ريجال هايتس'
};


const DRIVER = {
    uid: '0JR2I73HPmSjkvqsqHAcqMQKi6k1',
    lat: 30.831500,
    lng: 28.958500,
    address: 'طريق إسكندرية - مطروح الدولي، العلمين'
};


const DESTINATION = {
    lat: 30.836500,
    lng: 28.988200,
    address: 'بوابة مارينا العلمين 4 - الساحل الشمالي'
};

function ts() {
    const n = new Date();
    return `UTC ${n.toISOString().substring(11,19)} | محلي ${n.toLocaleTimeString('ar-EG',{hour12:false})}`;
}

async function activateDriver() {
    console.log('\n🔧 تفعيل وتحديث موقع السائق في قاعدة البيانات (العلمين)...');
    try {
        await axios.patch(`${BASE_URL}/api/collections/users/${DRIVER.uid}`, {
            uid:          DRIVER.uid,
            isOnline:     true,
            isApproved:   true,
            userType:     'driver',
            lastLocation: { lat: DRIVER.lat, lng: DRIVER.lng },
        }, { headers });
        console.log('   ✅ السائق متصل | معتمد | الموقع محدث إلى العلمين');
    } catch (err) {
        console.error('   ❌ فشل تفعيل السائق:', err.response?.data || err.message);
    }
}

async function run() {
    console.log('\n' + '═'.repeat(60));
    console.log(`🕐 وقت المحاكاة : ${ts()}`);
    console.log(`👤 الراكب في العلمين : ${RIDER.name} | 📍 (${RIDER.lat}, ${RIDER.lng})`);
    console.log(`🚕 السائق في العلمين : ${DRIVER.uid} | 📍 (${DRIVER.lat}, ${DRIVER.lng})`);
    console.log('═'.repeat(60));

    await activateDriver();
    await new Promise(r => setTimeout(r, 1500));

    
    console.log('\n🔍 STEP 1: البحث عن السائقين المتواجدين في العلمين...');
    let nearbyDriverIds = [];
    try {
        const res = await axios.post(`${BASE_URL}/api/drivers/nearby`, {
            lat: RIDER.lat, 
            lng: RIDER.lng, 
            radius: 10.0, 
            isPlusTrip: false,
        }, { headers });
        const drivers = res.data?.drivers || [];
        nearbyDriverIds = drivers.map(d => d.id || d.uid).filter(Boolean);
        console.log(`   ✅ وجد ${drivers.length} سائق متاح في المنطقة`);
        drivers.forEach((d, i) => console.log(`   ${i+1}. ${d.name || d.id} — ${(d.distance||0).toFixed(2)} كم من الراكب`));
    } catch (err) {
        console.error('   ❌ فشل استعلام البحث عن سائقين:', err.response?.data || err.message);
    }

    if (!nearbyDriverIds.includes(DRIVER.uid)) {
        console.log(`\nℹ️ السائق المخصص ليس في نطاق البحث التلقائي — يتم ربطه بالطلب يدوياً لإتمام المحاكاة`);
        nearbyDriverIds = [DRIVER.uid];
    }

    
    console.log(`\n🚀 STEP 2: إرسال طلب رحلة جديد للسائقين المتاحين ← ${JSON.stringify(nearbyDriverIds)}`);
    const tripId = `trip_${Date.now()}_${Math.random().toString(36).substr(2,5)}`;
    
    const tripData = {
        _id: tripId, 
        riderId: RIDER.uid, 
        riderName: RIDER.name, 
        riderPhone: RIDER.phone,
        pickupLocation:      { lat: RIDER.lat,       lng: RIDER.lng,       address: RIDER.address },
        destinationLocation: { lat: DESTINATION.lat, lng: DESTINATION.lng, address: DESTINATION.address },
        
        
        originalFare: 5000,    
        discountAmount: 1500,  
        fare: 3500,            
        
        distance: 3.8,         
        estimatedDuration: 9,  
        paymentMethod: 'cash', 
        tripType: 'taxi', 
        riderType: 'regularTaxi',
        isRush: false, 
        isPlusTrip: false, 
        isRoundTrip: false,
        waitingTime: 0, 
        additionalStops: [], 
        notes: '', 
        status: 'pending',
        nearbyDriverIds,
    };

    let createdTripId;
    try {
        const res = await axios.post(`${BASE_URL}/api/trips`, tripData, { headers });
        const trip = res.data?.trip || res.data;
        createdTripId = trip?._id || trip?.id || tripId;
        console.log('\n' + '═'.repeat(60));
        console.log(`🎉 تم إرسال الطلب وإشعار السائق بنجاح! ID: ${createdTripId}`);
        console.log(`📍 الانطلاق: ${tripData.pickupLocation.address}`);
        console.log(`📍 الوصول  : ${tripData.destinationLocation.address}`);
        console.log(`💰 الأجرة الأصلية  : ${tripData.originalFare} د.ع`);
        console.log(`🎁 الخصم المقتطع : ${tripData.discountAmount} د.ع`);
        console.log(`💵 المطلوب نقداً  : ${tripData.fare} د.ع (ستضاف الـ 1500 د.ع لمحفظتك)`);
        console.log('═'.repeat(60));
    } catch (err) {
        console.error('\n❌ فشل إنشاء وإرسال طلب الرحلة:');
        err.response ? console.error(`HTTP ${err.response.status}:`, err.response.data) : console.error(err.message);
        return;
    }

    
    console.log('\n⏳ بانتظار قبول الرحلة من السائق (مراقبة الحالة كل 3 ثوانٍ)...\n');
    let attempts = 0, lastStatus = '';
    const iv = setInterval(async () => {
        try {
            const res = await axios.get(`${BASE_URL}/api/trips/${createdTripId}`, { headers });
            const status = res.data?.trip?.status || res.data?.status || 'unknown';
            if (status !== lastStatus) {
                lastStatus = status;
                console.log(`\n[${ts()}] 📌 حالة المشوار الحالية: ${status}`);
                if (status === 'accepted') { 
                    console.log('🎉 تم قبول الرحلة وبدأ السائق بالتحرك فوراً! ✅'); 
                    clearInterval(iv); 
                } else if (status === 'cancelled') { 
                    console.log('⚠️ تم إلغاء الرحلة.'); 
                    clearInterval(iv); 
                }
            } else {
                process.stdout.write('.');
            }
        } catch (_) { 
            process.stdout.write('x'); 
        }
        if (++attempts >= 40) { 
            console.log('\n⏰ انتهت مهلة قبول الرحلة تلقائياً.'); 
            clearInterval(iv); 
        }
    }, 3000);
}

run();

















































































    







        




        




















































