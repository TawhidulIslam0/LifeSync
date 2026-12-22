ALTER TABLE tasks
  ADD COLUMN IF NOT EXISTS recurrence_rule JSONB,
  ADD COLUMN IF NOT EXISTS recurrence_active BOOLEAN NOT NULL DEFAULT TRUE,
  ADD COLUMN IF NOT EXISTS parent_task_id UUID REFERENCES tasks(id) ON DELETE SET NULL,
  ADD COLUMN IF NOT EXISTS reminder_at TIMESTAMPTZ,
  ADD COLUMN IF NOT EXISTS reminder_minutes_before INTEGER CHECK (reminder_minutes_before IS NULL OR reminder_minutes_before >= 0),
  ADD COLUMN IF NOT EXISTS updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW();

CREATE INDEX IF NOT EXISTS tasks_user_reminder_idx
  ON tasks (user_id, reminder_at)
  WHERE completed = FALSE AND reminder_at IS NOT NULL;

-- Prevents duplicate next occurrences for the same recurring series & due_date
CREATE UNIQUE INDEX IF NOT EXISTS tasks_parent_due_unique_idx
  ON tasks (parent_task_id, due_date)
  WHERE parent_task_id IS NOT NULL AND due_date IS NOT NULL;