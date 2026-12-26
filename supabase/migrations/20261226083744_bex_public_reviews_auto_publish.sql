-- BodyExpertX Public Reviews: standalone from therapist and booking ratings.
create table if not exists public.bex_public_reviews (
  id uuid primary key default gen_random_uuid(),
  review_link_token uuid not null,
  customer_name text not null check (char_length(btrim(customer_name)) between 2 and 80),
  photo_path text,
  rating smallint not null check (rating between 1 and 5),
  review_text text not null check (char_length(btrim(review_text)) between 5 and 1500),
  admin_reply text,
  admin_reply_updated_at timestamptz,
  created_at timestamptz not null default now()
);
create index if not exists bex_public_reviews_created_at_idx on public.bex_public_reviews (created_at desc);
alter table public.bex_public_reviews enable row level security;
grant select, insert on public.bex_public_reviews to anon;
grant select, insert, delete on public.bex_public_reviews to authenticated;
grant update (admin_reply, admin_reply_updated_at) on public.bex_public_reviews to authenticated;
create policy "Public can read public reviews" on public.bex_public_reviews for select to anon, authenticated using (true);
create policy "Anyone can submit public reviews" on public.bex_public_reviews for insert to anon, authenticated
with check (review_link_token is not null and char_length(btrim(customer_name)) between 2 and 80 and rating between 1 and 5 and char_length(btrim(review_text)) between 5 and 1500);
create policy "BodyExpertX admins can reply to public reviews" on public.bex_public_reviews for update to authenticated
using (exists (select 1 from public.user_profiles p where p.user_id = (select auth.uid()) and p.role = 'admin'))
with check (exists (select 1 from public.user_profiles p where p.user_id = (select auth.uid()) and p.role = 'admin'));
create policy "BodyExpertX admins can delete public reviews" on public.bex_public_reviews for delete to authenticated
using (exists (select 1 from public.user_profiles p where p.user_id = (select auth.uid()) and p.role = 'admin'));
insert into storage.buckets (id,name,public,file_size_limit,allowed_mime_types)
values ('bex-public-review-photos','bex-public-review-photos',true,3145728,array['image/jpeg','image/png','image/webp'])
on conflict (id) do update set public=excluded.public,file_size_limit=excluded.file_size_limit,allowed_mime_types=excluded.allowed_mime_types;
create policy "Public can upload review photos" on storage.objects for insert to anon, authenticated
with check (bucket_id='bex-public-review-photos' and (storage.foldername(name))[1]='public-reviews');
create policy "Public can view review photos" on storage.objects for select to anon, authenticated
using (bucket_id='bex-public-review-photos');
create policy "BodyExpertX admins can delete review photos" on storage.objects for delete to authenticated
using (bucket_id='bex-public-review-photos' and exists (select 1 from public.user_profiles p where p.user_id=(select auth.uid()) and p.role='admin'));

do $$ begin
  if exists (select 1 from pg_publication where pubname='supabase_realtime')
     and not exists (select 1 from pg_publication_tables where pubname='supabase_realtime' and schemaname='public' and tablename='bex_public_reviews') then
    alter publication supabase_realtime add table public.bex_public_reviews;
  end if;
end $$;
