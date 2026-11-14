'use strict';
/**
 * scripts/create_admin.js — إنشاء أدمن من سطر الأوامر (لأن POST /api/admin/create صار يتطلب أدمن JWT)
 * الاستخدام:  node scripts/create_admin.js admin@example.com "كلمة-سر-قوية-12+"
 * أو لتغيير كلمة مرور أدمن موجود:  node scripts/create_admin.js admin@example.com "كلمة-جديدة" --reset
 */
require('dotenv').config({ path: require('path').resolve(__dirname, '..', '.env') });
const mongoose = require('mongoose');
const bcrypt = require('bcryptjs');
const models = require('../models');

(async () => {
  const [email, password, flag] = process.argv.slice(2);
  if (!email || !password || password.length < 12) {
    console.error('Usage: node scripts/create_admin.js <email> <password (12+ chars)> [--reset]');
    process.exit(1);
  }
  await mongoose.connect(process.env.MONGODB_URI || 'mongodb://127.0.0.1:27017/basra_taxi');
  const mail = email.trim().toLowerCase();
  const hash = await bcrypt.hash(password, 12);
  const existing = await models.Admin.findOne({ email: mail });

  if (existing) {
    if (flag !== '--reset') { console.error('Admin exists. Use --reset to change password.'); process.exit(2); }
    await models.Admin.updateOne({ _id: existing._id }, { $set: { password: hash, isActive: true }, $inc: { tokenVersion: 1 } });
    console.log(`✅ Password reset for ${mail} (all old sessions revoked)`);
  } else {
    const id = `admin_${Date.now()}`;
    await new models.Admin({
      _id: id, uid: id, email: mail, username: mail.split('@')[0], name: 'Admin',
      password: hash, role: 'admin', permissions: ['*'], isActive: true, createdAt: new Date(),
    }).save();
    console.log(`✅ Admin created: ${mail}`);
  }
  await mongoose.disconnect();
})().catch((e) => { console.error(e); process.exit(1); });
