-- =========================================================
-- 🩵 for-jajah: ตั้งค่า Supabase (รันครั้งเดียว)
-- Supabase → SQL Editor → New query → วางทั้งไฟล์นี้ → Run
-- รันซ้ำได้ ไม่พัง และไม่ใส่ข้อมูลซ้ำ
-- =========================================================

-- 1) ตารางเก็บความทรงจำ
create table if not exists public.memories (
    id           uuid primary key default gen_random_uuid(),
    created_at   timestamptz not null default now(),
    date         date not null,
    title        text not null,
    caption      text,
    type         text not null default 'image' check (type in ('image', 'video')),
    media_url    text not null,          -- ลิงก์รูป/คลิป
    poster_url   text,                   -- รูปปกของคลิป
    storage_path text,                   -- ตำแหน่งไฟล์ใน Storage (ไว้ลบไฟล์)
    poster_path  text,
    place        text,
    lat          double precision check (lat between -90 and 90),
    lng          double precision check (lng between -180 and 180),
    created_by   uuid default auth.uid() references auth.users (id) on delete set null
);

-- 2) รายชื่อคนที่ "เพิ่ม-แก้-ลบ" ได้ (มีแค่เราสองคน)
--    คนนอกอ่านหรือแก้ตารางนี้ผ่านเว็บไม่ได้ (เปิด RLS แต่ไม่มีนโยบายให้ใคร)
create table if not exists public.editors (
    user_id uuid primary key references auth.users (id) on delete cascade,
    note    text
);
alter table public.editors enable row level security;
revoke all on public.editors from anon, authenticated;

-- 👉 ใส่ user id ของเราสองคนตรงนี้ แล้วเอาเครื่องหมาย -- ข้างหน้าออก
--    หา user id ได้ที่ Supabase → Authentication → Users → คอลัมน์ UID
--    (ต้องสร้างบัญชีของทั้งสองคนในหน้านั้นก่อน)
-- insert into public.editors (user_id, note) values
--     ('00000000-0000-0000-0000-000000000000', 'คนที่ 1'),
--     ('00000000-0000-0000-0000-000000000000', 'คนที่ 2')
-- on conflict (user_id) do nothing;

-- ฟังก์ชันเช็กว่าคนที่ล็อกอินอยู่อยู่ในรายชื่อ editors หรือเปล่า
create or replace function public.is_editor()
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
    select exists (select 1 from public.editors where user_id = auth.uid());
$$;
revoke all on function public.is_editor() from public;
grant execute on function public.is_editor() to anon, authenticated;

-- 3) สิทธิ์: ทุกคนที่เปิดเว็บ "ดู" ได้ / เฉพาะคนในรายชื่อ editors "เพิ่ม-แก้-ลบ" ได้
alter table public.memories enable row level security;

drop policy if exists "memories: anyone can read"        on public.memories;
drop policy if exists "memories: signed-in can add"      on public.memories;
drop policy if exists "memories: signed-in can edit"     on public.memories;
drop policy if exists "memories: signed-in can delete"   on public.memories;
drop policy if exists "memories: editors can add"        on public.memories;
drop policy if exists "memories: editors can edit"       on public.memories;
drop policy if exists "memories: editors can delete"     on public.memories;

create policy "memories: anyone can read"    on public.memories for select using (true);
create policy "memories: editors can add"    on public.memories for insert to authenticated with check ((select public.is_editor()));
create policy "memories: editors can edit"   on public.memories for update to authenticated using ((select public.is_editor())) with check ((select public.is_editor()));
create policy "memories: editors can delete" on public.memories for delete to authenticated using ((select public.is_editor()));

-- 4) ที่เก็บรูป/คลิป (ไฟล์ละไม่เกิน 50MB) — ดูได้ทุกคน อัปโหลด/ลบได้เฉพาะ editors
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('memories', 'memories', true, 52428800, array['image/*', 'video/*'])
on conflict (id) do update
    set public = excluded.public,
        file_size_limit = excluded.file_size_limit,
        allowed_mime_types = excluded.allowed_mime_types;

drop policy if exists "memories files: signed-in can upload" on storage.objects;
drop policy if exists "memories files: signed-in can delete" on storage.objects;
drop policy if exists "memories files: editors can upload"   on storage.objects;
drop policy if exists "memories files: editors can delete"   on storage.objects;

create policy "memories files: editors can upload" on storage.objects
    for insert to authenticated with check (bucket_id = 'memories' and (select public.is_editor()));
create policy "memories files: editors can delete" on storage.objects
    for delete to authenticated using (bucket_id = 'memories' and (select public.is_editor()));

-- 5) แนะนำ: ปิดการสมัครสมาชิกใหม่ด้วย
--    Supabase → Authentication → Sign In / Providers → ปิด "Allow new users to sign up"
--    (เว็บเราใช้แค่ล็อกอิน ไม่มีหน้าสมัคร)

-- 6) ใส่ความทรงจำเดิมทั้งหมดของเรา (ใส่แค่ครั้งแรกที่ตารางยังว่าง)
--    ไฟล์รูป/คลิปเดิมยังอยู่บน GitHub ในโฟลเดอร์ memories/
insert into public.memories (created_at, date, title, caption, type, media_url, poster_url, place, lat, lng)
select now() + make_interval(secs => n), d, title, caption, type, media_url, poster_url, place, lat, lng
from (values
    (0, '2025-11-08'::date, 'เดททึครั้งแรกของเรา 🍽️', 'ตอนนี้ร้านนี้กลายเป็นร้านโปรดของเราทั้งคู่ไปแล้วนะคะอีร่าน', 'image', 'memories/photo-first-date.jpg', null, 'เดชโคตรกะเพรา', 7.914313::float8, 98.336813::float8),
    (1, '2025-11-08'::date, 'คืนแรกที่เธอมาหาเค้า', 'ขอบคุณนะคะที่ทำงานเหนื่อยทั้งวันแล้วยังมาหาเค้าอีก ถ้าเธอไม่มาหาวันนั้นจะได้เจอกันมั้ยนะ??', 'video', 'memories/clip-2025-11-08.mp4', 'memories/clip-2025-11-08-poster.jpg', 'Culture Phuket', 7.883438::float8, 98.387313::float8),
    (2, '2025-11-10'::date, 'Photo Booth ด้วยกันครั้งแรก 📸', 'คิดยังไงถึงชวนไปถ่ายกันนะเนี่ย', 'image', 'memories/photo-2025-11-10.jpg', null, 'ภูเก็ต', 7.8837::float8, 98.3897::float8),
    (3, '2026-02-01'::date, 'วันแรกที่เป็นแฟนกัน 🩵', '13:52 นาฬิกา เวลาที่ดีที่สุดของปีนี้', 'image', 'couple1.jpg', null, null, null::float8, null::float8),
    (4, '2026-01-19'::date, 'บาร์ของเรา 🍸', 'เค้ารู้นะคะว่าแฟนอยากไปอีกไว้ไปด้วยกันนะคะ ดื่มๆ👉🏻👈🏻 ละก็กลับมาาา...', 'image', 'memories/photo-2026-01-19-bar.jpg', null, 'Club No.43', 7.885174::float8, 98.387474::float8),
    (5, '2026-01-24'::date, 'First Zipline 🪂', 'ซิปไลน์แรกของเรา ไว้ไปเสียวกันหลายๆที่นะคะ', 'image', 'memories/photo-2026-01-24-zipline.jpg', null, 'Flying Hanuman', 7.924563::float8, 98.322813::float8),
    (6, '2026-02-01'::date, 'ภาพวาดผ้าใบรูปแรก 🎨', 'ขอบคุณนะคะที่พาไปเที่ยวไกลๆ แจ๊สแข็งแรงที่สุด', 'image', 'memories/photo-2026-02-01-canvas.jpg', null, 'Cominghome Cafe', 7.766313::float8, 98.317563::float8),
    (7, '2026-02-14'::date, 'First Valentine''s 💐', 'ดอกไม้ดอกแรกของเรา ดีใจที่ได้ให้เธอนะคะ', 'video', 'memories/clip-2026-02-14-valentine.mp4', 'memories/clip-2026-02-14-valentine-poster.jpg', 'Culture Phuket', 7.883438::float8, 98.387313::float8),
    (8, '2026-07-27'::date, 'ต่างประเทศด้วยกันครั้งแรก ✈️', 'วันหลังไปหลายๆประเทศด้วยกันเลยนะคะ', 'image', 'memories/photo-2026-07-27.jpg', null, 'Ghost Museum, ปีนัง', 5.4138::float8, 100.3349::float8)
) as v(n, d, title, caption, type, media_url, poster_url, place, lat, lng)
where not exists (select 1 from public.memories);
