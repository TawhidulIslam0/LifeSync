const router = require('express').Router();
const { z } = require('zod');
const db = require('../db');

const noteSchema = z.object({
  title: z.string().trim().min(1).max(120),
  body: z.string().max(8000).default(''),
});

router.get('/', async (req, res, next) => {
  try {
    const result = await db.query(
      'SELECT * FROM notes WHERE user_id = $1 ORDER BY updated_at DESC',
      [req.user.id]
    );
    res.json(result.rows);
  } catch (error) {
    next(error);
  }
});

router.post('/', async (req, res, next) => {
  try {
    const note = noteSchema.parse(req.body);
    const result = await db.query(
      `INSERT INTO notes (user_id, title, body)
       VALUES ($1, $2, $3)
       RETURNING *`,
      [req.user.id, note.title, note.body]
    );
    res.status(201).json(result.rows[0]);
  } catch (error) {
    next(error);
  }
});

router.patch('/:id', async (req, res, next) => {
  try {
    const changes = noteSchema.partial().parse(req.body);
    const entries = Object.entries(changes);
    if (!entries.length) {
      return res.status(400).json({ error: 'No changes supplied.' });
    }

    const values = [req.params.id, req.user.id];
    const assignments = entries.map(([key, value]) => {
      values.push(value);
      return `${key} = $${values.length}`;
    });
    const result = await db.query(
      `UPDATE notes SET ${assignments.join(', ')}, updated_at = NOW()
       WHERE id = $1 AND user_id = $2
       RETURNING *`,
      values
    );
    if (!result.rowCount) {
      return res.status(404).json({ error: 'Note not found.' });
    }
    res.json(result.rows[0]);
  } catch (error) {
    next(error);
  }
});

router.delete('/:id', async (req, res, next) => {
  try {
    const result = await db.query(
      'DELETE FROM notes WHERE id = $1 AND user_id = $2',
      [req.params.id, req.user.id]
    );
    if (!result.rowCount) {
      return res.status(404).json({ error: 'Note not found.' });
    }
    res.status(204).end();
  } catch (error) {
    next(error);
  }
});

module.exports = router;
