CREATE OR REPLACE FUNCTION public.list_family_name_trades()
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
    SELECT jsonb_build_object(
        'wards', coalesce((
            SELECT jsonb_agg(jsonb_build_object('id', w.id, 'name', w.name || ' — ' || s.name) ORDER BY s.name, w.name)
            FROM public.memberships m
            JOIN public.wards w ON w.id = m.ward_id
            JOIN public.stakes s ON s.id = w.stake_id
            WHERE m.user_id = auth.uid() AND m.status = 'verified'
        ), '[]'::jsonb),
        'my_offers', coalesce((
            SELECT jsonb_agg(jsonb_build_object(
                'id', o.id, 'name', o.deceased_name, 'ordinance', o.ordinance_type, 'gender', f.card_gender,
                'status', CASE WHEN temple_private.family_trade_is_pending(o.id) THEN 'pending'
                    WHEN temple_private.family_trade_is_open(o.id) THEN 'open' ELSE o.status END,
                'has_pdf', temple_private.family_trade_card_has_pdf(o.id), 'offered_at', f.opened_at
            ) ORDER BY o.created_at DESC)
            FROM temple_private.family_trade_offers f
            JOIN public.shared_ordinances o ON o.id = f.card_id
            WHERE f.contributor_id = auth.uid() AND o.status = 'draft'
        ), '[]'::jsonb),
        'available', coalesce((
            SELECT jsonb_agg(jsonb_build_object(
                'id', o.id, 'ordinance', o.ordinance_type, 'gender', f.card_gender, 'scope', o.sharing_scope,
                'offered_at', f.opened_at,
                'compatible', ARRAY(
                    SELECT mine.card_id FROM temple_private.family_trade_offers mine
                    WHERE mine.contributor_id = auth.uid()
                      AND NOT temple_private.family_trade_is_pending(mine.card_id)
                      AND temple_private.family_trade_compatible(mine.card_id, o.id)
                )
            ) ORDER BY f.opened_at, o.id)
            FROM temple_private.family_trade_offers f
            JOIN public.shared_ordinances o ON o.id = f.card_id
            WHERE f.contributor_id <> auth.uid() AND temple_private.family_trade_is_open(o.id)
              AND NOT temple_private.family_trade_is_pending(o.id)
              AND public.can_access_sharing_scope(o.ward_id, o.sharing_scope)
        ), '[]'::jsonb),
        'exchanges', coalesce((
            SELECT jsonb_agg(jsonb_build_object(
                'id', e.id, 'status', e.status, 'sent_by_me', a.contributor_id = auth.uid(),
                'my_name', CASE WHEN a.contributor_id = auth.uid() THEN a.deceased_name ELSE b.deceased_name END,
                'my_ordinance', CASE WHEN a.contributor_id = auth.uid() THEN a.ordinance_type ELSE b.ordinance_type END,
                'other_ordinance', CASE WHEN a.contributor_id = auth.uid() THEN b.ordinance_type ELSE a.ordinance_type END,
                'can_accept', e.status = 'pending' AND b.contributor_id = auth.uid()
                    AND temple_private.family_trade_compatible(a.id, b.id),
                'both_complete', a.status = 'reported_complete' AND b.status = 'reported_complete',
                'assigned_card_id', CASE WHEN e.status = 'accepted' THEN (
                    SELECT assigned.id
                    FROM public.shared_ordinances assigned
                    WHERE assigned.id = CASE WHEN a.contributor_id = auth.uid() THEN b.id ELSE a.id END
                      AND assigned.volunteer_id = auth.uid() AND assigned.status = 'ready_to_perform'
                      AND public.can_download_temple_card(assigned.id)
                ) END
            ) ORDER BY e.created_at DESC)
            FROM temple_private.family_trade_exchanges e
            JOIN public.shared_ordinances a ON a.id = e.proposer_card_id
            JOIN public.shared_ordinances b ON b.id = e.recipient_card_id
            WHERE auth.uid() IN (a.contributor_id, b.contributor_id)
              AND e.status IN ('pending','accepted','closed')
        ), '[]'::jsonb)
    );
$function$;
