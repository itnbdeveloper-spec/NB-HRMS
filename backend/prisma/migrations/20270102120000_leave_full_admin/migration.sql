INSERT INTO "system_modules" ("id", "key", "name", "description", "category", "parent_key", "is_feature", "sort_order", "is_active", "created_at")
VALUES (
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
)
ON CONFLICT ("key") DO UPDATE SET
  "name" = EXCLUDED."name",
  "description" = EXCLUDED."description",
  "parent_key" = EXCLUDED."parent_key",
  "is_feature" = true,
  "sort_order" = EXCLUDED."sort_order",
  "is_active" = true;

INSERT INTO "role_permissions" (
  "id", "role_id", "module_key",
  "can_read", "can_write", "can_approve", "can_delete", "can_export", "can_assign", "can_config",
  "created_at", "updated_at"
)
SELECT
  gen_random_uuid()::text,
  r."id",
  'LEAVE_FULL_ADMIN',
  true, true, true, true, true, true, true,
  CURRENT_TIMESTAMP,
  CURRENT_TIMESTAMP
FROM "roles" r
WHERE UPPER(REPLACE(REPLACE(REPLACE(r."name", ' ', ''), '_', ''), '-', '')) = 'SUPERADMIN'
ON CONFLICT ("role_id", "module_key") DO UPDATE SET
  "can_read" = true,
  "can_write" = true,
  "can_approve" = true,
  "can_delete" = true,
  "can_export" = true,
  "can_assign" = true,
  "can_config" = true,
  "updated_at" = CURRENT_TIMESTAMP;
