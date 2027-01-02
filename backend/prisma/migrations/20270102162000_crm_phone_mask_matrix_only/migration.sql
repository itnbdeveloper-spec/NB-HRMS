-- Full phone numbers are granted only from the RBAC matrix.
-- Earlier catalog backfill copied parent CRM flags onto CRM_VIEW_PHONE_NUMBERS,
-- so every CRM role could still see numbers while masking was on.
UPDATE "role_permissions"
SET
  "can_read" = false,
  "can_write" = false,
  "can_approve" = false,
  "can_delete" = false,
  "can_export" = false,
  "can_assign" = false,
  "can_config" = false,
  "updated_at" = CURRENT_TIMESTAMP
WHERE "module_key" = 'CRM_VIEW_PHONE_NUMBERS';

UPDATE "organization_admin_permissions"
SET
  "can_read" = false,
  "can_write" = false,
  "can_approve" = false,
  "can_delete" = false,
  "can_export" = false,
  "can_assign" = false,
  "can_config" = false,
  "updated_at" = CURRENT_TIMESTAMP
WHERE "module_key" = 'CRM_VIEW_PHONE_NUMBERS';

UPDATE "user_permissions"
SET
  "read_effect" = 'INHERIT',
  "updated_at" = CURRENT_TIMESTAMP
WHERE "module_key" = 'CRM_VIEW_PHONE_NUMBERS'
  AND "read_effect" = 'ALLOW';

UPDATE "user_permissions"
SET
  "write_effect" = 'INHERIT',
  "updated_at" = CURRENT_TIMESTAMP
WHERE "module_key" = 'CRM_VIEW_PHONE_NUMBERS'
  AND "write_effect" = 'ALLOW';

UPDATE "system_modules"
SET "description" = 'Yes: see full lead phone numbers while CRM number masking is on. Grant this from the RBAC matrix. Admin role does not bypass masking.'
WHERE "key" = 'CRM_VIEW_PHONE_NUMBERS';
