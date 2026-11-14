#!/usr/bin/env bash
# =============================================================================
# setup_mongo_security.sh — تأمين MongoDB لتطبيق Basra Taxi (شغّله على السيرفر كـ root)
#
#   1) نسخة احتياطية كاملة (mongodump) قبل أي تغيير
#   2) إنشاء مستخدم إداري basra_dba  + مستخدم التطبيق basra_app_user بصلاحية readWrite فقط على قاعدة basra_taxi
#      (اختياري STRICT_ROLE=1: دور مخصص بلا صلاحية remove على الجداول المالية = حماية على مستوى قاعدة البيانات)
#   3) تفعيل  security.authorization: enabled  و  net.bindIp: 127.0.0.1  في /etc/mongod.conf
#   4) إعادة التشغيل + اختبار الاتصال بالمستخدم الجديد + كتابة سطر MONGODB_URI الجديد في ملف سري
#
# الاستخدام:
#   sudo DB_NAME=basra_taxi bash setup_mongo_security.sh
#   sudo DB_NAME=basra_taxi STRICT_ROLE=1 bash setup_mongo_security.sh
#
# ⚠️ قبل التشغيل: تأكد من اسم القاعدة الفعلي:
#    mongosh --quiet --eval 'db.adminCommand({listDatabases:1}).databases.map(d=>d.name)'
#    (كود السيرفر الافتراضي 'taxibasra' بينما .env يشير على الأرجح إلى 'basra_taxi' — DB_NAME يجب أن يطابق .env)
# =============================================================================
set -euo pipefail

DB_NAME="${DB_NAME:-basra_taxi}"
APP_USER="${APP_USER:-basra_app_user}"
DBA_USER="${DBA_USER:-basra_dba}"
STRICT_ROLE="${STRICT_ROLE:-0}"
CONF="/etc/mongod.conf"
BACKUP_DIR="/root/mongo_backup_$(date +%Y%m%d_%H%M%S)"
CRED_FILE="/root/basra_mongo_credentials.txt"
# مجموعات غير مالية يُسمح بحذفها (مسح دوري للمحادثات/الإشعارات) — تحقق من أسمائها بـ: show collections
REMOVABLE="${REMOVABLE:-messages chats notifications adminnotifications ratings supportchats supportchatmessages tripchats tripchatmessages}"

[ "$(id -u)" -eq 0 ] || { echo "شغّل السكريبت كـ root (sudo)"; exit 1; }
command -v mongosh >/dev/null || { echo "mongosh غير مثبت"; exit 1; }

echo "▶ التحقق من وجود القاعدة $DB_NAME ..."
EXISTS=$(mongosh --quiet --eval "db.getMongo().getDBNames().includes('$DB_NAME')" || echo false)
if [ "$EXISTS" != "true" ]; then
  echo "❌ القاعدة $DB_NAME غير موجودة. القواعد الحالية:"
  mongosh --quiet --eval "db.getMongo().getDBNames()"
  echo "أعد التشغيل مع DB_NAME=<الاسم الصحيح>"; exit 1
fi

echo "▶ [1/5] نسخة احتياطية → $BACKUP_DIR"
mkdir -p "$BACKUP_DIR" && mongodump --quiet --out "$BACKUP_DIR"
echo "   تم. (انسخها خارج السيرفر أيضاً)"

APP_PASS="$(openssl rand -base64 36 | tr -dc 'A-Za-z0-9' | head -c 40)"
DBA_PASS="$(openssl rand -base64 36 | tr -dc 'A-Za-z0-9' | head -c 40)"

echo "▶ [2/5] إنشاء المستخدمين (قبل تفعيل المصادقة)"
mongosh --quiet <<EOF
const admin = db.getSiblingDB('admin');
if (!admin.getUser('$DBA_USER')) {
  admin.createUser({ user: '$DBA_USER', pwd: '$DBA_PASS',
    roles: [ { role: 'userAdminAnyDatabase', db: 'admin' }, { role: 'dbAdminAnyDatabase', db: 'admin' }, { role: 'backup', db: 'admin' }, { role: 'restore', db: 'admin' } ] });
  print('created $DBA_USER');
} else { print('$DBA_USER exists — password unchanged'); }

const app = db.getSiblingDB('$DB_NAME');
let appRoles = [ { role: 'readWrite', db: '$DB_NAME' } ];

if ('$STRICT_ROLE' === '1') {
  // دور بلا remove على كل الجداول إلا القائمة غير المالية ⇒ حتى لو اخترق أحد السيرفر لا يمكنه مسح users/trips/transactions
  const base = ['find','insert','update','createIndex','createCollection','listIndexes','listCollections','collStats','dbStats','changeStream'];
  const removable = '$REMOVABLE'.split(' ').filter(Boolean);
  const privileges = [ { resource: { db: '$DB_NAME', collection: '' }, actions: base } ];
  removable.forEach(c => privileges.push({ resource: { db: '$DB_NAME', collection: c }, actions: ['remove'] }));
  try { app.dropRole('basraAppNoDelete'); } catch (e) {}
  app.createRole({ role: 'basraAppNoDelete', privileges, roles: [] });
  appRoles = [ { role: 'basraAppNoDelete', db: '$DB_NAME' } ];
  print('strict role basraAppNoDelete created');
}

if (app.getUser('$APP_USER')) app.dropUser('$APP_USER');
app.createUser({ user: '$APP_USER', pwd: '$APP_PASS', roles: appRoles });
print('created $APP_USER on $DB_NAME with roles ' + JSON.stringify(appRoles));
EOF

echo "▶ [3/5] تعديل $CONF (نسخة احتياطية: $CONF.bak.*)"
cp -a "$CONF" "$CONF.bak.$(date +%s)"
python3 - "$CONF" <<'PY'
import sys, re
p = sys.argv[1]
s = open(p).read()

# security.authorization
if re.search(r'^security:', s, re.M):
    if re.search(r'^\s+authorization:', s, re.M):
        s = re.sub(r'^(\s+)authorization:.*$', r'\1authorization: enabled', s, flags=re.M)
    else:
        s = re.sub(r'^security:\s*$', 'security:\n  authorization: enabled', s, flags=re.M)
else:
    s = re.sub(r'^#\s*security:\s*$', 'security:', s, flags=re.M)
    if not re.search(r'^security:', s, re.M):
        s = s.rstrip('\n') + '\n\nsecurity:\n  authorization: enabled\n'
    elif not re.search(r'^\s+authorization:', s, re.M):
        s = re.sub(r'^security:\s*$', 'security:\n  authorization: enabled', s, flags=re.M)

# net.bindIp = 127.0.0.1 فقط (لا وصول من الإنترنت)
if re.search(r'^\s+bindIp:', s, re.M):
    s = re.sub(r'^(\s+)bindIp:.*$', r'\1bindIp: 127.0.0.1', s, flags=re.M)
elif re.search(r'^net:', s, re.M):
    s = re.sub(r'^net:\s*$', 'net:\n  bindIp: 127.0.0.1', s, flags=re.M)
else:
    s = s.rstrip('\n') + '\n\nnet:\n  port: 27017\n  bindIp: 127.0.0.1\n'
open(p, 'w').write(s)
print(s)
PY

echo "▶ [4/5] إعادة تشغيل mongod"
systemctl restart mongod
sleep 3
systemctl is-active --quiet mongod || { echo "❌ mongod لم يعمل — استرجع: cp $CONF.bak.* $CONF && systemctl restart mongod"; exit 1; }

echo "▶ [5/5] اختبار"
if mongosh --quiet "mongodb://127.0.0.1:27017/$DB_NAME" --eval 'db.getCollectionNames().length' >/dev/null 2>&1; then
  echo "❌ الاتصال بدون مصادقة ما زال يعمل!"; exit 1
else
  echo "   ✅ الاتصال بدون مصادقة مرفوض"
fi
mongosh --quiet "mongodb://$APP_USER:$APP_PASS@127.0.0.1:27017/$DB_NAME?authSource=$DB_NAME" \
  --eval 'print("   ✅ app user OK, collections: " + db.getCollectionNames().length)'

umask 077
cat > "$CRED_FILE" <<EOF
# Basra Taxi MongoDB credentials — احذف هذا الملف بعد نسخ القيم إلى .env
MONGODB_URI=mongodb://$APP_USER:$APP_PASS@127.0.0.1:27017/$DB_NAME?authSource=$DB_NAME
DBA_USER=$DBA_USER
DBA_PASS=$DBA_PASS
EOF
chmod 600 "$CRED_FILE"

cat <<MSG

════════════════════════════════════════════════════════════════
✅ تم. الخطوات التالية (يدوياً):
 1) انسخ سطر MONGODB_URI من $CRED_FILE إلى backend/.env  (سطر واحد)
 2) pm2 restart all --update-env      ← السيرفر يحتاج URI الجديد وإلا سيفشل الاتصال
 3) تحقق:  pm2 logs --lines 30   (يجب أن ترى: MongoDB connected)
 4) احذف $CRED_FILE بعد النسخ، واحفظ كلمة DBA في مدير كلمات مرور
 5) جدار الحماية:
      ufw deny 27017/tcp ; ufw deny 6379/tcp ; ufw status
    وتأكد أن Redis أيضاً على 127.0.0.1:  grep -E '^bind|^protected-mode|^requirepass' /etc/redis/redis.conf
 6) تحقق أن المنفذ مغلق من الخارج (من جهازك):  nc -vz 5.9.160.113 27017   ← يجب أن يفشل
════════════════════════════════════════════════════════════════
للتراجع الكامل:  cp $CONF.bak.* $CONF && systemctl restart mongod  ثم أعد MONGODB_URI القديم.
MSG
