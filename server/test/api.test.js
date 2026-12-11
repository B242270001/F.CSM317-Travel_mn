// API-ийн тест: санах ойн MongoDB дээр серверийг асааж HTTP хүсэлт илгээнэ.
const { test, before, after } = require('node:test');
const assert = require('node:assert/strict');
const { MongoMemoryServer } = require('mongodb-memory-server');
const { MongoClient } = require('mongodb');
const { createApp, ensureIndexes } = require('../src/app');

let mongo; let client; let server; let base;

before(async () => {
  mongo = await MongoMemoryServer.create();
  client = new MongoClient(mongo.getUri());
  await client.connect();
  const db = client.db('travel_mn_test');
  await ensureIndexes(db);
  const app = createApp(db, {
    jwtSecret: 'test-secret', adminEmails: ['admin@travelmn.app'], paymentMode: 'test',
  });
  server = app.listen(0);
  base = `http://127.0.0.1:${server.address().port}`;
});

after(async () => {
  server.close();
  await client.close();
  await mongo.stop();
});

async function call(method, path, body, token) {
  const res = await fetch(base + path, {
    method,
    headers: {
      'content-type': 'application/json',
      ...(token ? { authorization: `Bearer ${token}` } : {}),
    },
    body: body === undefined ? undefined : JSON.stringify(body),
  });
  return { status: res.status, body: await res.json() };
}

test('бүртгүүлэх, давхар бүртгэл, нэвтрэх', async () => {
  const r = await call('POST', '/api/auth/register', { name: 'Бат', email: 'Bat@must.mn', password: 'Nuuts123' });
  assert.equal(r.status, 201);
  assert.equal(r.body.user.email, 'bat@must.mn');
  assert.equal((await call('POST', '/api/auth/register', { name: 'Б', email: 'bat@must.mn', password: 'Nuuts123' })).status, 409);
  assert.equal((await call('POST', '/api/auth/login', { email: 'bat@must.mn', password: 'Mobile317' })).status, 401);
  const ok = await call('POST', '/api/auth/login', { email: 'BAT@must.mn', password: 'Nuuts123' });
  assert.equal(ok.status, 200);
  assert.ok(ok.body.token);
});

test('бүртгэлгүй и-мэйл анхны нууц үгээр зочноор нэвтэрнэ', async () => {
  const r = await call('POST', '/api/auth/login', { email: 'zochin@must.mn', password: 'Mobile317' });
  assert.equal(r.status, 200);
  assert.equal(r.body.user.role, 'guest');
});

test('өгөгдөл хадгалж, буцааж уншина; токенгүй бол 401', async () => {
  const { body } = await call('POST', '/api/auth/login', { email: 'bat@must.mn', password: 'Nuuts123' });
  assert.equal((await call('PUT', '/api/data/favorites', { value: ['terelj'] })).status, 401);
  assert.equal((await call('PUT', '/api/data/favorites', { value: ['terelj', 'gobi'] }, body.token)).status, 200);
  assert.equal((await call('PUT', '/api/data/hack', { value: 1 }, body.token)).status, 400);
  const data = await call('GET', '/api/data', undefined, body.token);
  assert.deepEqual(data.body.favorites, ['terelj', 'gobi']);
});

test('нууц үг солих', async () => {
  const { body } = await call('POST', '/api/auth/login', { email: 'bat@must.mn', password: 'Nuuts123' });
  assert.equal((await call('POST', '/api/auth/password', { current: 'buruu', next: 'Shine2026' }, body.token)).status, 400);
  assert.equal((await call('POST', '/api/auth/password', { current: 'Nuuts123', next: 'Shine2026' }, body.token)).status, 200);
  assert.equal((await call('POST', '/api/auth/login', { email: 'bat@must.mn', password: 'Shine2026' })).status, 200);
});

test('төлбөр: нэхэмжлэх → төлөх → Premium идэвхжинэ, сунгана, цуцална', async () => {
  const { body } = await call('POST', '/api/auth/login', { email: 'bat@must.mn', password: 'Shine2026' });
  const t = body.token;
  assert.equal((await call('POST', '/api/payments/invoices', { plan: 'free', method: 'qpay' }, t)).status, 400);
  const inv = await call('POST', '/api/payments/invoices', { plan: 'monthly', method: 'qpay', amount: 1 }, t);
  assert.equal(inv.status, 201);
  assert.equal(inv.body.amount, 9900); // үнийг сервер тогтооно
  assert.equal(inv.body.status, 'pending');

  const paid = await call('POST', `/api/payments/invoices/${inv.body.id}/pay`, {}, t);
  assert.equal(paid.status, 200);
  assert.equal(paid.body.user.subscription.plan, 'monthly');
  const first = paid.body.user.subscription.expires;
  assert.equal((await call('POST', `/api/payments/invoices/${inv.body.id}/pay`, {}, t)).status, 409);

  const inv2 = await call('POST', '/api/payments/invoices', { plan: 'monthly', method: 'card' }, t);
  const paid2 = await call('POST', `/api/payments/invoices/${inv2.body.id}/pay`, {}, t);
  assert.equal(paid2.body.user.subscription.expires - first, 30 * 24 * 3600 * 1000);

  // өөр хэрэглэгч бусдын нэхэмжлэхийг харж/төлж чадахгүй
  const other = await call('POST', '/api/auth/login', { email: 'zochin@must.mn', password: 'Mobile317' });
  assert.equal((await call('GET', `/api/payments/invoices/${inv.body.id}`, undefined, other.body.token)).status, 404);

  const me = await call('GET', '/api/me', undefined, t);
  assert.ok(me.body.user.subscription);
  const cancel = await call('DELETE', '/api/subscription', undefined, t);
  assert.equal(cancel.body.user.subscription, null);
});

test('админ логийг харна, энгийн хэрэглэгч харж чадахгүй', async () => {
  const user = await call('POST', '/api/auth/login', { email: 'bat@must.mn', password: 'Shine2026' });
  assert.equal((await call('GET', '/api/admin/logs', undefined, user.body.token)).status, 403);

  const admin = await call('POST', '/api/auth/register', { name: 'Багш', email: 'admin@travelmn.app', password: 'Admin123' });
  assert.equal(admin.body.user.role, 'admin');
  const logs = await call('GET', '/api/admin/logs?email=bat@must.mn', undefined, admin.body.token);
  assert.equal(logs.status, 200);
  const actions = logs.body.map((l) => l.action);
  for (const a of ['register', 'login', 'login_failed', 'data_save', 'password_change', 'invoice_create', 'payment_paid', 'subscription_cancel']) {
    assert.ok(actions.includes(a), a);
  }
  assert.ok(logs.body[0].at >= logs.body[logs.body.length - 1].at); // шинэ нь эхэндээ
  const save = logs.body.find((l) => l.action === 'data_save');
  assert.deepEqual(save.details, { key: 'favorites', summary: '2 мөр' });

  const stats = await call('GET', '/api/admin/stats', undefined, admin.body.token);
  assert.equal(stats.body.payments, 2);
  assert.equal(stats.body.revenue, 19800);
});
