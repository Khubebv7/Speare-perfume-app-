-- Stage 2: reviews, public "next buys" (wishlist), anti-spam rate limits.

-- A review is a post with a 1-5 rating about one fragrance.
alter table social_posts add column rating smallint check (rating between 1 and 5);
alter table social_posts add constraint review_needs_fragrance check (rating is null or fragrance_id is not null);
grant update (rating) on social_posts to authenticated;

-- Wishlist items the owner chooses to show are visible like showcased bottles ("next buys").
-- Sampled / previously owned stay private. Private bottle details stay in their owner-only table.
drop policy collections_select on user_collections;
create policy collections_select on user_collections for select to authenticated
  using (user_id = auth.uid()
         or (is_showcase and status in ('owned', 'wishlist') and can_view_user(user_id)));

-- Per-user hourly limits on writes that other people see. Table and column come from the
-- trigger definition, never from the client.
create function enforce_rate_limit() returns trigger
language plpgsql security definer set search_path = public as $$
declare
  recent int;
begin
  execute format('select count(*) from %I where %I = $1 and created_at > now() - interval ''1 hour''',
                 tg_table_name, tg_argv[0])
    into recent using auth.uid();
  if recent >= tg_argv[1]::int then
    raise exception 'Slow down: too many % in the last hour', tg_table_name using errcode = 'P0001';
  end if;
  return new;
end $$;
revoke all on function enforce_rate_limit() from public, anon, authenticated;

create trigger social_posts_rate before insert on social_posts
  for each row execute function enforce_rate_limit('author_id', '30');
create trigger post_comments_rate before insert on post_comments
  for each row execute function enforce_rate_limit('author_id', '120');
create trigger post_likes_rate before insert on post_likes
  for each row execute function enforce_rate_limit('user_id', '600');
create trigger user_follows_rate before insert on user_follows
  for each row execute function enforce_rate_limit('follower_id', '200');
create trigger content_reports_rate before insert on content_reports
  for each row execute function enforce_rate_limit('reporter_id', '30');
