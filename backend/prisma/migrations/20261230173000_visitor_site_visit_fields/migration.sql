-- Additive migration: site visit checkbox and editable visit number on visitor_logs.
ALTER TABLE "visitor_logs" ADD COLUMN IF NOT EXISTS "is_site_visit" BOOLEAN NOT NULL DEFAULT false;
ALTER TABLE "visitor_logs" ADD COLUMN IF NOT EXISTS "site_visit_number" INTEGER;
