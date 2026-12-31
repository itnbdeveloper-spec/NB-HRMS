-- RBAC Yes/No: Allow seeing all leads. Top-level so it does not inherit from CRM.

INSERT INTO "system_modules" (
  "id", "key", "name", "description", "category", "parent_key", "is_feature", "sort_order", "is_active", "created_at"
)
SELECT
  gen_random_uuid()::text,
  'CRM_VIEW_ALL_LEADS',
  'Allow seeing all leads',
  'Yes: see every Pre-Sales lead. No: see only leads allocated to this person, including campaign, Meta, manual, and allocation-engine assignments.',
  'CRM',
  NULL,
  false,
  23,
  true,
  CURRENT_TIMESTAMP
WHERE NOT EXISTS (SELECT 1 FROM "system_modules" WHERE "key" = 'CRM_VIEW_ALL_LEADS');

-- Default Yes for Superadmin, Admin, and IT Admin roles. Everyone else stays No until granted.
INSERT INTO "role_permissions" (
  "id", "role_id", "module_key",
  "can_read", "can_write", "can_approve", "can_delete", "can_export",
  "can_assign", "can_config", "employee_view_scope", "updated_at"
)
SELECT
  gen_random_uuid()::text,
  r."id",
  'CRM_VIEW_ALL_LEADS',
  true, true, false, false, false, false, false,
  'NONE'::"EmployeeViewScope",
  CURRENT_TIMESTAMP
FROM "roles" r
WHERE UPPER(REPLACE(REPLACE(r."name", ' ', ''), '_', '')) IN ('SUPERADMIN', 'ADMIN', 'ITADMIN', 'SYSTEMADMIN', 'SYSTEMADMINISTRATOR')
  AND NOT EXISTS (
    SELECT 1 FROM "role_permissions" rp
    WHERE rp."role_id" = r."id" AND rp."module_key" = 'CRM_VIEW_ALL_LEADS'
  );

INSERT INTO "organization_admin_permissions" (
  "id", "organization_id", "module_key",
  "can_read", "can_write", "can_approve", "can_delete", "can_export",
  "can_assign", "can_config", "updated_at"
)
SELECT
  gen_random_uuid()::text,
  o."id",
  'CRM_VIEW_ALL_LEADS',
  true, true, false, false, false, false, false,
  CURRENT_TIMESTAMP
FROM "organizations" o
WHERE o."deleted_at" IS NULL
  AND NOT EXISTS (
    SELECT 1 FROM "organization_admin_permissions" p
    WHERE p."organization_id" = o."id" AND p."module_key" = 'CRM_VIEW_ALL_LEADS'
  );
