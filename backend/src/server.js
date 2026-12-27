require('dotenv').config();
const express = require('express');
const cors = require('cors');
const helmet = require('helmet');
const rateLimit = require('express-rate-limit');
const { z } = require('zod');
const db = require('./db');
const auth = require('./middleware/auth');
const { createIdempotencyGuard } = require('./middleware/idempotency');

const app = express();
const idempotency = createIdempotencyGuard(db);

app.use(helmet());
app.use(cors({
  origin: !process.env.CORS_ORIGIN || process.env.CORS_ORIGIN === '*' ? true : process.env.CORS_ORIGIN,
  credentials: false,
}));
app.use(express.json({ limit: '32kb' }));
app.use('/api', rateLimit({
  windowMs: 15 * 60 * 1000,
  limit: 300,
  standardHeaders: true,
  legacyHeaders: false,
}));

app.get('/health', async (_req, res) => {
  try {
    await db.query('SELECT 1');
    res.json({ status: 'ok', database: 'connected' });
  } catch {
    res.status(503).json({ status: 'degraded', database: 'unavailable' });
  }
});

app.use('/api/auth', require('./routes/auth'));
app.use('/api/tasks', auth, idempotency, require('./routes/tasks'));
app.use('/api/habits', auth, idempotency, require('./routes/habits'));
app.use('/api/expenses', auth, idempotency, require('./routes/expenses'));
app.use('/api/shopping', auth, idempotency, require('./routes/shopping'));
app.use('/api/notes', auth, idempotency, require('./routes/notes'));

app.get('/api/me', auth, async (req, res, next) => {
  try {
    const r = await db.query(
      'SELECT id,name,email,currency,created_at FROM users WHERE id=$1',
      [req.user.id]
    );
    if (!r.rowCount) return res.status(404).json({ error: 'User not found.' });
    res.json(r.rows[0]);
  } catch (e) {
    next(e);
  }
});

app.use((err, _req, res, _next) => {
  if (err instanceof z.ZodError) {
    return res.status(400).json({
      error: 'Please check the submitted information.',
      details: err.issues.map(x => ({ field: x.path.join('.'), message: x.message })),
    });
  }
  if (err.code === '23505') return res.status(409).json({ error: 'That item already exists.' });
  console.error(err);
  res.status(500).json({
    error: process.env.NODE_ENV === 'production' ? 'Something went wrong.' : 'Internal server error.',
  });
});

const port = Number(process.env.PORT || 4000);
app.listen(port, '0.0.0.0', () => console.log(`LifeSync API listening on ${port}`));