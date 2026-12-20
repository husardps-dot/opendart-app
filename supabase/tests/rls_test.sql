-- Test zasad dostępu: kilku graczy, każdy z własnym logowaniem. Wszystko w transakcji i cofnięte na końcu.
create temp table r(n serial, who text, test text, result text);
grant all on r to authenticated; grant usage on sequence r_n_seq to authenticated;

create or replace function pg_temp.as_user(pid text) returns void language plpgsql as $$
begin
  perform set_config('role', 'postgres', false);
  perform set_config('request.jwt.claims', json_build_object('sub', (select auth_uid from public.profiles where id = pid), 'role', 'authenticated')::text, false);
  perform set_config('role', 'authenticated', false);
end $$;
grant execute on function pg_temp.as_user(text) to authenticated;
-- t(who, test, sql): wykonuje SQL i zapisuje liczbę wierszy albo błąd
create or replace function pg_temp.t(who text, test text, q text) returns void language plpgsql as $$
declare n int;
begin
  begin
    execute q; get diagnostics n = row_count;
    insert into r(who, test, result) values (who, test, 'OK rows=' || n);
  exception when others then
    insert into r(who, test, result) values (who, test, 'BLOCKED: ' || left(sqlerrm, 70));
  end;
end $$;
create or replace function pg_temp.c(who text, test text, q text) returns void language plpgsql as $$
declare v text;
begin execute q into v; insert into r(who, test, result) values (who, test, 'value=' || v); end $$;
grant execute on function pg_temp.t(text,text,text), pg_temp.c(text,text,text) to authenticated;

-- OBCY: założyciel innego klubu, w Dart Social nie jest
select pg_temp.as_user('P-XYEMCM');
select pg_temp.c('OBCY','widzi legi Dart Social (0)', $q$select count(*) from public.items where club_id='K-FDHBU8'$q$);
select pg_temp.c('OBCY','widzi profile (tylko swój klub = 1)', $q$select count(*) from public.profiles$q$);
select pg_temp.c('OBCY','widzi klub Dart Social (0)', $q$select count(*) from public.clubs where id='K-FDHBU8'$q$);
select pg_temp.t('OBCY','dopisuje leg do Dart Social (blokada)', $q$insert into public.items(club_id,kind,id,data) values ('K-FDHBU8','leg','L-HACK','{}')$q$);
select pg_temp.t('OBCY','nadaje sobie rolę w Dart Social (blokada)', $q$insert into public.club_members(club_id,profile_id,role) values ('K-FDHBU8','P-XYEMCM','owner')$q$);

-- EDEK: zwykły członek (klub ma domyślnie zapis = tak)
select pg_temp.as_user('P-UQNMUB');
select pg_temp.c('EDEK','widzi legi (54)', $q$select count(*) from public.items where kind='leg'$q$);
select pg_temp.t('EDEK','zapisuje nowy leg (OK)', $q$insert into public.items(club_id,kind,id,data) values ('K-FDHBU8','leg','L-TEST1','{"d":"2026-12-20"}')$q$);
select pg_temp.c('EDEK','autor legu ustawiony przez serwer', $q$select by_profile from public.items where id='L-TEST1'$q$);
select pg_temp.t('EDEK','zmienia cudzy stary leg (0 wierszy)', $q$update public.items set data='{}' where id='L-AC8AAC3DA9'$q$);
select pg_temp.t('EDEK','usuwa leg (0 wierszy)', $q$delete from public.items where id='L-AC8AAC3DA9'$q$);
select pg_temp.t('EDEK','daje sobie moderatora (0 wierszy)', $q$update public.club_members set role='mod' where profile_id='P-UQNMUB'$q$);
select pg_temp.t('EDEK','zmienia uprawnienia ADAMA (0 wierszy)', $q$update public.club_members set perms='{"record":"no"}' where profile_id='P-WRD84R'$q$);
select pg_temp.t('EDEK','zmienia nazwę klubu (0 wierszy)', $q$update public.clubs set name='HACK' where id='K-FDHBU8'$q$);
select pg_temp.t('EDEK','zmienia nick cudzego profilu (0 wierszy)', $q$update public.profiles set nick='HACK' where id='P-2EWXPN'$q$);
select pg_temp.t('EDEK','zmienia swój nick (OK)', $q$update public.profiles set nick='EDEK X' where id='P-UQNMUB'$q$);
select pg_temp.t('EDEK','przepina konto na cudzy profil (blokada)', $q$update public.profiles set auth_uid=null where id='P-UQNMUB'$q$);
select pg_temp.t('EDEK','dodaje nowego gracza (OK)', $q$insert into public.profiles(id,nick) values ('P-NEWONE','NOWY')$q$);
select pg_temp.t('EDEK','dodaje go do klubu (OK)', $q$insert into public.club_members(club_id,profile_id) values ('K-FDHBU8','P-NEWONE')$q$);
select pg_temp.t('EDEK','przekazuje sobie klub (blokada)', $q$select public.transfer_owner('K-FDHBU8','P-UQNMUB')$q$);

-- KONRAD: założyciel
select pg_temp.as_user('P-EV9W8N');
select pg_temp.t('KONRAD','ADAM: zapis z akceptacją (OK)', $q$update public.club_members set perms='{"record":"approve","addPlayers":"no","tournaments":"no"}' where club_id='K-FDHBU8' and profile_id='P-WRD84R'$q$);
select pg_temp.t('KONRAD','EDEK zostaje moderatorem (OK)', $q$update public.club_members set role='mod' where club_id='K-FDHBU8' and profile_id='P-UQNMUB'$q$);
select pg_temp.t('KONRAD','usuwa sam siebie (blokada)', $q$update public.club_members set "out"=true where club_id='K-FDHBU8' and profile_id='P-EV9W8N'$q$);
select pg_temp.t('KONRAD','poprawia stary leg (OK)', $q$update public.items set data=data where id='L-AC8AAC3DA9'$q$);

-- ADAM: członek z zapisem do akceptacji
select pg_temp.as_user('P-WRD84R');
select pg_temp.t('ADAM','zapisuje leg prosto do rankingu (blokada)', $q$insert into public.items(club_id,kind,id,data) values ('K-FDHBU8','leg','L-TEST2','{}')$q$);
select pg_temp.t('ADAM','wysyła leg do akceptacji (OK)', $q$insert into public.items(club_id,kind,id,data) values ('K-FDHBU8','pend','L-TEST2','{}')$q$);

-- EDEK jako moderator
select pg_temp.as_user('P-UQNMUB');
select pg_temp.t('EDEK-mod','usuwa ADAMA z klubu (OK)', $q$update public.club_members set "out"=true where club_id='K-FDHBU8' and profile_id='P-WRD84R'$q$);
select pg_temp.t('EDEK-mod','ogranicza założyciela (blokada)', $q$update public.club_members set perms='{"record":"no"}' where club_id='K-FDHBU8' and profile_id='P-EV9W8N'$q$);
select pg_temp.t('EDEK-mod','robi kogoś moderatorem (blokada)', $q$update public.club_members set role='mod' where club_id='K-FDHBU8' and profile_id='P-2EWXPN'$q$);
select pg_temp.t('EDEK-mod','akceptuje leg ADAMA (OK)', $q$delete from public.items where kind='pend' and id='L-TEST2'$q$);
select pg_temp.t('EDEK-mod','zmienia nick gracza bez konta (OK)', $q$update public.profiles set nick='BEATA T' where id='P-2EWXPN'$q$);
select pg_temp.t('EDEK-mod','zmienia nick gracza z kontem (0 wierszy)', $q$update public.profiles set nick='HACK' where id='P-EV9W8N'$q$);

-- ADAM po usunięciu
select pg_temp.as_user('P-WRD84R');
select pg_temp.c('ADAM-usunięty','widzi legi (0)', $q$select count(*) from public.items$q$);
select pg_temp.t('ADAM-usunięty','wraca kodem klubu (blokada)', $q$select public.join_club('46DE-UFBM')$q$);

-- OBCY dołącza kodem
select pg_temp.as_user('P-XYEMCM');
select pg_temp.t('OBCY','dołącza kodem klubu (OK)', $q$select public.join_club('46de ufbm')$q$);
select pg_temp.c('OBCY','po dołączeniu widzi legi (55)', $q$select count(*) from public.items where club_id='K-FDHBU8' and kind='leg'$q$);

select pg_temp.as_user('P-EV9W8N');
select pg_temp.t('KONRAD','przekazuje klub EDKOWI (OK)', $q$select public.transfer_owner('K-FDHBU8','P-UQNMUB')$q$);
select pg_temp.c('KONRAD','role po przekazaniu', $q$select string_agg(profile_id||'='||role, ', ' order by role) from public.club_members where club_id='K-FDHBU8' and role is not null$q$);

select pg_temp.as_user('P-EV9W8N');
select set_config('role','postgres',false);
select n, who, test, result from r order by n;
