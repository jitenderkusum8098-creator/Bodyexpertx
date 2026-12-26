-- BodyExpertX public customer review profile and multi-media uploads.
alter table public.bex_public_reviews
  add column if not exists media_paths text[] not null default '{}';

insert into storage.buckets (id,name,public,file_size_limit,allowed_mime_types)
values (
 'bex-public-review-media','bex-public-review-media',true,20971520,
 array['image/jpeg','image/png','image/webp','image/gif','video/mp4','video/webm','video/quicktime']
)
on conflict (id) do update set
 public=excluded.public,
 file_size_limit=excluded.file_size_limit,
 allowed_mime_types=excluded.allowed_mime_types;

drop policy if exists "Public can upload review media" on storage.objects;
create policy "Public can upload review media"
on storage.objects for insert to anon, authenticated
with check (
 bucket_id='bex-public-review-media'
 and (storage.foldername(name))[1]='public-reviews'
);

drop policy if exists "Public can view review media" on storage.objects;
create policy "Public can view review media"
on storage.objects for select to anon, authenticated
using (bucket_id='bex-public-review-media');

drop policy if exists "BodyExpertX admins can delete review media" on storage.objects;
create policy "BodyExpertX admins can delete review media"
on storage.objects for delete to authenticated
using (
 bucket_id='bex-public-review-media'
 and exists (
  select 1 from public.user_profiles p
  where p.user_id=(select auth.uid()) and p.role='admin'
 )
);
