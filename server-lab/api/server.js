// Server Lab API: Node + Express + PostgreSQL.
// Small on purpose: a health check, a "who am I" endpoint that shows how the
// network sees you, a login, and notes stored in the database.

const express = require('express');
const crypto = require('crypto');
const os = require('os');
const { Pool } = require('pg');

const PORT = 3000;
const SESSION_HOURS = 8;
const { ADMIN_USERNAME, ADMIN_PASSWORD } = process.env;

if (!ADMIN_USERNAME || !ADMIN_PASSWORD || ADMIN_PASSWORD.length < 12) {
  console.error('ADMIN_USERNAME and ADMIN_PASSWORD (12+ characters) must be set in .env');
  process.exit(1);
}

const pool = new Pool({
  host: process.env.DB_HOST || 'db',
  database: process.env.POSTGRES_DB,
  user: process.env.POSTGRES_USER,
  password: process.env.POSTGRES_PASSWORD,
});

// ---------- passwords ----------
function hashPassword(password) {
  const salt = crypto.randomBytes(16);
  const hash = crypto.scryptSync(password, salt, 64);
  return `${salt.toString('hex')}:${hash.toString('hex')}`;
}
function checkPassword(password, stored) {
  const [saltHex, hashHex] = stored.split(':');
  const expected = Buffer.from(hashHex, 'hex');
  const actual = crypto.scryptSync(password, Buffer.from(saltHex, 'hex'), 64);
  return crypto.timingSafeEqual(expected, actual);
}
const sha256 = (s) => crypto.createHash('sha256').update(s).digest('hex');

// ---------- database setup ----------
async function waitForDb() {
  for (let i = 1; i <= 30; i++) {
    try {
      await pool.query('SELECT 1');
      return;
    } catch (err) {
      console.log(`Waiting for database (${i}/30): ${err.message}`);
      await new Promise((r) => setTimeout(r, 2000));
    }
  }
  throw new Error('Database never became reachable');
}

async function migrate() {
  await pool.query(`
    CREATE TABLE IF NOT EXISTS users (
      id            SERIAL PRIMARY KEY,
      username      TEXT UNIQUE NOT NULL,
      password_hash TEXT NOT NULL,
      created_at    TIMESTAMPTZ NOT NULL DEFAULT now()
    );
    CREATE TABLE IF NOT EXISTS sessions (
      token_hash TEXT PRIMARY KEY,
      user_id    INT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
      expires_at TIMESTAMPTZ NOT NULL
    );
    CREATE TABLE IF NOT EXISTS notes (
      id              SERIAL PRIMARY KEY,
      text            TEXT NOT NULL,
      created_by      INT REFERENCES users(id) ON DELETE SET NULL,
      created_from_ip TEXT,
      created_at      TIMESTAMPTZ NOT NULL DEFAULT now()
    );
  `);
  // Create the first admin only if it doesn't exist yet.
  // Changing ADMIN_PASSWORD in .env later does NOT change an existing user.
  const { rowCount } = await pool.query('SELECT 1 FROM users WHERE username = $1', [ADMIN_USERNAME]);
  if (rowCount === 0) {
    await pool.query('INSERT INTO users (username, password_hash) VALUES ($1, $2)', [
      ADMIN_USERNAME,
      hashPassword(ADMIN_PASSWORD),
    ]);
    console.log(`Created admin user "${ADMIN_USERNAME}"`);
  }
}

// ---------- app ----------
const app = express(); // Express 5 passes errors from async handlers to the error handler below
// Nginx sits in front of us (exactly one proxy hop), so trust the IP it reports.
app.set('trust proxy', 1);
app.use(express.json({ limit: '10kb' }));

// Every request is logged with the client IP as the server sees it.
app.use((req, res, next) => {
  res.on('finish', () => console.log(`${req.ip} ${req.method} ${req.originalUrl} -> ${res.statusCode}`));
  next();
});

app.get('/api/health', async (req, res) => {
  try {
    const { rows } = await pool.query('SELECT now() AS time');
    res.json({ status: 'ok', database: 'connected', serverTime: rows[0].time, apiContainer: os.hostname() });
  } catch (err) {
    res.status(503).json({ status: 'error', database: 'unreachable' });
  }
});

// Teaching endpoint: what the network looks like from the server's side.
app.get('/api/whoami', (req, res) => {
  const containerIps = Object.values(os.networkInterfaces())
    .flat()
    .filter((i) => i && i.family === 'IPv4' && !i.internal)
    .map((i) => i.address);
  res.json({
    yourIpAsSeenByServer: req.ip,
    hostYouTyped: req.get('host'),
    protocol: req.get('x-forwarded-proto') || req.protocol,
    nginxContainerIp: (req.socket.remoteAddress || '').replace(/^::ffff:/, ''),
    apiContainer: os.hostname(),
    apiContainerIps: containerIps,
  });
});

// Simple in-memory brute-force guard: 10 login attempts per IP per 15 minutes.
const attempts = new Map();
function tooManyAttempts(ip) {
  const now = Date.now();
  const a = attempts.get(ip);
  if (!a || a.resetAt < now) {
    attempts.set(ip, { count: 1, resetAt: now + 15 * 60 * 1000 });
    return false;
  }
  a.count += 1;
  return a.count > 10;
}

app.post('/api/login', async (req, res) => {
  if (tooManyAttempts(req.ip)) return res.status(429).json({ error: 'Too many attempts. Try again in 15 minutes.' });
  const { username, password } = req.body || {};
  if (typeof username !== 'string' || typeof password !== 'string') {
    return res.status(400).json({ error: 'Enter a username and password.' });
  }
  const { rows } = await pool.query('SELECT id, password_hash FROM users WHERE username = $1', [username]);
  if (rows.length === 0 || !checkPassword(password, rows[0].password_hash)) {
    console.log(`Failed login for "${username}" from ${req.ip}`);
    return res.status(401).json({ error: 'That username and password do not match.' });
  }
  const token = crypto.randomBytes(32).toString('hex');
  await pool.query(
    `INSERT INTO sessions (token_hash, user_id, expires_at) VALUES ($1, $2, now() + interval '${SESSION_HOURS} hours')`,
    [sha256(token), rows[0].id]
  );
  res.json({ token, username });
});

async function requireLogin(req, res, next) {
  const token = (req.get('authorization') || '').replace(/^Bearer /, '');
  if (!token) return res.status(401).json({ error: 'Sign in first.' });
  const { rows } = await pool.query(
    `SELECT u.id, u.username FROM sessions s JOIN users u ON u.id = s.user_id
     WHERE s.token_hash = $1 AND s.expires_at > now()`,
    [sha256(token)]
  );
  if (rows.length === 0) return res.status(401).json({ error: 'Your session ended. Sign in again.' });
  req.user = rows[0];
  req.tokenHash = sha256(token);
  next();
}

app.post('/api/logout', requireLogin, async (req, res) => {
  await pool.query('DELETE FROM sessions WHERE token_hash = $1', [req.tokenHash]);
  res.json({ ok: true });
});

app.get('/api/notes', requireLogin, async (req, res) => {
  const { rows } = await pool.query(
    `SELECT n.id, n.text, n.created_from_ip, n.created_at, u.username AS created_by
     FROM notes n LEFT JOIN users u ON u.id = n.created_by
     ORDER BY n.created_at DESC LIMIT 100`
  );
  res.json(rows);
});

app.post('/api/notes', requireLogin, async (req, res) => {
  const text = typeof req.body?.text === 'string' ? req.body.text.trim() : '';
  if (!text || text.length > 500) return res.status(400).json({ error: 'Write between 1 and 500 characters.' });
  const { rows } = await pool.query(
    'INSERT INTO notes (text, created_by, created_from_ip) VALUES ($1, $2, $3) RETURNING id',
    [text, req.user.id, req.ip]
  );
  res.status(201).json({ id: rows[0].id });
});

app.delete('/api/notes/:id', requireLogin, async (req, res) => {
  await pool.query('DELETE FROM notes WHERE id = $1', [Number(req.params.id) || 0]);
  res.json({ ok: true });
});

app.use((err, req, res, next) => {
  console.error(err);
  res.status(500).json({ error: 'Something went wrong on the server. Check: docker compose logs api' });
});

waitForDb()
  .then(migrate)
  .then(() => app.listen(PORT, () => console.log(`API listening on port ${PORT} (inside the container)`)))
  .catch((err) => {
    console.error(err);
    process.exit(1);
  });
