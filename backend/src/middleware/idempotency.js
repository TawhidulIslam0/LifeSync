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

function hashRequest(req) {
  const fullPath = `${req.baseUrl || ''}${req.path}`;
  const bodyCopy =
    req.body && typeof req.body === 'object' ? { ...req.body } : {};
  delete bodyCopy.client_op_id;

  const raw = JSON.stringify({
    method: req.method,
    path: fullPath,
    body: bodyCopy,
  });
  return crypto.createHash('sha256').update(raw).digest('hex');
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

    // Strip client_op_id so Zod/SQL handlers never see an extra field.
    if (req.body && typeof req.body === 'object' && 'client_op_id' in req.body) {
      delete req.body.client_op_id;
    }

    const userId = String(req.user?.id || req.user?.sub || 'anonymous');
    const pathKey = `${req.method}:${req.baseUrl || ''}${req.path}`;
    const requestHash = hashRequest(req);

    try {
      const existing = await pool.query(
        `SELECT status_code, response_json, request_hash
         FROM sync_operations
         WHERE user_id = $1 AND op_id = $2`,
        [userId, opId]
      );

      if (existing.rows.length > 0) {
        const row = existing.rows[0];
        if (row.request_hash && row.request_hash !== requestHash) {
          return res.status(409).json({
            error: 'Idempotency key reused with a different request payload.',
            client_op_id: opId,
          });
        }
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
        const safePayload = payload === undefined ? null : payload;

        pool
          .query(
            `INSERT INTO sync_operations
               (user_id, op_id, method, path, request_hash, status_code, response_json)
             VALUES ($1, $2, $3, $4, $5, $6, $7::jsonb)
             ON CONFLICT (user_id, op_id) DO NOTHING`,
            [
              userId,
              opId,
              req.method,
              pathKey,
              requestHash,
              res.statusCode,
              JSON.stringify(safePayload),
            ]
          )
          .catch((err) => {
            console.error('[idempotency] persist failed:', err.message);
          });
      }
      return originalJson(payload);
    };

    return next();
  };
}

module.exports = { createIdempotencyGuard, extractOpId };