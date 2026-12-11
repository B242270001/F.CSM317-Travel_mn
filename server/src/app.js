// Travel MN REST API. MongoDB-ийн 4 collection ашиглана:
//   users         — хэрэглэгч: и-мэйл, нэр, bcrypt hash, эрх, Premium захиалга
//   user_data     — хэрэглэгчийн өгөгдөл (дуртай газар, аялал, үнэлгээ ...)
//   invoices      — Premium төлбөрийн нэхэмжлэх
//   activity_logs — хэрэглэгчийн үйлдлийн түүх (багш/админ харна)
const express = require('express');
const cors = require('cors');
const bcrypt = require('bcryptjs');
const jwt = require('jsonwebtoken');
const crypto = require('crypto');

// Апп-аас сервер рүү хадгалах зөвшөөрөгдсөн түлхүүрүүд
const DATA_KEYS = [
  'favorites', 'favoriteRoutes', 'ratings', 'userPlaces',
  'trip', 'roadMarks', 'placeOrder', 'wifiOnly',
];

// Үнийг сервер тогтооно — апп-аас ирсэн дүнд итгэхгүй
const PLANS = {
  monthly: { label: 'Сарын', price: 9900, days: 30 },
  yearly: { label: 'Жилийн', price: 79000, days: 365 },
};
const METHODS = ['qpay', 'socialPay', 'card'];
const INVOICE_TTL_MS = 15 * 60 * 1000;
const DAY_MS = 24 * 60 * 60 * 1000;

const emailRe = /^[^\s@]+@[^\s@]+\.[^\s@]+$/;

/** Лог-д харуулах товч тайлбар: жагсаалт бол тоо, бусад бол төрөл. */
function summarize(key, value) {
  if (Array.isArray(value)) return `${value.length} мөр`;
  if (value && typeof value === 'object') {
    if (key === 'trip' && value.routeId) return `маршрут: ${value.routeId}`;
    return `${Object.keys(value).length} утга`;
  }
  return String(value);
}

function createApp(db, options = {}) {
  const jwtSecret = options.jwtSecret;
  if (!jwtSecret) throw new Error('JWT_SECRET тохируулаагүй байна');
  const guestPassword = options.guestPassword ?? 'Mobile317';
  const admins = new Set((options.adminEmails ?? []).map((e) => e.toLowerCase()));
  const now = options.now ?? (() => new Date());

  const users = db.collection('users');
  const userData = db.collection('user_data');
  const invoices = db.collection('invoices');
  const logs = db.collection('activity_logs');

  const app = express();
  app.set('trust proxy', true); // Render-ийн proxy-ын ард жинхэнэ IP-г авна
  app.use(cors({
    origin(origin, cb) {
      const ok = !origin || (options.corsOrigins ?? []).includes(origin)
        || /^http:\/\/(localhost|127\.0\.0\.1)(:\d+)?$/.test(origin);
      cb(null, ok);
    },
  }));
  app.use(express.json({ limit: '6mb' })); // хэрэглэгчийн нэмсэн газрын зураг

  const roleOf = (email, guest) => (admins.has(email) ? 'admin' : guest ? 'guest' : 'user');

  async function log(req, email, action, details = {}) {
    await logs.insertOne({
      at: now(),
      email: email ?? null,
      action,
      details,
      ip: req.ip,
      userAgent: (req.get('user-agent') ?? '').slice(0, 160),
    });
  }

  function publicUser(u) {
    const sub = u.subscription;
    return {
      email: u.email,
      name: u.name,
      role: roleOf(u.email, u.guest),
      subscription: sub && sub.expires > now() ? {
        plan: sub.plan, method: sub.method, expires: sub.expires.getTime(),
      } : null,
    };
  }

  function issue(u) {
    const token = jwt.sign({ sub: u.email }, jwtSecret, { expiresIn: '30d' });
    return { token, user: publicUser(u) };
  }

  // async алдааг express-ийн алдааны middleware руу дамжуулна
  const h = (fn) => (req, res, next) => fn(req, res, next).catch(next);

  const requireAuth = h(async (req, res, next) => {
    const m = /^Bearer (.+)$/.exec(req.get('authorization') ?? '');
    let email;
    try {
      email = m && jwt.verify(m[1], jwtSecret).sub;
    } catch {
      email = null;
    }
    const u = email && await users.findOne({ email });
    if (!u) return res.status(401).json({ error: 'Дахин нэвтэрнэ үү' });
    req.user = u;
    next();
  });

  const requireAdmin = (req, res, next) => (roleOf(req.user.email, req.user.guest) === 'admin'
    ? next() : res.status(403).json({ error: 'Зөвхөн админ харна' }));

  app.get('/', (req, res) => res.json({ name: 'Travel MN API', ok: true }));
  app.get('/api/health', h(async (req, res) => {
    await db.command({ ping: 1 });
    res.json({ ok: true, time: now() });
  }));

  // ---------------- Нэвтрэлт ----------------
  app.post('/api/auth/register', h(async (req, res) => {
    const name = String(req.body.name ?? '').trim();
    const email = String(req.body.email ?? '').trim().toLowerCase();
    const password = String(req.body.password ?? '');
    if (!name || !emailRe.test(email) || password.length < 6) {
      return res.status(400).json({ error: 'Нэр, и-мэйл, 6+ тэмдэгттэй нууц үг оруулна уу' });
    }
    const existing = await users.findOne({ email });
    if (existing && !existing.guest) {
      return res.status(409).json({ error: 'Энэ и-мэйл бүртгэлтэй байна' });
    }
    const doc = {
      email, name, guest: false,
      passwordHash: await bcrypt.hash(password, 10),
      createdAt: existing?.createdAt ?? now(),
      subscription: existing?.subscription ?? null,
    };
    await users.updateOne({ email }, { $set: doc }, { upsert: true });
    await log(req, email, 'register', { name });
    res.status(201).json(issue(doc));
  }));

  app.post('/api/auth/login', h(async (req, res) => {
    const email = String(req.body.email ?? '').trim().toLowerCase();
    const password = String(req.body.password ?? '');
    let u = await users.findOne({ email });
    const ok = u && !u.guest
      ? await bcrypt.compare(password, u.passwordHash)
      : emailRe.test(email) && password === guestPassword; // бүртгэлгүй бол зочин
    if (!ok) {
      await log(req, email || null, 'login_failed');
      return res.status(401).json({ error: 'И-мэйл эсвэл нууц үг буруу' });
    }
    if (!u) {
      u = { email, name: email.split('@')[0], guest: true, createdAt: now(), subscription: null };
      await users.insertOne(u);
    }
    await users.updateOne({ email }, { $set: { lastLoginAt: now() } });
    await log(req, email, u.guest ? 'guest_login' : 'login');
    res.json(issue(u));
  }));

  app.post('/api/auth/password', requireAuth, h(async (req, res) => {
    const u = req.user;
    const current = String(req.body.current ?? '');
    const next = String(req.body.next ?? '');
    const ok = u.guest ? current === guestPassword : await bcrypt.compare(current, u.passwordHash);
    if (!ok || next.length < 6) {
      await log(req, u.email, 'password_change_failed');
      return res.status(400).json({ error: 'Одоогийн нууц үг буруу' });
    }
    await users.updateOne({ email: u.email }, {
      $set: { passwordHash: await bcrypt.hash(next, 10), guest: false },
    });
    await log(req, u.email, 'password_change');
    res.json({ ok: true });
  }));

  app.get('/api/me', requireAuth, (req, res) => res.json({ user: publicUser(req.user) }));

  app.post('/api/logout', requireAuth, h(async (req, res) => {
    await log(req, req.user.email, 'logout');
    res.json({ ok: true });
  }));

  // ---------------- Хэрэглэгчийн өгөгдөл ----------------
  app.get('/api/data', requireAuth, h(async (req, res) => {
    const rows = await userData.find({ email: req.user.email }).toArray();
    res.json(Object.fromEntries(rows.map((r) => [r.key, r.value])));
  }));

  app.put('/api/data/:key', requireAuth, h(async (req, res) => {
    const { key } = req.params;
    if (!DATA_KEYS.includes(key)) return res.status(400).json({ error: 'Үл мэдэгдэх түлхүүр' });
    const { value } = req.body;
    await userData.updateOne(
      { email: req.user.email, key },
      { $set: { value, updatedAt: now() } },
      { upsert: true },
    );
    await log(req, req.user.email, 'data_save', { key, summary: summarize(key, value) });
    res.json({ ok: true });
  }));

  // ---------------- Premium төлбөр ----------------
  // QPay-ийн урсгалтай ижил: нэхэмжлэх → төлөлт (банкны callback) → шалгах.
  // PAYMENT_MODE=test үед төлөлтийг туршилтын банкаар дуурайлгана.
  app.post('/api/payments/invoices', requireAuth, h(async (req, res) => {
    const plan = PLANS[req.body.plan];
    const method = req.body.method;
    if (!plan || !METHODS.includes(method)) {
      return res.status(400).json({ error: 'Багц эсвэл төлбөрийн хэрэгсэл буруу' });
    }
    const invoice = {
      _id: `INV-${crypto.randomBytes(5).toString('hex').toUpperCase()}`,
      email: req.user.email,
      plan: req.body.plan,
      method,
      amount: plan.price,
      status: 'pending',
      createdAt: now(),
      expiresAt: new Date(now().getTime() + INVOICE_TTL_MS),
    };
    await invoices.insertOne(invoice);
    await log(req, req.user.email, 'invoice_create', {
      invoice: invoice._id, plan: invoice.plan, amount: invoice.amount, method,
    });
    res.status(201).json(invoiceJson(invoice));
  }));

  function invoiceJson(i) {
    return {
      id: i._id, plan: i.plan, method: i.method, amount: i.amount, status: i.status,
      expiresAt: i.expiresAt.getTime(),
      // QR кодонд оруулах текст (бодит QPay-д qr_text ирдэг)
      qrText: `travelmn://pay?invoice=${i._id}&amount=${i.amount}`,
    };
  }

  async function findInvoice(req, res) {
    const inv = await invoices.findOne({ _id: req.params.id, email: req.user.email });
    if (!inv) res.status(404).json({ error: 'Нэхэмжлэх олдсонгүй' });
    return inv;
  }

  app.get('/api/payments/invoices/:id', requireAuth, h(async (req, res) => {
    const inv = await findInvoice(req, res);
    if (inv) res.json(invoiceJson(inv));
  }));

  // Туршилтын банкны төлөлт: бодит QPay-д банк callback_url руу мэдэгддэг.
  app.post('/api/payments/invoices/:id/pay', requireAuth, h(async (req, res) => {
    if (options.paymentMode !== 'test') {
      return res.status(403).json({ error: 'Туршилтын төлбөр идэвхгүй' });
    }
    const inv = await findInvoice(req, res);
    if (!inv) return;
    if (inv.status === 'paid') return res.status(409).json({ error: 'Аль хэдийн төлөгдсөн' });
    if (inv.expiresAt < now()) {
      await invoices.updateOne({ _id: inv._id }, { $set: { status: 'expired' } });
      return res.status(410).json({ error: 'Нэхэмжлэхийн хугацаа дууссан' });
    }
    // Premium-ийг сервер идэвхжүүлнэ; идэвхтэй бол хугацааг сунгана
    const u = await users.findOne({ email: inv.email });
    const cur = u.subscription;
    const start = cur && cur.expires > now() ? cur.expires : now();
    const subscription = {
      plan: inv.plan, method: inv.method,
      expires: new Date(start.getTime() + PLANS[inv.plan].days * DAY_MS),
    };
    await invoices.updateOne({ _id: inv._id }, { $set: { status: 'paid', paidAt: now() } });
    await users.updateOne({ email: inv.email }, { $set: { subscription } });
    await log(req, inv.email, 'payment_paid', {
      invoice: inv._id, plan: inv.plan, amount: inv.amount, method: inv.method,
      expires: subscription.expires,
    });
    res.json({ ...invoiceJson({ ...inv, status: 'paid' }), user: publicUser({ ...u, subscription }) });
  }));

  app.delete('/api/subscription', requireAuth, h(async (req, res) => {
    await users.updateOne({ email: req.user.email }, { $set: { subscription: null } });
    await log(req, req.user.email, 'subscription_cancel');
    res.json({ user: publicUser({ ...req.user, subscription: null }) });
  }));

  // ---------------- Админ: үйлдлийн лог ----------------
  app.get('/api/admin/logs', requireAuth, requireAdmin, h(async (req, res) => {
    const q = {};
    if (req.query.email) q.email = String(req.query.email).toLowerCase();
    if (req.query.action) q.action = String(req.query.action);
    const limit = Math.min(Number(req.query.limit) || 100, 500);
    const rows = await logs.find(q).sort({ at: -1 }).limit(limit).toArray();
    res.json(rows.map(({ _id, ...r }) => ({ id: String(_id), ...r, at: r.at.getTime() })));
  }));

  app.get('/api/admin/stats', requireAuth, requireAdmin, h(async (req, res) => {
    const [userCount, premiumCount, logCount, paid] = await Promise.all([
      users.countDocuments({ guest: { $ne: true } }),
      users.countDocuments({ 'subscription.expires': { $gt: now() } }),
      logs.countDocuments(),
      invoices.aggregate([
        { $match: { status: 'paid' } },
        { $group: { _id: null, sum: { $sum: '$amount' }, n: { $sum: 1 } } },
      ]).toArray(),
    ]);
    res.json({
      users: userCount, premium: premiumCount, logs: logCount,
      payments: paid[0]?.n ?? 0, revenue: paid[0]?.sum ?? 0,
    });
  }));

  // eslint-disable-next-line no-unused-vars
  app.use((err, req, res, next) => {
    console.error(err);
    res.status(err.status ?? 500).json({ error: err.expose ? err.message : 'Серверийн алдаа' });
  });

  return app;
}

async function ensureIndexes(db) {
  await db.collection('users').createIndex({ email: 1 }, { unique: true });
  await db.collection('user_data').createIndex({ email: 1, key: 1 }, { unique: true });
  await db.collection('invoices').createIndex({ email: 1, createdAt: -1 });
  await db.collection('activity_logs').createIndex({ at: -1 });
  await db.collection('activity_logs').createIndex({ email: 1, at: -1 });
}

module.exports = { createApp, ensureIndexes, DATA_KEYS, PLANS };
