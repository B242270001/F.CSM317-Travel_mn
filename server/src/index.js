// Серверийг асаана. Тохиргоог орчны хувьсагчаас (Render → Environment) уншина:
//   MONGODB_URI   — MongoDB Atlas-ын холболтын мөр (нууц)
//   JWT_SECRET    — токен гарын үсгийн түлхүүр (нууц)
//   DB_NAME       — өгөгдлийн сангийн нэр (анхдагч: travel_mn)
//   ADMIN_EMAILS  — лог харах эрхтэй и-мэйлүүд, таслалаар
//   CORS_ORIGINS  — апп ажиллах домэйнууд, таслалаар
//   PAYMENT_MODE  — test бол туршилтын банкаар төлнө
const fs = require('fs');
const path = require('path');
const { MongoClient } = require('mongodb');
const { createApp, ensureIndexes } = require('./app');

// Локалд server/.env файлаас уншина (git-д орохгүй)
const envFile = path.join(__dirname, '..', '.env');
if (fs.existsSync(envFile)) {
  for (const line of fs.readFileSync(envFile, 'utf8').split(/\r?\n/)) {
    const m = /^\s*([A-Z_]+)\s*=\s*(.*)\s*$/.exec(line);
    if (m && process.env[m[1]] === undefined) process.env[m[1]] = m[2];
  }
}

const list = (v) => (v ?? '').split(',').map((s) => s.trim()).filter(Boolean);

async function main() {
  const uri = process.env.MONGODB_URI;
  if (!uri) throw new Error('MONGODB_URI тохируулаагүй байна');
  const client = new MongoClient(uri);
  await client.connect();
  const db = client.db(process.env.DB_NAME || 'travel_mn');
  await ensureIndexes(db);

  const app = createApp(db, {
    jwtSecret: process.env.JWT_SECRET,
    adminEmails: list(process.env.ADMIN_EMAILS),
    corsOrigins: list(process.env.CORS_ORIGINS),
    paymentMode: process.env.PAYMENT_MODE || 'test',
  });
  const port = Number(process.env.PORT) || 3000;
  app.listen(port, () => console.log(`Travel MN API: http://localhost:${port}`));
}

main().catch((err) => {
  console.error(err.message);
  process.exit(1);
});
