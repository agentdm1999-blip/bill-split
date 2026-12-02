-- =========================================================
--  หารค่าอาหาร — Supabase schema
--  วิธีใช้: Supabase Dashboard → SQL Editor → New query → วางทั้งไฟล์ → Run
--  รันซ้ำได้ ไม่พัง
--  ติดตั้งใหม่: รันไฟล์นี้ก่อน แล้วตามด้วย 002_view_only.sql
-- =========================================================

-- 1) ตารางเก็บบิล (1 แถว = 1 บิล, เก็บข้อมูลทั้งบิลเป็น JSON)
create table if not exists public.bills (
  id          text primary key check (id ~ '^[a-z0-9]{8,64}$'),
  data        jsonb not null default '{}'::jsonb,
  created_at  timestamptz not null default now(),
  updated_at  timestamptz not null default now()
);

-- 2) ปิดการเข้าถึงตารางตรงๆ จากหน้าเว็บ
--    เปิด RLS แต่ไม่สร้าง policy = anon อ่าน/เขียนตารางตรงไม่ได้ และ "ไล่ดูบิลทั้งหมด" ไม่ได้
--    หน้าเว็บต้องเรียกผ่านฟังก์ชันด้านล่างเท่านั้น ซึ่งต้องรู้รหัสบิลก่อน
alter table public.bills enable row level security;
revoke all on table public.bills from anon, authenticated;

-- 3) อ่านบิลตามรหัส
create or replace function public.get_bill(p_id text)
returns jsonb
language sql
stable
security definer
set search_path = public
as $$
  select data from public.bills where id = p_id;
$$;

-- 4) บันทึกบิล (สร้างใหม่ถ้ายังไม่มี)
--    ถ้ามีคนแก้พร้อมกัน จะเก็บเวอร์ชันที่ใหม่กว่า (ดูจาก _ts ที่หน้าเว็บส่งมา)
create or replace function public.save_bill(p_id text, p_data jsonb)
returns void
language plpgsql
security definer
set search_path = public
as $$
begin
  if p_id !~ '^[a-z0-9]{8,64}$' then
    raise exception 'invalid bill id';
  end if;
  if pg_column_size(p_data) > 200000 then
    raise exception 'bill too large';
  end if;

  insert into public.bills as b (id, data, updated_at)
  values (p_id, p_data, now())
  on conflict (id) do update
    set data = excluded.data,
        updated_at = now()
    where coalesce((b.data->>'_ts')::bigint, 0) <= coalesce((excluded.data->>'_ts')::bigint, 0);
end;
$$;

revoke all on function public.get_bill(text)        from public;
revoke all on function public.save_bill(text, jsonb) from public;
grant execute on function public.get_bill(text)        to anon, authenticated;
grant execute on function public.save_bill(text, jsonb) to anon, authenticated;

-- (ไม่บังคับ) ลบบิลที่ไม่มีใครแตะเกิน 180 วัน — รันเองเป็นครั้งคราว หรือตั้ง pg_cron
-- delete from public.bills where updated_at < now() - interval '180 days';
