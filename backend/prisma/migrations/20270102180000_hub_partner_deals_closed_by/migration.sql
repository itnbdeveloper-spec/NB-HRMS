-- Additive columns for CP Deals Closed By on hub_partner_assignments
ALTER TABLE "hub_partner_assignments"
  ADD COLUMN IF NOT EXISTS "deals_closed_by_employee_id" INTEGER,
  ADD COLUMN IF NOT EXISTS "deals_closed_by_name" TEXT;
