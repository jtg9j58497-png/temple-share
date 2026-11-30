-- Report private PDF inventory by lifecycle state using a privileged connection.
-- The output is aggregate only. It includes no card names or object paths.
BEGIN READ ONLY;

WITH pdf_inventory AS (
    SELECT
        CASE
            WHEN card.id IS NULL THEN 'unlinked'
            WHEN card.status = 'reported_complete' THEN 'completed'
            WHEN card.status = 'withdrawn' THEN 'withdrawn'
            WHEN card.return_held_at IS NOT NULL OR card.status = 'return_pending' THEN 'held_or_return_pending'
            WHEN card.contributor_suspended THEN 'sharing_paused'
            WHEN card.volunteer_id IS NOT NULL THEN 'assigned'
            WHEN card.status = 'draft' AND offer.opened_at IS NOT NULL THEN 'posted_trade_offer'
            WHEN card.status = 'draft' THEN 'draft'
            WHEN card.status = 'available' THEN 'available'
            ELSE 'other'
        END AS lifecycle,
        CASE WHEN object.metadata->>'size' ~ '^[0-9]{1,18}$'
            THEN (object.metadata->>'size')::bigint
        END AS size_bytes,
        object.created_at AS uploaded_at,
        CASE
            WHEN card.status = 'reported_complete' THEN card.completed_at
            WHEN card.status = 'withdrawn' THEN card.withdrawn_at
        END AS closed_at
    FROM storage.objects object
    LEFT JOIN public.shared_ordinances card
        ON object.name = card.id::text || '/card' AND card.sharing_method = 'card'
    LEFT JOIN temple_private.family_trade_offers offer ON offer.card_id = card.id
    WHERE object.bucket_id = 'temple-cards'
)
SELECT
    lifecycle,
    count(*) AS stored_files,
    coalesce(sum(size_bytes), 0) AS known_bytes,
    count(*) FILTER (WHERE size_bytes IS NULL) AS files_without_size,
    min(uploaded_at) AS oldest_upload,
    max(uploaded_at) AS newest_upload,
    min(closed_at) AS oldest_recorded_close,
    max(closed_at) AS newest_recorded_close,
    CASE WHEN lifecycle IN ('completed', 'withdrawn')
        THEN count(*) FILTER (WHERE closed_at IS NULL)
    END AS files_without_close_time,
    CASE WHEN lifecycle IN ('completed', 'withdrawn')
        THEN count(*) FILTER (WHERE closed_at <= now() - interval '72 hours')
    END AS files_closed_at_least_3_days,
    CASE WHEN lifecycle IN ('completed', 'withdrawn')
        THEN count(*) FILTER (WHERE closed_at <= now() - interval '30 days')
    END AS files_closed_at_least_30_days,
    CASE WHEN lifecycle IN ('completed', 'withdrawn')
        THEN count(*) FILTER (WHERE closed_at <= now() - interval '90 days')
    END AS files_closed_at_least_90_days
FROM pdf_inventory
GROUP BY lifecycle
ORDER BY lifecycle;

COMMIT;
