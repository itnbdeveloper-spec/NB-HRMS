-- Allow inserts that only set employee_code when legacy employee_id column exists (CI-safe, no DROP COLUMN).
DO $$
BEGIN
  IF EXISTS (
    SELECT 1
    FROM information_schema.columns
    WHERE table_schema = 'public'
      AND table_name = 'app2_hub_admins'
      AND column_name = 'employee_id'
      AND is_nullable = 'NO'
  ) THEN
    ALTER TABLE "app2_hub_admins" ALTER COLUMN "employee_id" DROP NOT NULL;
  END IF;
END $$;
