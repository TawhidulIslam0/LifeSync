const router = require('express').Router();
const { z } = require('zod');
const db = require('../db');
const { computeNextDueDate, computeNextReminderAt } = require('../services/recurrence');

const recurrenceRuleSchema = z.object({
  enabled: z.boolean().default(true),
  frequency: z.enum([
    'daily',
    'weekdays',
    'weekly',
    'biweekly',
    'monthly',
    'yearly',
    'custom',
  ]),
  interval: z.number().int().min(1).max(365).optional(),
  unit: z.enum(['days', 'weeks', 'months', 'years']).optional(),
  days_of_week: z.array(z.number().int().min(0).max(6)).max(7).optional(),
  start_date: z.string().date().nullable().optional(),
  end_date: z.string().date().nullable().optional(),
});

const createTaskSchema = z.object({
  title: z.string().trim().min(1).max(180),
  notes: z.string().max(2000).nullable().optional(),
  due_date: z.string().date().nullable().optional(),
  priority: z.enum(['low', 'normal', 'high']).default('normal'),
  recurrence_rule: recurrenceRuleSchema.nullable().optional(),
  reminder_at: z.string().datetime().nullable().optional(),
  reminder_minutes_before: z.number().int().min(0).max(43200).nullable().optional(),
});

const patchTaskSchema = createTaskSchema.partial().extend({
  completed: z.boolean().optional(),
  recurrence_active: z.boolean().optional(),
});

router.get('/', async (req, res, next) => {
  try {
    const r = await db.query(
      'SELECT * FROM tasks WHERE user_id = $1 ORDER BY completed ASC, due_date ASC NULLS LAST, created_at DESC',
      [req.user.id]
    );
    res.json(r.rows);
  } catch (e) {
    next(e);
  }
});

router.post('/', async (req, res, next) => {
  try {
    const d = createTaskSchema.parse(req.body);
    const rule = d.recurrence_rule ?? null;
    const effectiveDue = d.due_date ?? rule?.start_date ?? null;
    const reminderAt =
      d.reminder_at ??
      (effectiveDue && d.reminder_minutes_before != null
        ? computeNextReminderAt(effectiveDue, d.reminder_minutes_before, null)
        : null);

    const r = await db.query(
      `INSERT INTO tasks (
         user_id, title, notes, due_date, priority,
         recurrence_rule, recurrence_active, reminder_at, reminder_minutes_before
       )
       VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9)
       RETURNING *`,
      [
        req.user.id,
        d.title,
        d.notes ?? null,
        effectiveDue,
        d.priority,
        rule ? JSON.stringify(rule) : null,
        rule ? rule.enabled !== false : false,
        reminderAt,
        d.reminder_minutes_before ?? null,
      ]
    );
    res.status(201).json(r.rows[0]);
  } catch (e) {
    next(e);
  }
});

router.patch('/:id', async (req, res, next) => {
  let d;
  try {
    d = patchTaskSchema.parse(req.body);
  } catch (e) {
    return next(e);
  }

  const entries = Object.entries(d).filter(([, v]) => v !== undefined);
  if (!entries.length) {
    return res.status(400).json({ error: 'No changes supplied.' });
  }

  const client = await db.pool.connect();
  let inTx = false;
  try {
    await client.query('BEGIN');
    inTx = true;

    const sets = ['updated_at = NOW()'];
    const vals = [req.params.id, req.user.id];

    for (const [key, value] of entries) {
      vals.push(
        key === 'recurrence_rule' && value !== null ? JSON.stringify(value) : value
      );
      sets.push(`${key} = $${vals.length}`);
    }

    const updatedRes = await client.query(
      `UPDATE tasks SET ${sets.join(', ')} WHERE id = $1 AND user_id = $2 RETURNING *`,
      vals
    );

    if (!updatedRes.rowCount) {
      await client.query('ROLLBACK');
      inTx = false;
      return res.status(404).json({ error: 'Task not found.' });
    }

    const task = updatedRes.rows[0];
    let nextOccurrence = null;

    if (d.completed === true && task.recurrence_active && task.recurrence_rule) {
      const seriesRootId = task.parent_task_id || task.id;
      const nextDueDate = computeNextDueDate(task.due_date, task.recurrence_rule);

      if (nextDueDate) {
        const nextReminderAt = computeNextReminderAt(
          nextDueDate,
          task.reminder_minutes_before,
          task.reminder_at
        );
        const inserted = await client.query(
          `INSERT INTO tasks (
             user_id, title, notes, due_date, priority,
             recurrence_rule, recurrence_active, parent_task_id,
             reminder_at, reminder_minutes_before
           )
           VALUES ($1, $2, $3, $4, $5, $6, TRUE, $7, $8, $9)
           ON CONFLICT (parent_task_id, due_date)
             WHERE parent_task_id IS NOT NULL AND due_date IS NOT NULL
           DO NOTHING
           RETURNING *`,
          [
            req.user.id,
            task.title,
            task.notes,
            nextDueDate,
            task.priority,
            JSON.stringify(task.recurrence_rule),
            seriesRootId,
            nextReminderAt,
            task.reminder_minutes_before,
          ]
        );
        nextOccurrence = inserted.rows[0] || null;
      }

      await client.query(
        'UPDATE tasks SET recurrence_active = FALSE WHERE id = $1 AND user_id = $2',
        [task.id, req.user.id]
      );
      task.recurrence_active = false;
    }

    await client.query('COMMIT');
    inTx = false;

    res.json({ task, next_occurrence: nextOccurrence });
  } catch (e) {
    if (inTx) {
      await client.query('ROLLBACK').catch(() => {});
    }
    next(e);
  } finally {
    client.release();
  }
});

router.post('/:id/cancel-recurrence', async (req, res, next) => {
  try {
    const r = await db.query(
      `UPDATE tasks
       SET recurrence_active = FALSE, updated_at = NOW()
       WHERE id = $1 AND user_id = $2
       RETURNING *`,
      [req.params.id, req.user.id]
    );
    if (!r.rowCount) return res.status(404).json({ error: 'Task not found.' });
    res.json(r.rows[0]);
  } catch (e) {
    next(e);
  }
});

router.delete('/:id', async (req, res, next) => {
  try {
    const r = await db.query('DELETE FROM tasks WHERE id = $1 AND user_id = $2', [
      req.params.id,
      req.user.id,
    ]);
    if (!r.rowCount) return res.status(404).json({ error: 'Task not found.' });
    res.status(204).end();
  } catch (e) {
    next(e);
  }
});

module.exports = router;const router = require('express').Router();
const { z } = require('zod');
const db = require('../db');
const { computeNextDueDate, computeNextReminderAt } = require('../services/recurrence');

const recurrenceRuleSchema = z.object({
  enabled: z.boolean().default(true),
  frequency: z.enum([
    'daily',
    'weekdays',
    'weekly',
    'biweekly',
    'monthly',
    'yearly',
    'custom',
  ]),
  interval: z.number().int().min(1).max(365).optional(),
  unit: z.enum(['days', 'weeks', 'months', 'years']).optional(),
  days_of_week: z.array(z.number().int().min(0).max(6)).max(7).optional(),
  start_date: z.string().date().nullable().optional(),
  end_date: z.string().date().nullable().optional(),
});

const createTaskSchema = z.object({
  title: z.string().trim().min(1).max(180),
  notes: z.string().max(2000).nullable().optional(),
  due_date: z.string().date().nullable().optional(),
  priority: z.enum(['low', 'normal', 'high']).default('normal'),
  recurrence_rule: recurrenceRuleSchema.nullable().optional(),
  reminder_at: z.string().datetime().nullable().optional(),
  reminder_minutes_before: z.number().int().min(0).max(43200).nullable().optional(),
});

const patchTaskSchema = createTaskSchema.partial().extend({
  completed: z.boolean().optional(),
  recurrence_active: z.boolean().optional(),
});

router.get('/', async (req, res, next) => {
  try {
    const r = await db.query(
      'SELECT * FROM tasks WHERE user_id = $1 ORDER BY completed ASC, due_date ASC NULLS LAST, created_at DESC',
      [req.user.id]
    );
    res.json(r.rows);
  } catch (e) {
    next(e);
  }
});

router.post('/', async (req, res, next) => {
  try {
    const d = createTaskSchema.parse(req.body);
    const rule = d.recurrence_rule ?? null;
    const effectiveDue = d.due_date ?? rule?.start_date ?? null;
    const reminderAt =
      d.reminder_at ??
      (effectiveDue && d.reminder_minutes_before != null
        ? computeNextReminderAt(effectiveDue, d.reminder_minutes_before, null)
        : null);

    const r = await db.query(
      `INSERT INTO tasks (
         user_id, title, notes, due_date, priority,
         recurrence_rule, recurrence_active, reminder_at, reminder_minutes_before
       )
       VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9)
       RETURNING *`,
      [
        req.user.id,
        d.title,
        d.notes ?? null,
        effectiveDue,
        d.priority,
        rule ? JSON.stringify(rule) : null,
        rule ? rule.enabled !== false : false,
        reminderAt,
        d.reminder_minutes_before ?? null,
      ]
    );
    res.status(201).json(r.rows[0]);
  } catch (e) {
    next(e);
  }
});

router.patch('/:id', async (req, res, next) => {
  let d;
  try {
    d = patchTaskSchema.parse(req.body);
  } catch (e) {
    return next(e);
  }

  const entries = Object.entries(d).filter(([, v]) => v !== undefined);
  if (!entries.length) {
    return res.status(400).json({ error: 'No changes supplied.' });
  }

  const client = await db.pool.connect();
  let inTx = false;
  try {
    await client.query('BEGIN');
    inTx = true;

    const sets = ['updated_at = NOW()'];
    const vals = [req.params.id, req.user.id];

    for (const [key, value] of entries) {
      vals.push(
        key === 'recurrence_rule' && value !== null ? JSON.stringify(value) : value
      );
      sets.push(`${key} = $${vals.length}`);
    }

    const updatedRes = await client.query(
      `UPDATE tasks SET ${sets.join(', ')} WHERE id = $1 AND user_id = $2 RETURNING *`,
      vals
    );

    if (!updatedRes.rowCount) {
      await client.query('ROLLBACK');
      inTx = false;
      return res.status(404).json({ error: 'Task not found.' });
    }

    const task = updatedRes.rows[0];
    let nextOccurrence = null;

    if (d.completed === true && task.recurrence_active && task.recurrence_rule) {
      const seriesRootId = task.parent_task_id || task.id;
      const nextDueDate = computeNextDueDate(task.due_date, task.recurrence_rule);

      if (nextDueDate) {
        const nextReminderAt = computeNextReminderAt(
          nextDueDate,
          task.reminder_minutes_before,
          task.reminder_at
        );
        const inserted = await client.query(
          `INSERT INTO tasks (
             user_id, title, notes, due_date, priority,
             recurrence_rule, recurrence_active, parent_task_id,
             reminder_at, reminder_minutes_before
           )
           VALUES ($1, $2, $3, $4, $5, $6, TRUE, $7, $8, $9)
           ON CONFLICT (parent_task_id, due_date)
             WHERE parent_task_id IS NOT NULL AND due_date IS NOT NULL
           DO NOTHING
           RETURNING *`,
          [
            req.user.id,
            task.title,
            task.notes,
            nextDueDate,
            task.priority,
            JSON.stringify(task.recurrence_rule),
            seriesRootId,
            nextReminderAt,
            task.reminder_minutes_before,
          ]
        );
        nextOccurrence = inserted.rows[0] || null;
      }

      await client.query(
        'UPDATE tasks SET recurrence_active = FALSE WHERE id = $1 AND user_id = $2',
        [task.id, req.user.id]
      );
      task.recurrence_active = false;
    }

    await client.query('COMMIT');
    inTx = false;

    res.json({ task, next_occurrence: nextOccurrence });
  } catch (e) {
    if (inTx) {
      await client.query('ROLLBACK').catch(() => {});
    }
    next(e);
  } finally {
    client.release();
  }
});

router.post('/:id/cancel-recurrence', async (req, res, next) => {
  try {
    const r = await db.query(
      `UPDATE tasks
       SET recurrence_active = FALSE, updated_at = NOW()
       WHERE id = $1 AND user_id = $2
       RETURNING *`,
      [req.params.id, req.user.id]
    );
    if (!r.rowCount) return res.status(404).json({ error: 'Task not found.' });
    res.json(r.rows[0]);
  } catch (e) {
    next(e);
  }
});

router.delete('/:id', async (req, res, next) => {
  try {
    const r = await db.query('DELETE FROM tasks WHERE id = $1 AND user_id = $2', [
      req.params.id,
      req.user.id,
    ]);
    if (!r.rowCount) return res.status(404).json({ error: 'Task not found.' });
    res.status(204).end();
  } catch (e) {
    next(e);
  }
});

module.exports = router;