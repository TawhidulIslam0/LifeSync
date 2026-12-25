BEGIN;

CREATE INDEX IF NOT EXISTS idx_tasks_user_updated
  ON tasks (user_id, updated_at DESC);

CREATE INDEX IF NOT EXISTS idx_habits_user_updated
  ON habits (user_id, updated_at DESC);

CREATE INDEX IF NOT EXISTS idx_expenses_user_updated
  ON expenses (user_id, updated_at DESC);

CREATE INDEX IF NOT EXISTS idx_shopping_user_updated
  ON shopping (user_id, updated_at DESC);

CREATE UNIQUE INDEX IF NOT EXISTS uq_tasks_recurring_occurrence
  ON tasks (user_id, parent_task_id, occurrence_date)
  WHERE parent_task_id IS NOT NULL AND occurrence_date IS NOT NULL;

CREATE UNIQUE INDEX IF NOT EXISTS uq_expenses_recurring_occurrence
  ON expenses (user_id, parent_expense_id, occurrence_date)
  WHERE parent_expense_id IS NOT NULL AND occurrence_date IS NOT NULL;

COMMIT;