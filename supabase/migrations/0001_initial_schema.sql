-- SPEARE M01 foundation schema.
-- Rules (blueprint s.13): client is untrusted, RLS on every table, default deny,
-- no client writes to roles, catalogue, retail, orders. Money = integer minor units + ISO currency.

create extension if not exists pgcrypto;
create extension if not exists pg_trgm;

create type profile_visibility as enum ('public', 'private');
create type catalogue_status as enum ('draft', 'published', 'archived');
create type seller_status as enum ('applicant', 'verified', 'suspended', 'rejected');
create type follow_status as enum ('pending', 'approved');
create type note_position as enum ('top', 'heart', 'base');
create type collection_status as enum ('owned', 'wishlist', 'sampled', 'previously_owned');
create type app_role as enum ('moderator', 'admin', 'staff');
create type data_source as enum ('curated', 'seller', 'community', 'external');

-- Nothing is readable without an account (no guest mode).
revoke all on schema public from anon;
alter default privileges in schema public revoke all on tables from anon;
alter default privileges in schema public revoke all on functions from anon;

------------------------------------------------------------------ identity

create table profiles (
  id uuid primary key references auth.users (id) on delete cascade,
  username text unique check (username ~ '^[a-z0-9_]{3,30}$'),
  display_name text check (char_length(display_name) <= 60),
  bio text check (char_length(bio) <= 500),
  visibility profile_visibility not null default 'public',
  country_code char(2),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

-- Privileged roles. Only the service role / trusted functions write here.
create table user_roles (
  user_id uuid not null references auth.users (id) on delete cascade,
  role app_role not null,
  granted_by uuid references auth.users (id),
  granted_at timestamptz not null default now(),
  primary key (user_id, role)
);

create function handle_new_user() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  insert into profiles (id) values (new.id);
  return new;
end $$;

create trigger on_auth_user_created after insert on auth.users
  for each row execute function handle_new_user();

------------------------------------------------------------------ social graph (needed by visibility helpers)

create table user_blocks (
  blocker_id uuid not null default auth.uid() references profiles (id) on delete cascade,
  blocked_id uuid not null references profiles (id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key (blocker_id, blocked_id),
  check (blocker_id <> blocked_id)
);

create table user_follows (
  follower_id uuid not null default auth.uid() references profiles (id) on delete cascade,
  followee_id uuid not null references profiles (id) on delete cascade,
  status follow_status not null default 'pending',
  created_at timestamptz not null default now(),
  primary key (follower_id, followee_id),
  check (follower_id <> followee_id)
);

create function is_blocked_between(a uuid, b uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from user_blocks
                 where (blocker_id = a and blocked_id = b) or (blocker_id = b and blocked_id = a));
$$;

-- Can the current user see restricted content (posts, showcase) owned by target?
create function can_view_user(target uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select auth.uid() is not null and (
    target = auth.uid()
    or (not is_blocked_between(auth.uid(), target) and (
          exists (select 1 from profiles where id = target and visibility = 'public')
          or exists (select 1 from user_follows where follower_id = auth.uid()
                     and followee_id = target and status = 'approved'))));
$$;

-- Follow status is decided server-side: public target = approved, private target = pending.
create function set_follow_status() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if tg_op = 'INSERT' then
    if is_blocked_between(new.follower_id, new.followee_id) then
      raise exception 'cannot follow this user';
    end if;
    new.status := case when (select visibility from profiles where id = new.followee_id) = 'public'
                       then 'approved'::follow_status else 'pending'::follow_status end;
  elsif tg_op = 'UPDATE' then
    if new.follower_id <> old.follower_id or new.followee_id <> old.followee_id then
      raise exception 'follow parties are immutable';
    end if;
    -- only the followee may approve
    if new.status <> old.status and auth.uid() is distinct from old.followee_id then
      raise exception 'only the followed user can change follow status';
    end if;
  end if;
  return new;
end $$;

create trigger user_follows_status before insert or update on user_follows
  for each row execute function set_follow_status();

-- Blocking removes follows both ways.
create function block_removes_follows() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  delete from user_follows
   where (follower_id = new.blocker_id and followee_id = new.blocked_id)
      or (follower_id = new.blocked_id and followee_id = new.blocker_id);
  return new;
end $$;

create trigger user_blocks_cleanup after insert on user_blocks
  for each row execute function block_removes_follows();

------------------------------------------------------------------ reference data

create table countries (
  code char(2) primary key,
  name text not null,
  commerce_enabled boolean not null default false
);

create table currencies (
  code char(3) primary key,
  name text not null,
  minor_units smallint not null default 2 check (minor_units between 0 and 4)
);

------------------------------------------------------------------ catalogue (read-only to clients)

create table brands (
  id uuid primary key default gen_random_uuid(),
  name text not null,
  slug text not null unique,
  aliases text[] not null default '{}',
  country_code char(2) references countries (code),
  status catalogue_status not null default 'draft',
  source data_source not null default 'curated',
  last_reviewed_at timestamptz,
  created_at timestamptz not null default now()
);

create table fragrances (
  id uuid primary key default gen_random_uuid(),
  brand_id uuid not null references brands (id),
  name text not null,
  slug text not null,
  release_year smallint check (release_year between 1700 and 2100),
  family text,
  description text,
  perfumers text[] not null default '{}',
  status catalogue_status not null default 'draft',
  source data_source not null default 'curated',
  confidence smallint check (confidence between 0 and 100),
  last_reviewed_at timestamptz,
  created_at timestamptz not null default now(),
  unique (brand_id, slug)
);
create index fragrances_name_trgm on fragrances using gin (name gin_trgm_ops);

create table fragrance_variants (
  id uuid primary key default gen_random_uuid(),
  fragrance_id uuid not null references fragrances (id) on delete cascade,
  concentration text not null,       -- EDT, EDP, Parfum, Extrait...
  size_ml numeric(7,2) check (size_ml > 0),
  gtin text unique,
  edition text,
  status catalogue_status not null default 'draft'
);

create table fragrance_notes (
  id uuid primary key default gen_random_uuid(),
  name text not null unique,
  aliases text[] not null default '{}'
);

create table fragrance_note_links (
  fragrance_id uuid not null references fragrances (id) on delete cascade,
  note_id uuid not null references fragrance_notes (id),
  position note_position not null,
  source data_source not null default 'curated',
  confidence smallint check (confidence between 0 and 100),
  primary key (fragrance_id, note_id, position)
);

------------------------------------------------------------------ personal data (owner only)

-- Shareable part of a collection item. Visible to others only if is_showcase and can_view_user.
create table user_collections (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null default auth.uid() references profiles (id) on delete cascade,
  fragrance_id uuid not null references fragrances (id),
  variant_id uuid references fragrance_variants (id),
  status collection_status not null default 'owned',
  is_showcase boolean not null default false,
  created_at timestamptz not null default now(),
  unique nulls not distinct (user_id, fragrance_id, variant_id, status)
);

-- Private details live in a separate owner-only table so no API path can leak them.
create table collection_private_details (
  collection_id uuid primary key references user_collections (id) on delete cascade,
  user_id uuid not null default auth.uid() references profiles (id) on delete cascade,
  bottle_size_ml numeric(7,2) check (bottle_size_ml > 0),
  remaining_percent smallint check (remaining_percent between 0 and 100),
  acquired_on date,
  purchase_price_minor bigint check (purchase_price_minor >= 0),
  purchase_currency char(3) references currencies (code),
  private_notes text check (char_length(private_notes) <= 2000)
);

create table collection_wear_logs (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null default auth.uid() references profiles (id) on delete cascade,
  fragrance_id uuid not null references fragrances (id),
  worn_on date not null default current_date,
  note text check (char_length(note) <= 500)
);

create table discovery_preferences (
  user_id uuid primary key default auth.uid() references profiles (id) on delete cascade,
  liked_families text[] not null default '{}',
  liked_note_ids uuid[] not null default '{}',
  disliked_note_ids uuid[] not null default '{}',
  freshness smallint check (freshness between 1 and 5),
  sweetness smallint check (sweetness between 1 and 5),
  intensity smallint check (intensity between 1 and 5),
  budget_minor bigint check (budget_minor >= 0),
  budget_currency char(3) references currencies (code),
  country_code char(2) references countries (code),
  updated_at timestamptz not null default now()
);

------------------------------------------------------------------ retail (read-only to clients in M01)

create table retailers (
  id uuid primary key default gen_random_uuid(),
  name text not null,
  owner_user_id uuid references profiles (id),
  is_speare_owned boolean not null default false,
  country_code char(2) references countries (code),
  status seller_status not null default 'applicant',
  created_at timestamptz not null default now()
);

create table retail_products (
  id uuid primary key default gen_random_uuid(),
  retailer_id uuid not null references retailers (id),
  fragrance_id uuid not null references fragrances (id),
  title text not null,
  is_active boolean not null default false
);

create table retail_variants (
  id uuid primary key default gen_random_uuid(),
  retail_product_id uuid not null references retail_products (id) on delete cascade,
  variant_id uuid references fragrance_variants (id),
  sku text not null,
  price_minor bigint not null check (price_minor >= 0),
  currency char(3) not null references currencies (code),
  stock integer not null default 0 check (stock >= 0),
  unique (retail_product_id, sku)
);

create table price_observations (
  id uuid primary key default gen_random_uuid(),
  variant_id uuid not null references fragrance_variants (id),
  retailer_id uuid references retailers (id),
  amount_minor bigint not null check (amount_minor >= 0),
  currency char(3) not null references currencies (code),
  country_code char(2) not null references countries (code),
  source data_source not null,
  includes_shipping boolean,          -- null = unknown, never assume
  includes_tax boolean,
  observed_at timestamptz not null
);

create table orders (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references profiles (id),
  status text not null default 'pending',
  total_minor bigint not null check (total_minor >= 0),
  currency char(3) not null references currencies (code),
  idempotency_key text not null unique,
  created_at timestamptz not null default now()
);

create table order_items (
  id uuid primary key default gen_random_uuid(),
  order_id uuid not null references orders (id),
  retail_variant_id uuid not null references retail_variants (id),
  quantity integer not null check (quantity > 0),
  unit_price_minor bigint not null check (unit_price_minor >= 0),
  currency char(3) not null references currencies (code)
);

------------------------------------------------------------------ community

create table social_posts (
  id uuid primary key default gen_random_uuid(),
  author_id uuid not null default auth.uid() references profiles (id) on delete cascade,
  fragrance_id uuid references fragrances (id),
  caption text check (char_length(caption) <= 2000),
  is_todays_scent boolean not null default false,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table post_likes (
  post_id uuid not null references social_posts (id) on delete cascade,
  user_id uuid not null default auth.uid() references profiles (id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key (post_id, user_id)
);

create table post_comments (
  id uuid primary key default gen_random_uuid(),
  post_id uuid not null references social_posts (id) on delete cascade,
  author_id uuid not null default auth.uid() references profiles (id) on delete cascade,
  body text not null check (char_length(body) between 1 and 1000),
  created_at timestamptz not null default now()
);

create table content_reports (
  id uuid primary key default gen_random_uuid(),
  reporter_id uuid not null default auth.uid() references profiles (id) on delete cascade,
  target_type text not null check (target_type in ('post', 'comment', 'profile', 'listing')),
  target_id uuid not null,
  reason text not null check (char_length(reason) between 1 and 1000),
  status text not null default 'open',
  created_at timestamptz not null default now()
);

------------------------------------------------------------------ RLS: enable everywhere, then grant narrowly

do $$
declare t text;
begin
  for t in select tablename from pg_tables where schemaname = 'public' loop
    execute format('alter table public.%I enable row level security', t);
    execute format('alter table public.%I force row level security', t);
    execute format('revoke all on public.%I from anon, authenticated', t);
  end loop;
end $$;

-- profiles: any signed-in user sees non-blocked profiles (username, display name).
-- Private accounts hide content, not existence, so people can request to follow.
grant select, update (username, display_name, bio, visibility, country_code) on profiles to authenticated;
create policy profiles_select on profiles for select to authenticated
  using (id = auth.uid() or not is_blocked_between(auth.uid(), id));
create policy profiles_update on profiles for update to authenticated
  using (id = auth.uid()) with check (id = auth.uid());

grant select on user_roles to authenticated;
create policy user_roles_select_own on user_roles for select to authenticated
  using (user_id = auth.uid());

-- reference + catalogue: read published only
grant select on countries, currencies, fragrance_notes to authenticated;
create policy countries_read on countries for select to authenticated using (true);
create policy currencies_read on currencies for select to authenticated using (true);
create policy notes_read on fragrance_notes for select to authenticated using (true);

grant select on brands, fragrances, fragrance_variants, fragrance_note_links to authenticated;
create policy brands_read on brands for select to authenticated using (status = 'published');
create policy fragrances_read on fragrances for select to authenticated using (status = 'published');
create policy variants_read on fragrance_variants for select to authenticated using (status = 'published');
create policy note_links_read on fragrance_note_links for select to authenticated
  using (exists (select 1 from fragrances f where f.id = fragrance_id and f.status = 'published'));

-- collections
grant select, insert, update (variant_id, status, is_showcase), delete on user_collections to authenticated;
create policy collections_select on user_collections for select to authenticated
  using (user_id = auth.uid() or (is_showcase and status = 'owned' and can_view_user(user_id)));
create policy collections_insert on user_collections for insert to authenticated
  with check (user_id = auth.uid());
create policy collections_update on user_collections for update to authenticated
  using (user_id = auth.uid()) with check (user_id = auth.uid());
create policy collections_delete on user_collections for delete to authenticated
  using (user_id = auth.uid());

-- owner-only tables
grant select, insert, update, delete on collection_private_details, collection_wear_logs, discovery_preferences to authenticated;
create policy private_details_owner on collection_private_details for all to authenticated
  using (user_id = auth.uid())
  with check (user_id = auth.uid()
              and exists (select 1 from user_collections c where c.id = collection_id and c.user_id = auth.uid()));
create policy wear_logs_owner on collection_wear_logs for all to authenticated
  using (user_id = auth.uid()) with check (user_id = auth.uid());
create policy preferences_owner on discovery_preferences for all to authenticated
  using (user_id = auth.uid()) with check (user_id = auth.uid());

-- retail: read verified sellers' active listings only. No client writes.
grant select on retailers, retail_products, retail_variants, price_observations to authenticated;
create policy retailers_read on retailers for select to authenticated using (status = 'verified');
create policy retail_products_read on retail_products for select to authenticated
  using (is_active and exists (select 1 from retailers r where r.id = retailer_id and r.status = 'verified'));
create policy retail_variants_read on retail_variants for select to authenticated
  using (exists (select 1 from retail_products p join retailers r on r.id = p.retailer_id
                 where p.id = retail_product_id and p.is_active and r.status = 'verified'));
create policy price_obs_read on price_observations for select to authenticated using (true);

-- orders: buyer reads own; all writes go through trusted backend functions later.
grant select on orders, order_items to authenticated;
create policy orders_read_own on orders for select to authenticated using (user_id = auth.uid());
create policy order_items_read_own on order_items for select to authenticated
  using (exists (select 1 from orders o where o.id = order_id and o.user_id = auth.uid()));

-- social
grant select, insert, delete on user_blocks to authenticated;
create policy blocks_owner on user_blocks for all to authenticated
  using (blocker_id = auth.uid()) with check (blocker_id = auth.uid());

grant select, insert, update (status), delete on user_follows to authenticated;
create policy follows_select on user_follows for select to authenticated
  using (follower_id = auth.uid() or followee_id = auth.uid()
         or (status = 'approved' and can_view_user(followee_id)));
create policy follows_insert on user_follows for insert to authenticated
  with check (follower_id = auth.uid());
create policy follows_update on user_follows for update to authenticated
  using (followee_id = auth.uid()) with check (followee_id = auth.uid());
create policy follows_delete on user_follows for delete to authenticated
  using (follower_id = auth.uid() or followee_id = auth.uid());

grant select, insert, update (fragrance_id, caption, is_todays_scent), delete on social_posts to authenticated;
create policy posts_select on social_posts for select to authenticated using (can_view_user(author_id));
create policy posts_insert on social_posts for insert to authenticated with check (author_id = auth.uid());
create policy posts_update on social_posts for update to authenticated
  using (author_id = auth.uid()) with check (author_id = auth.uid());
create policy posts_delete on social_posts for delete to authenticated using (author_id = auth.uid());

grant select, insert, delete on post_likes to authenticated;
create policy likes_select on post_likes for select to authenticated
  using (exists (select 1 from social_posts p where p.id = post_id));   -- inherits posts_select
create policy likes_insert on post_likes for insert to authenticated
  with check (user_id = auth.uid() and exists (select 1 from social_posts p where p.id = post_id));
create policy likes_delete on post_likes for delete to authenticated using (user_id = auth.uid());

grant select, insert, delete on post_comments to authenticated;
create policy comments_select on post_comments for select to authenticated
  using (exists (select 1 from social_posts p where p.id = post_id)
         and not is_blocked_between(auth.uid(), author_id));
create policy comments_insert on post_comments for insert to authenticated
  with check (author_id = auth.uid() and exists (select 1 from social_posts p where p.id = post_id));
create policy comments_delete on post_comments for delete to authenticated
  using (author_id = auth.uid()
         or exists (select 1 from social_posts p where p.id = post_id and p.author_id = auth.uid()));

grant select, insert on content_reports to authenticated;
create policy reports_insert on content_reports for insert to authenticated with check (reporter_id = auth.uid());
create policy reports_select_own on content_reports for select to authenticated using (reporter_id = auth.uid());

-- helper functions: callable by signed-in users only
revoke all on function is_blocked_between(uuid, uuid), can_view_user(uuid), handle_new_user(),
  set_follow_status(), block_removes_follows() from public, anon;
grant execute on function is_blocked_between(uuid, uuid), can_view_user(uuid) to authenticated;
