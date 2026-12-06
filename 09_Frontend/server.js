/* =====================================================================
   Smart Car Showroom - web back end
   SECURITY MODEL
   - ONE SQL service login (role_AppService). It has no table rights. After a person logs in, every request
     runs   EXECUTE AS USER 'app_u_<role>'   so SQL Server itself enforces that role's views and procedures.
   - The browser NEVER sends a user id: the id comes from the server-side session and is injected into every
     procedure call (@userId). Procedures re-check the permission matrix and branch rules.
   - Only whitelisted procedures / views are reachable; all values are bound parameters (no string-built SQL
     except identifiers that pass a strict regex and an existence check).
   - Helmet headers, rate limits on login/public forms, HttpOnly + SameSite=Strict session cookie, idle timeout,
     session id regenerated at login, CSRF guard (custom header + JSON only), generic error messages for login.
   ===================================================================== */
require('dotenv').config();
const path = require('path');
const express = require('express');
const session = require('express-session');
const helmet = require('helmet');
const rateLimit = require('express-rate-limit');
const sql = require('mssql');

const cfg = {
  server: process.env.DB_SERVER || 'localhost',
  port: parseInt(process.env.DB_PORT || '1433', 10),
  database: process.env.DB_NAME || 'CarShowroomDB',
  user: process.env.DB_USER,
  password: process.env.DB_PASSWORD,
  pool: { max: 10, min: 0, idleTimeoutMillis: 30000 },
  options: {
    encrypt: process.env.DB_ENCRYPT !== 'false',
    trustServerCertificate: process.env.DB_TRUST_CERT !== 'false',
    enableArithAbort: true,                       // needed by the indexed view
    // Always Encrypted (after 08_always_encrypted.ps1): set DB_COLUMN_ENCRYPTION=true and use msnodesqlv8 / a driver with AE support
  },
  requestTimeout: 60000,
};
if (!cfg.user || !cfg.password) { console.error('Missing DB_USER / DB_PASSWORD in .env'); process.exit(1); }

let poolPromise;
function getPool() {
  if (!poolPromise) {
    poolPromise = new sql.ConnectionPool(cfg).connect().catch((e) => { poolPromise = null; throw e; });
  }
  return poolPromise;
}

/* ---------------- roles -> impersonation users ---------------- */
const ROLE_USER = {
  'Administrator': 'app_u_administrator',
  'Sales Consultant': 'app_u_sales',
  'Workshop Manager': 'app_u_workshop',
  'Inventory Manager': 'app_u_inventory',
  'Finance Officer': 'app_u_finance',
};

/* ---------------- the one function that touches the database ---------------- */
const T = {
  int: sql.Int, bigint: sql.BigInt, dec: sql.Decimal(12, 2), str: sql.NVarChar(sql.MAX),
  dt: sql.DateTime2, date: sql.Date,
};

// ctx = { userId, branchId, impersonate }  inputs = { name: [type, value] }
async function run(ctx, body, inputs = {}) {
  const pool = await getPool();
  const req = pool.request();
  req.input('__uid', sql.Int, ctx.userId == null ? null : ctx.userId);
  req.input('__bid', sql.Int, ctx.branchId == null ? null : ctx.branchId);
  for (const [k, [t, v]] of Object.entries(inputs)) req.input(k, t, v);
  const imp = ctx.impersonate;
  if (imp && !Object.values(ROLE_USER).includes(imp)) throw new Error('bad impersonation target');
  const text = `
BEGIN TRY REVERT; END TRY BEGIN CATCH END CATCH;
EXEC sys.sp_set_session_context N'userId', @__uid;
EXEC sys.sp_set_session_context N'branchId', @__bid;
${imp ? `EXECUTE AS USER = N'${imp}';
BEGIN TRY
${body}
END TRY
BEGIN CATCH
  REVERT; THROW;
END CATCH;
REVERT;` : body}`;
  try {
    return await req.query(text);
  } catch (e) {
    // an impersonation context must never leak into the pooled connection
    try { await (await getPool()).request().query('BEGIN TRY REVERT; END TRY BEGIN CATCH END CATCH;'); } catch (_) { /* ignore */ }
    throw e;
  }
}

function dbError(e) {
  const number = e.number || (e.originalError && e.originalError.info && e.originalError.info.number) || 0;
  let message = e.message || 'Database error';
  let status = 400;
  if (number === 50081 || number === 50082 || number === 229 || number === 230) status = 403;
  if (number === 50080 || number === 50101 || number === 50100) status = 401;
  if (number === 50100) status = 429;
  if (!number || (number < 50000 && number !== 229 && number !== 230)) {
    // technical error (connection, syntax, timeout): do not leak details to the browser
    console.error('[db]', e.message);
    message = 'The database could not complete the request.';
    status = 500;
  }
  return { status, body: { error: message, code: number } };
}

/* ---------------- procedure whitelist (name -> inputs / outputs) ---------------- */
// in: [name, type, required]   out: [name, sqlType]   userParam: procedure parameter that receives the session user id
const P = {
  SubmitInquiry: { userParam: 'userId', in: [['fullName','str',1],['cnic','str',1],['phone','str',1],['branchId','int',1],['inquiryType','str',1],['variantId','int'],['email','str'],['address','str'],['source','str']], out: [['inquiryId','INT'],['customerId','INT'],['assignedConsultantId','INT']] },
  AutoAssignLeads: { userParam: 'userId', in: [['branchId','int']], out: [['assigned','INT']] },
  AssignConsultant: { userParam: 'userId', in: [['inquiryId','int',1],['consultantId','int',1]], out: [['assignmentId','INT']] },
  SetAssignmentStatus: { userParam: 'userId', in: [['assignmentId','int',1],['newStatus','str',1]], out: [] },
  UpdateInquiryStatus: { userParam: 'userId', in: [['inquiryId','int',1],['newStatus','str',1]], out: [] },
  ScheduleTestDrive: { userParam: 'userId', in: [['inquiryId','int',1],['vehicleId','int',1],['scheduledAt','dt',1]], out: [['testDriveId','INT']] },
  BookVehicle: { userParam: 'userId', in: [['inquiryId','int',1],['vehicleId','int',1],['advanceAmount','dec'],['discountAmount','dec'],['approvalId','int'],['consultantId','int']], out: [['bookingId','INT']] },
  CancelBooking: { userParam: 'userId', in: [['bookingId','int',1]], out: [] },
  DeliverVehicle: { userParam: 'userId', in: [['bookingId','int',1],['handoverNotes','str']], out: [['deliveryId','INT']] },
  CreateSaleInvoice: { userParam: 'userId', in: [['bookingId','int',1]], out: [['invoiceId','INT']] },
  AddInvoiceItem: { userParam: 'userId', in: [['invoiceId','int',1],['itemId','int',1],['quantity','int',1]], out: [] },
  RecordPayment: { userParam: 'userId', in: [['paymentType','str',1],['amount','dec',1],['invoiceId','int'],['bookingId','int']], out: [['paymentId','INT'],['invoiceStatus','NVARCHAR(10)']] },
  RequestApproval: { userParam: 'userId', in: [['requestType','str',1],['amount','dec'],['remarks','str'],['requiredRoleId','int']], out: [['approvalId','INT']] },
  DecideApproval: { userParam: 'userId', in: [['approvalId','int',1],['decision','str',1],['comments','str']], out: [] },
  RequestRefund: { userParam: 'userId', in: [['paymentId','int',1],['amount','dec',1],['reason','str',1]], out: [['refundId','INT']] },
  ProcessRefund: { userParam: 'userId', in: [['refundId','int',1]], out: [] },
  RequestVehicleTransfer: { userParam: 'userId', in: [['vehicleId','int',1],['toBranchId','int',1],['remarks','str']], out: [['transferId','INT']] },
  AdvanceVehicleTransfer: { userParam: 'userId', in: [['transferId','int',1],['newStatus','str',1]], out: [] },
  RequestStockTransfer: { userParam: 'userId', in: [['itemId','int',1],['fromBranchId','int',1],['toBranchId','int',1],['quantity','int',1],['remarks','str']], out: [['transferId','INT']] },
  AdvanceStockTransfer: { userParam: 'userId', in: [['transferId','int',1],['newStatus','str',1]], out: [] },
  OpenServiceJob: { userParam: 'userId', in: [['vehicleId','int',1],['jobType','str',1],['dueAt','dt',1],['priority','str'],['inquiryId','int']], out: [['jobId','INT'],['branchId','INT']] },
  StartServiceJob: { userParam: 'userId', in: [['jobId','int',1]], out: [['bayId','INT']] },
  CompleteServiceJob: { userParam: 'userId', in: [['jobId','int',1]], out: [] },
  IssuePartToJob: { userParam: 'userId', in: [['jobId','int',1],['itemId','int',1],['quantity','int',1]], out: [] },
  ConsumePart: { userParam: 'userId', in: [['jobId','int',1],['itemId','int',1],['quantity','int',1]], out: [] },
  CreateServiceInvoice: { userParam: 'userId', in: [['jobId','int',1],['labourCharge','dec',1]], out: [['invoiceId','INT']] },
  EscalateOverdueJobs: { userParam: 'userId', in: [['branchId','int']], out: [['escalated','INT']] },
  CreateProcurementOrder: { userParam: 'userId', in: [['branchId','int',1],['supplierId','int',1],['orderType','str',1],['itemsJson','str',1]], out: [['orderId','INT'],['approvalId','INT']] },
  SetProcurementStatus: { userParam: 'userId', in: [['orderId','int',1],['newStatus','str',1]], out: [] },
  ReceiveProcurementItems: { userParam: 'userId', in: [['orderItemId','int',1],['quantity','int',1]], out: [] },
  RecordExpense: { userParam: 'userId', in: [['branchId','int',1],['category','str',1],['amount','dec',1],['expenseDate','date',1],['description','str'],['orderId','int'],['jobId','int']], out: [['expenseId','INT']] },
  RegisterUser: { userParam: 'adminUserId', in: [['username','str',1],['password','str',1],['fullName','str',1],['email','str',1],['roleId','int',1],['branchId','int',1]], out: [['newUserId','INT']] },
  ChangePassword: { userParam: 'userId', in: [['oldPassword','str',1],['newPassword','str',1]], out: [] },
};

function coerce(type, raw, name) {
  if (raw === undefined || raw === null || raw === '') return undefined;
  switch (type) {
    case 'int': case 'bigint': {
      const n = Number(raw);
      if (!Number.isInteger(n)) throw Object.assign(new Error(`"${name}" must be a whole number.`), { number: 50097 });
      return n;
    }
    case 'dec': {
      const n = Number(raw);
      if (!Number.isFinite(n)) throw Object.assign(new Error(`"${name}" must be a number.`), { number: 50097 });
      return n;
    }
    case 'dt': case 'date': {
      let s = String(raw);
      if (type === 'date' && s.length === 10) s += 'T00:00:00Z';
      else if (s.length === 16) s += ':00Z';
      else if (!/[zZ]|[+-]\d\d:\d\d$/.test(s)) s += 'Z';
      const d = new Date(s);
      if (isNaN(d.getTime())) throw Object.assign(new Error(`"${name}" is not a valid date.`), { number: 50097 });
      return d;
    }
    default: {
      const s = String(raw).trim();
      if (s.length > 4000) throw Object.assign(new Error(`"${name}" is too long.`), { number: 50097 });
      return s;
    }
  }
}

async function callProc(ctx, name, body, userIdForProc) {
  const spec = P[name];
  if (!spec) throw Object.assign(new Error('Unknown operation.'), { number: 50099 });
  const inputs = {}; const args = [];
  if (spec.userParam) { inputs[`p_${spec.userParam}`] = [sql.Int, userIdForProc == null ? null : userIdForProc]; if (userIdForProc != null) args.push(`@${spec.userParam} = @p_${spec.userParam}`); }
  for (const [n, t, req] of spec.in) {
    const v = coerce(t, body ? body[n] : undefined, n);
    if (v === undefined) { if (req) throw Object.assign(new Error(`"${n}" is required.`), { number: 50097 }); continue; }
    inputs[`p_${n}`] = [T[t], v]; args.push(`@${n} = @p_${n}`);
  }
  const decl = spec.out.map(([n, t]) => `DECLARE @o_${n} ${t} = NULL;`).join('\n');
  const outs = spec.out.map(([n]) => `@${n} = @o_${n} OUTPUT`);
  const sel = spec.out.length ? `SELECT ${spec.out.map(([n]) => `@o_${n} AS [${n}]`).join(', ')};` : '';
  const text = `${decl}\nEXEC app.usp_${name} ${[...args, ...outs].join(', ')};\n${sel}`;
  const res = await run(ctx, text, inputs);
  return spec.out.length ? (res.recordsets[res.recordsets.length - 1] || [{}])[0] : {};
}

/* ---------------- express ---------------- */
const app = express();
app.disable('x-powered-by');
app.set('trust proxy', 1);
app.use(helmet());
app.use(express.json({ limit: '100kb' }));
app.use(session({
  name: 'showroom.sid',
  secret: process.env.SESSION_SECRET || 'dev-only-secret',
  resave: false, saveUninitialized: false, rolling: true,
  cookie: { httpOnly: true, sameSite: 'strict', secure: process.env.SECURE_COOKIE === 'true', maxAge: parseInt(process.env.IDLE_MINUTES || '30', 10) * 60 * 1000 },
}));

// CSRF guard: every state-changing call must be JSON + carry our custom header (a cross-site form cannot do both)
app.use('/api', (req, res, next) => {
  if (['POST', 'PUT', 'DELETE', 'PATCH'].includes(req.method)) {
    if (req.get('X-Requested-With') !== 'showroom' || !req.is('application/json')) return res.status(403).json({ error: 'Blocked by CSRF protection.' });
  }
  next();
});

const loginLimiter = rateLimit({ windowMs: 15 * 60 * 1000, limit: 20, standardHeaders: true, legacyHeaders: false, message: { error: 'Too many attempts. Try again later.' } });
const publicLimiter = rateLimit({ windowMs: 60 * 60 * 1000, limit: 30, standardHeaders: true, legacyHeaders: false, message: { error: 'Too many requests from this address. Try again later.' } });

function handle(fn) {
  return async (req, res) => {
    try { await fn(req, res); } catch (e) { const r = dbError(e); res.status(r.status).json(r.body); }
  };
}
function auth(req, res, next) {
  if (!req.session.user) return res.status(401).json({ error: 'Please sign in.' });
  next();
}
const ctxOf = (req) => ({ userId: req.session.user.userId, branchId: req.session.user.branchId, impersonate: ROLE_USER[req.session.user.roleName] });

/* ---- public (no login) ---- */
app.get('/api/public/catalog', publicLimiter, handle(async (req, res) => {
  const r = await run({ impersonate: 'app_u_sales' }, 'SELECT variantId, makeName, modelName, variantName, transmission, basePrice FROM shared.vw_Catalog;');
  res.json(r.recordset);
}));
app.get('/api/public/branches', publicLimiter, handle(async (req, res) => {
  const r = await run({ impersonate: 'app_u_sales' }, 'SELECT branchId, branchName, city FROM shared.vw_Branches;');
  res.json(r.recordset);
}));
app.post('/api/public/inquiry', publicLimiter, handle(async (req, res) => {
  const b = { ...req.body, source: ['Website', 'MobileApp'].includes(req.body.source) ? req.body.source : 'Website' };
  const out = await callProc({ userId: null, branchId: null, impersonate: null }, 'SubmitInquiry', b, null);
  res.json({ ok: true, inquiryId: out.inquiryId });
}));

/* ---- authentication ---- */
app.post('/api/login', loginLimiter, handle(async (req, res) => {
  const username = String(req.body.username || '').trim(); const password = String(req.body.password || '');
  if (!username || !password) return res.status(400).json({ error: 'Enter username and password.' });
  const r = await run({ userId: null, branchId: null, impersonate: null },
    `DECLARE @u INT, @s BIGINT, @r NVARCHAR(50), @b INT, @fn NVARCHAR(100), @bn NVARCHAR(100);
     EXEC app.usp_Login @username = @username, @password = @password, @ipAddress = @ip, @deviceInfo = @dev,
          @userId = @u OUTPUT, @sessionId = @s OUTPUT, @roleName = @r OUTPUT, @branchId = @b OUTPUT;
     EXEC app.usp_SessionInfo @userId = @u, @fullName = @fn OUTPUT, @branchName = @bn OUTPUT;
     SELECT @u AS userId, @s AS sessionId, @r AS roleName, @b AS branchId, @fn AS fullName, @bn AS branchName;`,
    { username: [sql.NVarChar(50), username], password: [sql.NVarChar(200), password],
      ip: [sql.NVarChar(45), (req.ip || '').slice(0, 45)], dev: [sql.NVarChar(200), String(req.get('user-agent') || '').slice(0, 200)] });
  const u = r.recordset[0];
  if (!u || !ROLE_USER[u.roleName]) return res.status(403).json({ error: 'This account has no application role.' });
  req.session.regenerate((err) => {
    if (err) return res.status(500).json({ error: 'Could not start the session.' });
    req.session.user = { userId: u.userId, sessionId: u.sessionId, roleName: u.roleName, branchId: u.branchId, fullName: u.fullName, branchName: u.branchName };
    res.json({ user: req.session.user });
  });
}));
app.get('/api/me', (req, res) => req.session.user ? res.json({ user: req.session.user }) : res.status(401).json({ error: 'Not signed in.' }));
app.post('/api/logout', handle(async (req, res) => {
  const u = req.session.user;
  if (u) await run({ userId: null, branchId: null, impersonate: null }, 'EXEC app.usp_Logout @sessionId = @sid;', { sid: [sql.BigInt, u.sessionId] }).catch(() => {});
  req.session.destroy(() => { res.clearCookie('showroom.sid'); res.json({ ok: true }); });
}));

/* ---- data: whitelisted views ---- */
const SCHEMAS = ['sales', 'workshop', 'inventory', 'finance', 'rpt', 'shared'];
const IDENT = /^[A-Za-z][A-Za-z0-9_]{0,60}$/;
function viewName(schema, name) {
  if (!SCHEMAS.includes(schema) || !IDENT.test(name) || !name.startsWith('vw_')) throw Object.assign(new Error('Unknown view.'), { number: 50099 });
  return `[${schema}].[${name}]`;
}
app.get('/api/view/:schema/:name', auth, handle(async (req, res) => {
  const v = viewName(req.params.schema, req.params.name);
  const limit = Math.min(Math.max(parseInt(req.query.limit || '500', 10) || 500, 1), 2000);
  const r = await run(ctxOf(req), `SELECT TOP (${limit}) * FROM ${v} ORDER BY 1 DESC;`);
  res.json({ columns: r.recordset.columns ? Object.keys(r.recordset.columns) : [], rows: r.recordset });
}));
// grouped numbers for charts: ?group=col&sum=col  or  ?group=col&count=1   (columns checked against the view)
app.get('/api/agg/:schema/:name', auth, handle(async (req, res) => {
  const v = viewName(req.params.schema, req.params.name);
  const group = String(req.query.group || ''); const sum = req.query.sum ? String(req.query.sum) : null;
  if (!IDENT.test(group) || (sum && !IDENT.test(sum))) throw Object.assign(new Error('Bad column.'), { number: 50099 });
  const body = `
    IF COL_LENGTH(N'${v.replace(/'/g, '')}', N'${group}') IS NULL ${sum ? `OR COL_LENGTH(N'${v.replace(/'/g, '')}', N'${sum}') IS NULL` : ''} THROW 50099, 'Unknown column.', 1;
    SELECT TOP (30) CAST([${group}] AS NVARCHAR(80)) AS k, ${sum ? `SUM(CAST([${sum}] AS FLOAT))` : 'COUNT(*)'} AS v
    FROM ${v} GROUP BY [${group}] ORDER BY v DESC;`;
  const r = await run(ctxOf(req), body);
  res.json(r.recordset);
}));

/* ---- actions: whitelisted procedures; the user id always comes from the session ---- */
app.post('/api/proc/:name', auth, handle(async (req, res) => {
  const out = await callProc(ctxOf(req), req.params.name, req.body || {}, req.session.user.userId);
  res.json({ ok: true, result: out });
}));

/* ---- administrator-only helpers ---- */
const adminOnly = (req, res, next) => (req.session.user.roleName === 'Administrator' ? next() : res.status(403).json({ error: 'Administrators only.' }));
app.get('/api/admin/users', auth, adminOnly, handle(async (req, res) => {
  const r = await run(ctxOf(req), 'EXEC app.usp_AdminUsers;');
  res.json({ rows: r.recordset });
}));
app.get('/api/admin/sessions', auth, adminOnly, handle(async (req, res) => {
  const r = await run(ctxOf(req), 'EXEC app.usp_AdminSessions;');
  res.json({ rows: r.recordset });
}));
app.get('/api/admin/lookups', auth, adminOnly, handle(async (req, res) => {
  const r = await run(ctxOf(req), 'EXEC app.usp_AdminLookups;');
  res.json({ roles: r.recordsets[0], branches: r.recordsets[1] });
}));

app.use(express.static(path.join(__dirname, 'public'), { maxAge: 0 }));
app.use('/api', (req, res) => res.status(404).json({ error: 'Not found.' }));

const port = parseInt(process.env.PORT || '3000', 10);
app.listen(port, () => {
  console.log(`Showroom app on http://localhost:${port}`);
  getPool().then(() => console.log('Database connection OK')).catch((e) => console.error('Database connection FAILED:', e.message));
});
