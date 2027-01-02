-- Leave › Full Admin RBAC toggle.
-- role_permissions has updated_at only (no created_at) — prod P3018/42703.

INSERT INTO "system_modules" (
  "id", "key", "name", "description", "category", "parent_key", "is_feature", "sort_order", "is_active", "created_at"
)
SELECT
  gen_random_uuid()::text,
  'LEAVE_FULL_ADMIN',
  'Leave › Full Admin',
  'Full leave admin: all applications, settings, holidays, apply on behalf, and WFH configuration. Without this, leave access is limited to the person’s own reportings.',
  'HRMS',
  'LEAVE',
  true,
  35,
  true,
  CURRENT_TIMESTAMP
WHERE NOT EXISTS (SELECT 1 FROM "system_modules" WHERE "key" = 'LEAVE_FULL_ADMIN');

UPDATE "system_modules"
SET
  "name" = 'Leave › Full Admin',
  "description" = 'Full leave admin: all applications, settings, holidays, apply on behalf, and WFH configuration. Without this, leave access is limited to the person’s own reportings.',
  "parent_key" = 'LEAVE',
  "is_feature" = true,
  "sort_order" = 35,
  "is_active" = true
WHERE "key" = 'LEAVE_FULL_ADMIN';

INSERT INTO "role_permissions" (
  "id", "role_id", "module_key",
  "can_read", "can_write", "can_approve", "can_delete", "can_export",
  "can_assign", "can_config", "employee_view_scope", "updated_at"
)
SELECT
  gen_random_uuid()::text,
  r."id",
  'LEAVE_FULL_ADMIN',
  true, true, true, true, true, true, true,
  'NONE'::"EmployeeViewScope",
  CURRENT_TIMESTAMP
FROM "roles" r
WHERE UPPER(REPLACE(REPLACE(REPLACE(r."name", ' ', ''), '_', ''), '-', '')) = 'SUPERADMIN'
  AND NOT EXISTS (
    SELECT 1 FROM "role_permissions" rp
    WHERE rp."role_id" = r."id" AND rp."module_key" = 'LEAVE_FULL_ADMIN'
  );
