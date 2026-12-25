class HttpError extends Error {
  constructor(statusCode, code, message, details = undefined) {
    super(message);
    this.statusCode = statusCode;
    this.code = code;
    this.details = details;
  }
}

function validateBody(schema) {
  return (req, _res, next) => {
    const body = req.body && typeof req.body === 'object' ? req.body : {};
    const errors = [];
    const cleaned = {};

    for (const [field, rules] of Object.entries(schema)) {
      const value = body[field];
      const missing = value === undefined || value === null || value === '';

      if (rules.required && missing) {
        errors.push({ field, message: `${field} is required` });
        continue;
      }
      if (value === undefined) {
        if (rules.default !== undefined) cleaned[field] = rules.default;
        continue;
      }

      if (rules.type === 'string') {
        if (typeof value !== 'string') {
          errors.push({ field, message: `${field} must be a string` });
          continue;
        }
        const trimmed = value.trim();
        if (rules.min && trimmed.length < rules.min) {
          errors.push({ field, message: `${field} must be at least ${rules.min} chars` });
          continue;
        }
        if (rules.max && trimmed.length > rules.max) {
          errors.push({ field, message: `${field} must be at most ${rules.max} chars` });
          continue;
        }
        cleaned[field] = trimmed;
      } else if (rules.type === 'int') {
        const n = Number(value);
        if (!Number.isInteger(n)) {
          errors.push({ field, message: `${field} must be an integer` });
          continue;
        }
        if (rules.min !== undefined && n < rules.min) {
          errors.push({ field, message: `${field} must be >= ${rules.min}` });
          continue;
        }
        cleaned[field] = n;
      } else if (rules.type === 'boolean') {
        if (typeof value !== 'boolean') {
          errors.push({ field, message: `${field} must be a boolean` });
          continue;
        }
        cleaned[field] = value;
      } else {
        cleaned[field] = value;
      }
    }

    if (errors.length > 0) {
      return next(new HttpError(400, 'VALIDATION_ERROR', 'Invalid request payload', errors));
    }

    req.validatedBody = cleaned;
    next();
  };
}

module.exports = { HttpError, validateBody };