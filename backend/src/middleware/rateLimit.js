const { sendError } = require('../utils/response');

function createRateLimiter({ windowMs = 60_000, max = 120, keyPrefix = 'rl' } = {}) {
  const buckets = new Map();

  return (req, res, next) => {
    const actor = req.user?.id ? `u:${req.user.id}` : `ip:${req.ip || 'unknown'}`;
    const key = `${keyPrefix}:${actor}`;
    const now = Date.now();

    let entry = buckets.get(key);
    if (!entry || now >= entry.resetAt) {
      entry = { count: 0, resetAt: now + windowMs };
      buckets.set(key, entry);
    }

    entry.count += 1;
    const remaining = Math.max(0, max - entry.count);
    res.setHeader('X-RateLimit-Limit', String(max));
    res.setHeader('X-RateLimit-Remaining', String(remaining));

    if (entry.count > max) {
      const retryAfterSec = Math.max(1, Math.ceil((entry.resetAt - now) / 1000));
      res.setHeader('Retry-After', String(retryAfterSec));
      return sendError(res, {
        statusCode: 429,
        code: 'RATE_LIMITED',
        message: 'Too many requests. Please try again shortly.',
        requestId: req.requestId,
      });
    }

    next();
  };
}

const authRateLimiter = createRateLimiter({
  windowMs: 15 * 60_000,
  max: 25,
  keyPrefix: 'auth',
});

const apiRateLimiter = createRateLimiter({
  windowMs: 60_000,
  max: 180,
  keyPrefix: 'api',
});

module.exports = { createRateLimiter, authRateLimiter, apiRateLimiter };