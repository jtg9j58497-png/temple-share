CREATE OR REPLACE FUNCTION temple_private.list_card_partner_labels(p_card_ids uuid[])
RETURNS TABLE(card_id uuid, partner_name text, partner_ward text)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = ''
AS $function$
  WITH assigned AS (
    SELECT o.id, CASE WHEN o.contributor_id = auth.uid() THEN o.volunteer_id ELSE o.contributor_id END AS partner
    FROM public.shared_ordinances o
    WHERE o.id = ANY(p_card_ids)
      AND auth.uid() IS NOT NULL
      AND o.volunteer_id IS NOT NULL
      AND o.contributor_id <> o.volunteer_id
      AND auth.uid() IN (o.contributor_id, o.volunteer_id)
  )
  SELECT a.id, NULLIF(btrim(p.full_name), ''), w.ward_name
  FROM assigned a
  LEFT JOIN public.profiles p ON p.id = a.partner
  LEFT JOIN LATERAL (
    SELECT ward.name AS ward_name
    FROM public.memberships m
    JOIN public.wards ward ON ward.id = m.ward_id
    WHERE m.user_id = a.partner AND m.status = 'verified' AND ward.archived_at IS NULL
    ORDER BY (ward.name = p.ward_name) DESC NULLS LAST, m.verified_at DESC NULLS LAST, ward.id
    LIMIT 1
  ) w ON true
$function$;
REVOKE ALL ON FUNCTION temple_private.list_card_partner_labels(uuid[]) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION temple_private.list_card_partner_labels(uuid[]) TO authenticated;

CREATE OR REPLACE FUNCTION public.list_card_partner_labels(p_card_ids uuid[])
RETURNS TABLE(card_id uuid, partner_name text, partner_ward text)
LANGUAGE sql STABLE SECURITY INVOKER SET search_path = ''
AS $function$
  SELECT labels.* FROM temple_private.list_card_partner_labels(p_card_ids) labels
  JOIN public.shared_ordinances card ON card.id = labels.card_id
$function$;
REVOKE ALL ON FUNCTION public.list_card_partner_labels(uuid[]) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.list_card_partner_labels(uuid[]) TO authenticated;
