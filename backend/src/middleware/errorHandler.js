const { logger } = require('../utils/logger');
const { sendError } = require('../utils/response');

function notFoundHandler(req, res) {
  return sendError(res, {
    statusCode: 404,
    code: 'NOT_FOUND',
    message: `Route not found: ${req.method} ${req.originalUrl}`,
    requestId: req.requestId,
  });
}

function errorHandler(err, req, res, _next) {
  let statusCode = err.statusCode || 500;
  let code = err.code || 'INTERNAL_ERROR';
  let message = err.message || 'Internal server error';

  if (err.code === '23505') {
    statusCode = 409;
    code = 'CONFLICT';
    message = 'A matching record already exists';
  } else if (err.code === '22P02' || err.code === '23503') {
    statusCode = 400;
    code = 'BAD_REQUEST';
    message = 'Invalid reference or identifier format';
  } else if (err.name === 'JsonWebTokenError' || err.name === 'TokenExpiredError') {
    statusCode = 401;
    code = 'UNAUTHORIZED';
    message = 'Invalid or expired authentication token';
  }

  logger.error('request_failed', {
    requestId: req.requestId,
    userId: req.user?.id ?? null,
    statusCode,
    code,
    error: err.message,
    stack: process.env.NODE_ENV === 'production' ? undefined : err.stack,
  });

  return sendError(res, {
    statusCode,
    code,
    message: statusCode >= 500 && process.env.NODE_ENV === 'production'
      ? 'Internal server error'
      : message,
    details: err.details,
    requestId: req.requestId,
  });
}

module.exports = { notFoundHandler, errorHandler };