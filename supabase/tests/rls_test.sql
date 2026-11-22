-- Mandatory negative security tests (blueprint s.14). Run after the migration:
--   psql -v ON_ERROR_STOP=1 -f supabase/tests/rls_test.sql
-- Any failed expectation raises and stops the run. Everything rolls back.
begin;

-- Fixtures (as table owner, bypassing RLS) ---------------------------------
insert into auth.users (id, email) values
  ('00000000-0000-0000-0000-00000000000a', 'a@test.invalid'),
  ('00000000-0000-0000-0000-00000000000b', 'b@test.invalid'),
  ('00000000-0000-0000-0000-00000000000c', 'c@test.invalid');
update profiles set username = 'alice' where id = '00000000-0000-0000-0000-00000000000a';
update profiles set username = 'bob', visibility = 'private' where id = '00000000-0000-0000-0000-00000000000b';
update profiles set username = 'carol' where id = '00000000-0000-0000-0000-00000000000c';

insert into currencies values ('USD', 'US dollar', 2);
insert into countries values ('US', 'United States', false);
insert into brands (id, name, slug, status) values
  ('10000000-0000-0000-0000-000000000001', 'Pub Brand', 'pub-brand', 'published'),
  ('10000000-0000-0000-0000-000000000002', 'Draft Brand', 'draft-brand', 'draft');
insert into fragrances (id, brand_id, name, slug, status) values
  ('20000000-0000-0000-0000-000000000001', '10000000-0000-0000-0000-000000000001', 'Pub', 'pub', 'published'),
  ('20000000-0000-0000-0000-000000000002', '10000000-0000-0000-0000-000000000002', 'Draft', 'draft', 'draft');
insert into retailers (id, name, status) values
  ('30000000-0000-0000-0000-000000000001', 'Verified', 'verified'),
  ('30000000-0000-0000-0000-000000000002', 'Applicant', 'applicant');
insert into retail_products (retailer_id, fragrance_id, title, is_active) values
  ('30000000-0000-0000-0000-000000000001', '20000000-0000-0000-0000-000000000001', 'ok', true),
  ('30000000-0000-0000-0000-000000000002', '20000000-0000-0000-0000-000000000001', 'unapproved', true);

-- helpers -------------------------------------------------------------------
create function pg_temp.as_user(u text) returns void language sql as $$
  select set_config('role', 'authenticated', true),
         set_config('request.jwt.claims', json_build_object('sub', u, 'role', 'authenticated')::text, true);
$$;
create function pg_temp.check(ok boolean, msg text) returns void language plpgsql as $$
begin
  if not coalesce(ok, false) then raise exception 'FAIL: %', msg; end if;
  raise notice 'ok - %', msg;
end $$;
-- true if the statement is rejected (permission or RLS error)
create function pg_temp.denied(stmt text) returns boolean language plpgsql as $$
begin
  execute stmt;
  return false;
exception when insufficient_privilege or check_violation or raise_exception then
  return true;
end $$;
grant execute on all functions in schema pg_temp to authenticated;

-- A: alice, B: bob (private), C: carol
\set A '''00000000-0000-0000-0000-00000000000a'''
\set B '''00000000-0000-0000-0000-00000000000b'''
\set C '''00000000-0000-0000-0000-00000000000c'''

-- 1. Anonymous callers get nothing --------------------------------------------
set local role anon;
select pg_temp.check(pg_temp.denied('select * from profiles'), 'anon cannot read profiles');
select pg_temp.check(pg_temp.denied('select * from fragrances'), 'anon cannot read catalogue');
reset role;

-- 2. Collections: owner CRUD, others cannot touch --------------------------------
select pg_temp.as_user(:A);
insert into user_collections (id, fragrance_id, is_showcase)
  values ('40000000-0000-0000-0000-000000000001', '20000000-0000-0000-0000-000000000001', false);
insert into collection_private_details (collection_id, purchase_price_minor, purchase_currency, private_notes)
  values ('40000000-0000-0000-0000-000000000001', 12000, 'USD', 'secret');
select pg_temp.check(pg_temp.denied($$insert into user_collections (user_id, fragrance_id)
  values ('00000000-0000-0000-0000-00000000000b', '20000000-0000-0000-0000-000000000001')$$),
  'A cannot insert a collection item for B');

select pg_temp.as_user(:B);
select pg_temp.check((select count(*) = 0 from user_collections), 'B cannot see A''s non-showcase collection');
select pg_temp.check((select count(*) = 0 from collection_private_details), 'B cannot see A''s private details');
update user_collections set is_showcase = true where id = '40000000-0000-0000-0000-000000000001';
delete from user_collections where id = '40000000-0000-0000-0000-000000000001';
reset role;
select pg_temp.check((select not is_showcase from user_collections
                      where id = '40000000-0000-0000-0000-000000000001'), 'B cannot update or delete A''s item');

select pg_temp.as_user(:A);
update user_collections set is_showcase = true where id = '40000000-0000-0000-0000-000000000001';
select pg_temp.as_user(:C);
select pg_temp.check((select count(*) = 1 from user_collections), 'C sees A''s showcased item (A is public)');
select pg_temp.check((select count(*) = 0 from collection_private_details), 'showcase never exposes private details');
select pg_temp.check(pg_temp.denied($$update user_collections set user_id = '00000000-0000-0000-0000-00000000000c'$$),
  'user_id column is not client-updatable');

select pg_temp.as_user(:A);
insert into user_collections (id, fragrance_id, status, is_showcase)
  values ('40000000-0000-0000-0000-000000000002', '20000000-0000-0000-0000-000000000001', 'wishlist', false);
insert into user_collections (fragrance_id, status, is_showcase)
  values ('20000000-0000-0000-0000-000000000001', 'sampled', true);
select pg_temp.as_user(:C);
select pg_temp.check((select count(*) = 0 from user_collections where status = 'wishlist'),
  'wishlist is private by default');
select pg_temp.check((select count(*) = 0 from user_collections where status = 'sampled'),
  'sampled stays private even if flagged showcase');
select pg_temp.as_user(:A);
update user_collections set is_showcase = true where id = '40000000-0000-0000-0000-000000000002';
select pg_temp.as_user(:C);
select pg_temp.check((select count(*) = 1 from user_collections where status = 'wishlist'),
  'showcased wishlist item visible as a next buy');

-- 3. Private profile content hidden from non-approved followers ----------------
select pg_temp.as_user(:B);
insert into social_posts (caption) values ('bob private post');
insert into user_collections (fragrance_id, is_showcase) values ('20000000-0000-0000-0000-000000000001', true);

select pg_temp.as_user(:C);
select pg_temp.check((select count(*) = 1 from profiles where username = 'bob'), 'private profile still discoverable');
select pg_temp.check((select count(*) = 0 from social_posts), 'C cannot see B''s posts before approval');
select pg_temp.check((select count(*) = 0 from user_collections where user_id = :B::uuid),
  'C cannot see B''s showcase before approval');
insert into user_follows (followee_id, status) values (:B::uuid, 'approved');  -- tries to self-approve
select pg_temp.check((select status = 'pending' from user_follows where followee_id = :B::uuid),
  'follow request to private account forced to pending');
update user_follows set status = 'approved' where followee_id = :B::uuid;
select pg_temp.check((select status = 'pending' from user_follows where followee_id = :B::uuid),
  'follower cannot approve own request');

select pg_temp.as_user(:B);
update user_follows set status = 'approved' where follower_id = :C::uuid;
select pg_temp.as_user(:C);
select pg_temp.check((select count(*) = 1 from social_posts), 'C sees B''s posts after B approves');

-- 4. Blocking -------------------------------------------------------------------
select pg_temp.as_user(:B);
insert into user_blocks (blocked_id) values (:C::uuid);
select pg_temp.as_user(:C);
select pg_temp.check((select count(*) = 0 from social_posts), 'blocked C cannot see B''s posts');
select pg_temp.check((select count(*) = 0 from profiles where username = 'bob'), 'blocked C cannot see B''s profile');
select pg_temp.check((select count(*) = 0 from user_follows where followee_id = :B::uuid), 'block removed the follow');
select pg_temp.check(pg_temp.denied($$insert into user_follows (followee_id) values ('00000000-0000-0000-0000-00000000000b')$$),
  'blocked C cannot re-follow B');
select pg_temp.check(pg_temp.denied($$insert into post_likes (post_id) select id from social_posts$$)
  or (select count(*) = 0 from post_likes), 'blocked C cannot like B''s posts');

-- 5. Privilege escalation ---------------------------------------------------------
select pg_temp.as_user(:A);
select pg_temp.check(pg_temp.denied($$insert into user_roles (user_id, role) values ('00000000-0000-0000-0000-00000000000a', 'admin')$$),
  'user cannot grant self admin');
select pg_temp.check(pg_temp.denied($$update retailers set status = 'verified'$$), 'user cannot verify a seller');
select pg_temp.check(pg_temp.denied($$insert into fragrances (brand_id, name, slug) values ('10000000-0000-0000-0000-000000000001', 'x', 'x')$$),
  'user cannot write catalogue');

-- 6. Catalogue & retail visibility ------------------------------------------------
select pg_temp.check((select count(*) = 1 from fragrances), 'only published fragrances visible');
select pg_temp.check((select count(*) = 1 from retail_products), 'unapproved seller listings hidden');

-- 7. Orders: client cannot create or mark paid ---------------------------------------
select pg_temp.check(pg_temp.denied($$insert into orders (user_id, total_minor, currency, idempotency_key)
  values ('00000000-0000-0000-0000-00000000000a', 0, 'USD', 'k')$$), 'client cannot create orders directly');
reset role;
insert into orders (id, user_id, total_minor, currency, idempotency_key)
  values ('50000000-0000-0000-0000-000000000001', :B::uuid, 100, 'USD', 'k1');
select pg_temp.as_user(:A);
select pg_temp.check((select count(*) = 0 from orders), 'A cannot see B''s orders');
select pg_temp.as_user(:B);
select pg_temp.check(pg_temp.denied($$update orders set status = 'paid'$$), 'buyer cannot mark own order paid');

-- 8. Profile: cannot edit someone else's -----------------------------------------
select pg_temp.as_user(:A);
update profiles set display_name = 'hacked' where id = :C::uuid;
reset role;
select pg_temp.check((select display_name is null from profiles where id = :C::uuid), 'A cannot edit C''s profile');

-- 9. Avatars and settings (stage 1) ------------------------------------------------
select pg_temp.as_user(:A);
insert into storage.objects (bucket_id, name) values ('avatars', '00000000-0000-0000-0000-00000000000a/avatar.jpg');
select pg_temp.check(pg_temp.denied($$insert into storage.objects (bucket_id, name)
  values ('avatars', '00000000-0000-0000-0000-00000000000b/avatar.jpg')$$), 'A cannot upload into B''s avatar folder');
update profiles set avatar_path = '00000000-0000-0000-0000-00000000000a/avatar.jpg' where id = :A::uuid;
select pg_temp.check(pg_temp.denied($$update profiles set avatar_path = '00000000-0000-0000-0000-00000000000b/avatar.jpg'
  where id = '00000000-0000-0000-0000-00000000000a'$$), 'avatar path must be in own folder');
insert into user_settings (notify_likes) values (false);
select pg_temp.as_user(:C);
select pg_temp.check((select count(*) = 1 from storage.objects where bucket_id = 'avatars'), 'signed-in users can view avatars');
delete from storage.objects where name like '00000000-0000-0000-0000-00000000000a/%';
select pg_temp.check((select count(*) = 1 from storage.objects), 'C cannot delete A''s avatar');
select pg_temp.check((select count(*) = 0 from user_settings), 'C cannot read A''s settings');
select pg_temp.check(pg_temp.denied($$update fragrances set image_url = 'https://x.test/a.jpg'$$), 'users cannot set catalogue images');
set local role anon;
select pg_temp.check(pg_temp.denied('select * from storage.objects'), 'anon cannot read avatars');
reset role;

-- 10. Reviews and rate limits (stage 2) ---------------------------------------------
select pg_temp.as_user(:A);
insert into social_posts (fragrance_id, caption, rating) values ('20000000-0000-0000-0000-000000000001', 'great', 5);
select pg_temp.check(pg_temp.denied($$insert into social_posts (caption, rating) values ('no fragrance', 4)$$),
  'a review must name a fragrance');
select pg_temp.check(pg_temp.denied($$insert into social_posts (fragrance_id, rating)
  values ('20000000-0000-0000-0000-000000000001', 6)$$), 'rating must be 1 to 5');
select pg_temp.check(pg_temp.denied($q$do $d$ begin
  for i in 1..30 loop insert into social_posts (caption) values ('spam'); end loop; end $d$$q$),
  'posting is rate limited');
select pg_temp.check((select count(*) = 1 from social_posts where author_id = auth.uid()), 'rate-limited batch rolled back');
reset role;

rollback;
\echo 'All RLS tests passed.'
