const crypto = require('crypto');

const LEVELS = { error: 0, warn: 1, info: 2, debug: 3 };
const activeLevel = LEVELS[process.env.LOG_LEVEL] ?? LEVELS.info;

function write(level, payload) {
  if ((LEVELS[level] ?? 2) > activeLevel) return;
  const line = JSON.stringify({
    ts: new Date().toISOString(),
    level,
    ...payload,
  });
  if (level === 'error') {
    console.error(line);
  } else if (level === 'warn') {
    console.warn(line);
  } else {
    console.log(line);
  }
}

const logger = {
  info: (msg, meta = {}) => write('info', { msg, ...meta }),
  warn: (msg, meta = {}) => write('warn', { msg, ...meta }),
  debug: (msg, meta = {}) => write('debug', { msg, ...meta }),
  error: (msg, meta = {}) => write('error', { msg, ...meta }),
};

function requestLogger(req, res, next) {
  const incomingId = req.header('x-request-id');
  const requestId =
    incomingId && incomingId.length <= 128 ? incomingId : crypto.randomUUID();

  req.requestId = requestId;
  res.setHeader('x-request-id', requestId);

  const start = process.hrtime.bigint();
  res.on('finish', () => {
    const durationMs = Number(process.hrtime.bigint() - start) / 1e6;
    logger.info('http_request', {
      requestId,
      method: req.method,
      path: req.originalUrl,
      status: res.statusCode,
      durationMs: Number(durationMs.toFixed(1)),
      userId: req.user?.id ?? null,
    });
  });

  next();
}

module.exports = { logger, requestLogger };