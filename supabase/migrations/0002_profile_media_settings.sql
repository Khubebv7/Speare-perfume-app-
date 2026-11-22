-- Stage 1: profile pictures, fragrance images, user settings.

-- Path inside the private "avatars" bucket, always "<user id>/avatar.<ext>".
alter table profiles add column avatar_path text
  check (avatar_path is null or avatar_path ~ ('^' || id::text || '/avatar\.(jpg|png|webp)$'));
grant update (avatar_path) on profiles to authenticated;

-- Curated image for the catalogue. Only https URLs; set by staff, never by clients.
alter table fragrances add column image_url text check (image_url is null or image_url ~ '^https://');

-- Per-user settings (owner only).
create table user_settings (
  user_id uuid primary key default auth.uid() references profiles (id) on delete cascade,
  notify_likes boolean not null default true,
  notify_comments boolean not null default true,
  notify_follows boolean not null default true,
  notify_messages boolean not null default true,
  notify_price_drops boolean not null default true,
  updated_at timestamptz not null default now()
);
alter table user_settings enable row level security;
alter table user_settings force row level security;
revoke all on user_settings from anon, authenticated;
grant select, insert, update on user_settings to authenticated;
create policy settings_owner on user_settings for all to authenticated
  using (user_id = auth.uid()) with check (user_id = auth.uid());

-- Avatars: private bucket, 2 MB, images only. Signed-in users can view; owners write their own folder.
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('avatars', 'avatars', false, 2097152, array['image/jpeg', 'image/png', 'image/webp'])
on conflict (id) do nothing;

create policy avatars_read on storage.objects for select to authenticated
  using (bucket_id = 'avatars');
create policy avatars_insert_own on storage.objects for insert to authenticated
  with check (bucket_id = 'avatars' and (storage.foldername(name))[1] = auth.uid()::text);
create policy avatars_update_own on storage.objects for update to authenticated
  using (bucket_id = 'avatars' and (storage.foldername(name))[1] = auth.uid()::text)
  with check (bucket_id = 'avatars' and (storage.foldername(name))[1] = auth.uid()::text);
create policy avatars_delete_own on storage.objects for delete to authenticated
  using (bucket_id = 'avatars' and (storage.foldername(name))[1] = auth.uid()::text);
