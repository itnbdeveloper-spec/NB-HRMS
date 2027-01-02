-- Prospect temperature on CRM leads, with history of every Cold/Warm/Hot change.
ALTER TABLE "crm_leads" ADD COLUMN IF NOT EXISTS "prospect" TEXT;

CREATE INDEX IF NOT EXISTS "crm_leads_prospect_idx" ON "crm_leads"("prospect");

CREATE TABLE IF NOT EXISTS "crm_lead_prospect_history" (
  "id" TEXT NOT NULL,
  "lead_id" TEXT NOT NULL,
  "prospect" TEXT NOT NULL,
  "previous_prospect" TEXT,
  "lead_status" TEXT,
  "source" TEXT NOT NULL DEFAULT 'STATUS',
  "changed_by_id" TEXT,
  "changed_by_name" TEXT,
  "created_at" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
  CONSTRAINT "crm_lead_prospect_history_pkey" PRIMARY KEY ("id")
);

CREATE INDEX IF NOT EXISTS "crm_lead_prospect_history_lead_id_created_at_idx"
  ON "crm_lead_prospect_history"("lead_id", "created_at");

ALTER TABLE "crm_lead_prospect_history"
  DROP CONSTRAINT IF EXISTS "crm_lead_prospect_history_lead_id_fkey";

ALTER TABLE "crm_lead_prospect_history"
  ADD CONSTRAINT "crm_lead_prospect_history_lead_id_fkey"
  FOREIGN KEY ("lead_id") REFERENCES "crm_leads"("id") ON DELETE CASCADE ON UPDATE CASCADE;
