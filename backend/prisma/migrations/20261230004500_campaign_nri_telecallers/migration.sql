-- Additive migration: per-campaign NRI telecaller routing list.
ALTER TABLE "crm_campaigns" ADD COLUMN IF NOT EXISTS "nri_telecaller_ids" INTEGER[] NOT NULL DEFAULT ARRAY[]::INTEGER[];
