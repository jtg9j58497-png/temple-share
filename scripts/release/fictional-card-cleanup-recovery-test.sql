begin;
do $$
declare a uuid; b uuid; wa uuid; wb uuid; x uuid:=gen_random_uuid(); y uuid:=gen_random_uuid(); z uuid:=gen_random_uuid(); t uuid:=gen_random_uuid(); u uuid:=gen_random_uuid(); pdf uuid:=gen_random_uuid(); rejected boolean; n int;
begin
 select m.user_id,m.ward_id into a,wa from public.memberships m where status='verified' order by user_id limit 1;
 select m.user_id,m.ward_id into b,wb from public.memberships m where status='verified' and user_id<>a order by user_id limit 1;
 if a is null or b is null then raise exception 'Need two fictional recovery users'; end if;
 insert into public.membership_administrators(user_id,authority,ward_id) values(a,'global_admin',null);
 insert into public.shared_ordinances(id,contributor_id,ward_id,deceased_name,ordinance_type,sharing_scope,sharing_method,status) values
 (x,a,wa,'Fictional cleanup unused','Initiatory','ward','familysearch','draft'),
 (y,a,wa,'Fictional cleanup test','Initiatory','ward','familysearch','available'),
 (z,b,wb,'Fictional cleanup private','Initiatory','ward','familysearch','draft'),
 (pdf,a,wa,'Fictional cleanup pdf','Initiatory','ward','card','draft'),
 (t,a,wa,'Fictional cleanup trade a','Initiatory','ward','familysearch','draft'),
 (u,b,wb,'Fictional cleanup trade b','Initiatory','ward','familysearch','draft');
 perform set_config('request.jwt.claim.sub',a::text,true);
 perform set_config('request.jwt.claims',json_build_object('sub',a,'role','authenticated')::text,true);
 if exists(select 1 from public.list_card_cleanup() where id=z) then raise exception 'Unmarked other-owner card leaked'; end if;
 rejected:=false; begin perform public.mark_fictional_cards(array[z],true); exception when others then rejected:=true; end;
 if not rejected then raise exception 'Cross-account marking allowed'; end if;
 rejected:=false; begin perform public.delete_card_records(array[y],true); exception when others then rejected:=true; end;
 if not rejected then raise exception 'Unmarked test deletion allowed'; end if;
 rejected:=false; begin perform public.delete_card_records(array[y],false); exception when others then rejected:=true; end;
 if not rejected then raise exception 'Active non-test deletion allowed'; end if;
 rejected:=false; begin perform public.delete_card_records(array[z],false); exception when others then rejected:=true; end;
 if not rejected then raise exception 'Cross-account ordinary deletion allowed'; end if;
 rejected:=false; begin perform public.delete_card_records(array[pdf],false); exception when others then rejected:=true; end;
 if not rejected then raise exception 'Open PDF deletion allowed'; end if;
 n:=public.delete_card_records(array[x],false);
 if n<>1 or exists(select 1 from public.shared_ordinances where id=x) then raise exception 'Unused deletion failed'; end if;
 n:=public.mark_fictional_cards(array[y,t],true);
 if n<>2 then raise exception 'Bulk marking failed'; end if;
 perform set_config('request.jwt.claim.sub',b::text,true);
 perform set_config('request.jwt.claims',json_build_object('sub',b,'role','authenticated')::text,true);
 perform public.mark_fictional_cards(array[u],true);
 rejected:=false; begin perform public.delete_card_records(array[u],true); exception when others then rejected:=true; end;
 if not rejected then raise exception 'Nonadmin test deletion allowed'; end if;
 insert into temple_private.family_trade_offers(card_id,contributor_id,submission_key,card_gender) values(t,a,gen_random_uuid(),'male'),(u,b,gen_random_uuid(),'female');
 insert into temple_private.family_trade_exchanges(proposer_card_id,recipient_card_id,status) values(t,u,'declined');
 perform set_config('request.jwt.claim.sub',a::text,true);
 perform set_config('request.jwt.claims',json_build_object('sub',a,'role','authenticated')::text,true);
 if not exists(select 1 from public.list_card_cleanup() where id=u and fictional and admin_scope) then raise exception 'Admin cannot see marked fictional card'; end if;
 rejected:=false; begin perform public.delete_card_records(array[t],true); exception when others then rejected:=true; end;
 if not rejected then raise exception 'Partial linked trade deletion allowed'; end if;
 n:=public.delete_card_records(array[y,t,u],true);
 if n<>3 or exists(select 1 from public.shared_ordinances where id=any(array[y,t,u])) then raise exception 'Bulk test deletion failed'; end if;
 if not exists(select 1 from public.shared_ordinances where id=z) then raise exception 'Unselected card removed'; end if;
 if has_function_privilege('anon','public.delete_card_records(uuid[],boolean)','execute')
   or has_table_privilege('authenticated','temple_private.fictional_card_markers','insert')
 then raise exception 'Unexpected direct privileges'; end if;
 raise notice 'PASS: 12 cleanup, selection, and security checks';
end $$;
rollback;
