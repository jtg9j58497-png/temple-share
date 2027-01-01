-- Candidate only. Apply in isolated rehearsal first; never apply to the live project as a test.
-- Summary returns counts and own opaque exchange IDs only, not names, emails, cards, or memberships.
CREATE FUNCTION public.get_temple_trade_alerts()
RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path = '' AS $function$
 SELECT jsonb_build_object(
   'incoming', public.count_incoming_family_trades(),
   'accepted_ids', coalesce((
     SELECT jsonb_agg(e.id ORDER BY e.id)
     FROM temple_private.family_trade_exchanges e
     JOIN public.shared_ordinances a ON a.id=e.proposer_card_id
     JOIN public.shared_ordinances b ON b.id=e.recipient_card_id
     WHERE a.contributor_id=auth.uid()
       AND e.status='accepted'
       AND NOT (a.status='reported_complete' AND b.status='reported_complete')
   ), '[]'::jsonb)
 );
$function$;
REVOKE ALL ON FUNCTION public.get_temple_trade_alerts() FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.get_temple_trade_alerts() TO authenticated;
