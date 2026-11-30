CREATE FUNCTION public.count_incoming_family_trades()
RETURNS integer LANGUAGE sql STABLE SECURITY DEFINER SET search_path = '' AS $$
    SELECT count(*)::integer
    FROM temple_private.family_trade_offers recipient
    JOIN temple_private.family_trade_exchanges exchange ON exchange.recipient_card_id = recipient.card_id
    WHERE recipient.contributor_id = auth.uid()
      AND exchange.status = 'pending'
      AND temple_private.family_trade_compatible(exchange.proposer_card_id, exchange.recipient_card_id);
$$;

REVOKE ALL ON FUNCTION public.count_incoming_family_trades() FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.count_incoming_family_trades() TO authenticated;
