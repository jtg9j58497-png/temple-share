-- Read-only preflight for a pilot project before accounts or cards are added.
-- Counts and configuration only. Review Auth and hosted functions separately.
BEGIN READ ONLY;

WITH inventory AS (
    SELECT
        (SELECT count(*) FROM auth.users) AS auth_accounts,
        (SELECT count(*) FROM public.stakes) AS stakes,
        (SELECT count(*) FROM public.wards) AS wards,
        (SELECT count(*) FROM public.memberships) AS memberships,
        (SELECT count(*) FROM public.membership_administrators) AS ward_admin_assignments,
        (SELECT count(*) FROM public.shared_ordinances) AS ordinance_records,
        (SELECT count(*) FROM storage.objects WHERE bucket_id = 'temple-cards') AS stored_pdfs,
        (SELECT count(*) FROM temple_private.family_trade_offers) AS trade_offers
)
SELECT
    inventory.*,
    auth_accounts = 0 AND stakes = 0 AND wards = 0 AND memberships = 0
        AND ward_admin_assignments = 0 AND ordinance_records = 0 AND stored_pdfs = 0
        AND trade_offers = 0 AS empty_pilot_inventory,
    EXISTS (
        SELECT 1 FROM storage.buckets
        WHERE id = 'temple-cards' AND NOT public AND file_size_limit = 5242880
            AND allowed_mime_types = ARRAY['application/pdf']::text[]
    ) AS private_pdf_bucket_configured,
    EXISTS (
        SELECT 1 FROM cron.job
        WHERE jobname = 'temple-pdf-retention' AND active AND schedule = '*/15 * * * *'
    ) AS retention_check_scheduled
FROM inventory;

COMMIT;
