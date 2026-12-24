const crypto = require('crypto');

function extractOpId(req) {
  const headerKey = req.get('X-Idempotency-Key');
  if (headerKey && String(headerKey).trim()) {
    return String(headerKey).trim().slice(0, 128);
  }
  const bodyKey = req.body && req.body.client_op_id;
  if (bodyKey && String(bodyKey).trim()) {
    return String(bodyKey).trim().slice(0, 128);
  }
  return null;
}

function createIdempotencyGuard(pool) {
  return async function idempotencyGuard(req, res, next) {
    if (req.method !== 'POST' && req.method !== 'PATCH') {
      return next();
    }

    const opId = extractOpId(req);
    if (!opId) {
      return next();
    }

    const userId = String(req.user?.id || req.user?.sub || 'anonymous');
    const pathKey = `${req.method}:${req.baseUrl || ''}${req.path}`;

    try {
      const existing = await pool.query(
        `SELECT status_code, response_json
         FROM sync_operations
         WHERE user_id = $1 AND op_id = $2`,
        [userId, opId]
      );

      if (existing.rows.length > 0) {
        const row = existing.rows[0];
        res.set('X-Idempotent-Replay', 'true');
        return res.status(row.status_code || 200).json(row.response_json);
      }
    } catch (err) {
      return next(err);
    }

    const originalJson = res.json.bind(res);
    let captured = false;

    res.json = (payload) => {
      if (!captured && res.statusCode >= 200 && res.statusCode < 300) {
        captured = true;
        const safePayload =
          payload === undefined ? null : payload;
        const payloadHash = crypto
          .createHash('sha256')
          .update(JSON.stringify(safePayload))
          .digest('hex');

        pool
          .query(
            `INSERT INTO sync_operations (user_id, op_id, method, path, status_code, response_json)
             VALUES ($1, $2, $3, $4, $5, $6::jsonb)
             ON CONFLICT (user_id, op_id) DO NOTHING`,
            [
              userId,
              opId,
              req.method,
              pathKey,
              res.statusCode,
              JSON.stringify(safePayload),
            ]
          )
          .catch(() => {
            // Non-blocking fallback; primary write already succeeded.
          });

        res.set('X-Idempotency-Payload-Hash', payloadHash);
      }
      return originalJson(payload);
    };

    return next();
  };
}

module.exports = { createIdempotencyGuard, extractOpId };