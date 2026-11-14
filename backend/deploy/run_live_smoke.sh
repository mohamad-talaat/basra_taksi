#!/usr/bin/env bash
# =============================================================================
# run_live_smoke.sh — اختبار تكامل الحمايات على السيرفر الحي ضد قاعدة اختبار مؤقتة فقط
#
# الضمانات:
#   • لا يلمس مجلد الإنتاج ولا قاعدة basra_taxi: يعمل في /tmp/bt_smoke وعلى قاعدة basra_taxi_test (تُمسح قبل وبعد)
#   • يرفض التشغيل إن لم ينتهِ اسم القاعدة بـ _test
#   • يستعمل firebase key وهمي وأسرار عشوائية، والسيرفر التجريبي يستمع على 127.0.0.1:3999 فقط
#   • لا يستعمل .env الحقيقي (التاربول لا يحتوي .env ولا مفاتيح)
#
# الاستخدام:
#   scp bt_smoke.tgz deploy/run_live_smoke.sh root@5.9.160.113:/tmp/
#   ssh root@5.9.160.113 'bash /tmp/run_live_smoke.sh /tmp/bt_smoke.tgz'
#   (إن كانت المصادقة مفعّلة في mongod:  TEST_MONGO_URI='mongodb://basra_dba:***@127.0.0.1:27017/basra_taxi_test?authSource=admin' bash ...)
# =============================================================================
set -euo pipefail

TGZ="${1:?usage: run_live_smoke.sh /path/to/bt_smoke.tgz}"
WORK="/tmp/bt_smoke"
TEST_MONGO_URI="${TEST_MONGO_URI:-mongodb://127.0.0.1:27017/basra_taxi_test}"
DB_NAME="${TEST_MONGO_URI%%\?*}"; DB_NAME="${DB_NAME##*/}"

[[ "$DB_NAME" == *_test ]] || { echo "❌ اسم قاعدة الاختبار يجب أن ينتهي بـ _test (الحالي: $DB_NAME)"; exit 4; }
command -v node >/dev/null || { echo "❌ node غير مثبت"; exit 1; }
if ss -ltn 2>/dev/null | grep -q ':3999 '; then echo "❌ المنفذ 3999 مستخدم"; exit 1; fi

cleanup() {
  echo "▶ تنظيف…"
  command -v mongosh >/dev/null && mongosh --quiet "$TEST_MONGO_URI" --eval 'db.dropDatabase().ok' >/dev/null 2>&1 || true
  rm -rf "$WORK"
}
trap cleanup EXIT

echo "▶ تجهيز $WORK"
rm -rf "$WORK"; mkdir -p "$WORK"
tar xzf "$TGZ" -C "$WORK"
cd "$WORK"
[ ! -f .env ] || { echo "❌ وُجد .env داخل التاربول — أوقفت الاختبار"; exit 1; }

echo "▶ npm install (نسخة معزولة، لا تؤثر على الإنتاج)"
npm install --no-audit --no-fund --loglevel=error

echo "▶ تشغيل الاختبار على $DB_NAME"
export TEST_MONGO_URI BIND_HOST=127.0.0.1
timeout 300 node scripts/security_smoke_test.js
echo "✅ انتهى الاختبار"
