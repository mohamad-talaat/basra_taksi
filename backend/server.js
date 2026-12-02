// server.js — Orchestrator فقط: يجهّز التبعيات ثم يربط الوحدات بنفس ترتيب التسجيل الأصلي تماماً.
// (الترتيب مهم في Express: shadowing / middleware قبل routes). لا منطق أعمال هنا.
const deps = require('./lib/deps');
const helpers = require('./lib/helpers');
const { app, server, security, io, socketIO } = require('./lib/app_factory')(deps);
module.exports.io = io;

const ctx = { ...deps, ...helpers, rootDir: __dirname, app, server, security, io, socketIO };

[
  './middleware/base_stack',
  './routes/early_mounts',
  './routes/finance_forward_routes',
  './routes/voucher_redeem_routes',
  './middleware/api_guards',
  './lib/db_connect',
  './routes/active_trip_routes',
  './routes/app_version_routes',
  './routes/upload_routes',
  './routes/ad_routes',
  './routes/user_routes',
  './routes/driver_routes',
  './routes/trip_location_routes',
  './routes/trip_share_routes',
  './routes/trip_chat_mounts',
  './routes/driver_pending_routes',
  './routes/transaction_voucher_routes',
  './routes/ratings_routes',
  './routes/ratings_detail_routes',
  './routes/report_routes',
  './routes/user_status_stats_routes',
  './routes/admin_action_routes',
  './lib/socket_inline',
  './routes/system_routes',
  './middleware/terminal_handlers',
  './lib/background_jobs',
  './lib/start_server',
].forEach((m) => require(m)(ctx));
