-- Seed Visit Purpose (VISITOR_PURPOSE). Visitor Desk previously used hardcoded
-- fallbacks while Configurations showed "No options yet."
INSERT INTO "system_lookups" ("id", "category", "code", "label", "is_active", "sort_order", "created_at", "updated_at")
SELECT gen_random_uuid()::text, 'VISITOR_PURPOSE', v.code, v.label, true, v.sort_order, CURRENT_TIMESTAMP, CURRENT_TIMESTAMP
FROM (VALUES
  ('SAMPLE_HOUSE', 'Sample House', 1),
  ('SITE_VISIT', 'Site Visit', 2),
  ('BUSINESS_MEETING', 'Business Meeting', 3),
  ('JOB_INTERVIEW', 'Job Interview', 4),
  ('VENDOR_MEET', 'Vendor Discussion', 5),
  ('MAINTENANCE_SERVICE', 'Maintenance / Service', 6),
  ('SITE_INSPECTION', 'Site Inspection / Audit', 7),
  ('DELIVERY_PICKUP', 'Delivery / Pickup', 8),
  ('OTHER', 'Other', 9)
) AS v(code, label, sort_order)
WHERE NOT EXISTS (
  SELECT 1 FROM "system_lookups" s
  WHERE s."category" = 'VISITOR_PURPOSE' AND s."code" = v.code
);
