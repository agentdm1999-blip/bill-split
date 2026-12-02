-- =========================================================
--  หลังบ้าน (Admin) — ดู / แก้ไข / ลบ บิลของผู้ใช้ทุกคน
--  วิธีใช้: Supabase → SQL Editor → New query → วางทั้งไฟล์ → Run (รันซ้ำได้)
--  จากนั้นเพิ่มตัวเองเป็นแอดมิน ตามคำสั่งท้ายไฟล์
-- =========================================================

-- รายชื่อแอดมิน (อ้างอิงผู้ใช้ใน Supabase Auth)
create table if not exists public.admins (
  user_id    uuid primary key references auth.users(id) on delete cascade,
  created_at timestamptz not null default now()
);
alter table public.admins enable row level security;
revoke all on table public.admins from anon, authenticated;

-- ผู้ใช้ที่ล็อกอินอยู่เป็นแอดมินหรือไม่
create or replace function public.is_admin()
returns boolean
language sql stable security definer set search_path = public
as $$
  select exists (select 1 from public.admins where user_id = auth.uid());
$$;

create or replace function public._require_admin()
returns void
language plpgsql stable security definer set search_path = public
as $$
begin
  if not public.is_admin() then
    raise exception 'forbidden: admin only';
  end if;
end;
$$;

-- ยอดรวมของบิล (คำนวณจาก JSON อย่างปลอดภัย แม้ข้อมูลจะผิดรูป)
create or replace function public._bill_total(p_data jsonb)
returns numeric
language sql immutable
as $$
  select coalesce(sum(
           (case when jsonb_typeof(i->'price') = 'number' then (i->>'price')::numeric else 0 end) *
           (case when jsonb_typeof(i->'qty')   = 'number' then (i->>'qty')::numeric   else 1 end)
         ), 0)
  from jsonb_array_elements(case when jsonb_typeof(p_data->'items') = 'array' then p_data->'items' else '[]'::jsonb end) i;
$$;

-- สถิติภาพรวม
create or replace function public.admin_stats()
returns table (bills bigint, created_7d bigint, updated_today bigint, no_key bigint, grand_total numeric)
language plpgsql stable security definer set search_path = public
as $$
begin
  perform public._require_admin();
  return query
  select count(*),
         count(*) filter (where b.created_at > now() - interval '7 days'),
         count(*) filter (where b.updated_at > date_trunc('day', now())),
         count(*) filter (where b.edit_key_hash is null),
         coalesce(sum(public._bill_total(b.data)), 0)
  from public.bills b;
end;
$$;

-- รายการบิล (ค้นหาจากชื่อบิล / รหัสบิล / ชื่อคน)
create or replace function public.admin_list_bills(p_search text default '', p_limit int default 50, p_offset int default 0)
returns table (id text, title text, total numeric, people int, items int, has_key boolean,
               created_at timestamptz, updated_at timestamptz, total_count bigint)
language plpgsql stable security definer set search_path = public
as $$
#variable_conflict use_column
begin
  perform public._require_admin();
  return query
  select b.id,
         coalesce(b.data->>'title', ''),
         public._bill_total(b.data),
         case when jsonb_typeof(b.data->'people') = 'array' then jsonb_array_length(b.data->'people') else 0 end,
         case when jsonb_typeof(b.data->'items')  = 'array' then jsonb_array_length(b.data->'items')  else 0 end,
         b.edit_key_hash is not null,
         b.created_at, b.updated_at,
         count(*) over ()
  from public.bills b
  where coalesce(p_search, '') = ''
     or b.id ilike '%' || p_search || '%'
     or b.data->>'title' ilike '%' || p_search || '%'
     or (b.data->'people')::text ilike '%' || p_search || '%'
  order by b.updated_at desc
  limit least(greatest(coalesce(p_limit, 50), 1), 200)
  offset greatest(coalesce(p_offset, 0), 0);
end;
$$;

-- แอดมินบันทึกบิล (ไม่ต้องใช้รหัสแก้ไขของเจ้าของ)
create or replace function public.admin_save_bill(p_id text, p_data jsonb)
returns void
language plpgsql security definer set search_path = public
as $$
begin
  perform public._require_admin();
  if pg_column_size(p_data) > 200000 then
    raise exception 'bill too large';
  end if;
  update public.bills set data = p_data, updated_at = now() where id = p_id;
  if not found then
    raise exception 'bill not found';
  end if;
end;
$$;

-- ลบบิล (หลายบิลพร้อมกันได้)
create or replace function public.admin_delete_bills(p_ids text[])
returns int
language plpgsql security definer set search_path = public
as $$
declare n int;
begin
  perform public._require_admin();
  delete from public.bills where id = any(p_ids);
  get diagnostics n = row_count;
  return n;
end;
$$;

-- ลบบิลที่ไม่มีใครแก้เกิน N วัน
create or replace function public.admin_delete_older_than(p_days int)
returns int
language plpgsql security definer set search_path = public
as $$
declare n int;
begin
  perform public._require_admin();
  if p_days is null or p_days < 1 then
    raise exception 'days must be >= 1';
  end if;
  delete from public.bills where updated_at < now() - make_interval(days => p_days);
  get diagnostics n = row_count;
  return n;
end;
$$;

-- ออกรหัสแก้ไขใหม่ให้บิล (ลิงก์แก้ไขเดิมจะใช้ไม่ได้อีก)
create or replace function public.admin_reset_key(p_id text, p_key text)
returns void
language plpgsql security definer set search_path = public
as $$
begin
  perform public._require_admin();
  if p_key is null or p_key !~ '^[a-z0-9]{20,64}$' then
    raise exception 'invalid edit key';
  end if;
  update public.bills set edit_key_hash = encode(sha256(convert_to(p_key, 'UTF8')), 'hex') where id = p_id;
  if not found then
    raise exception 'bill not found';
  end if;
end;
$$;

-- สิทธิ์: เรียกได้เฉพาะผู้ใช้ที่ล็อกอิน (และฟังก์ชันจะเช็กอีกชั้นว่าเป็นแอดมิน)
revoke all on function public.is_admin()                          from public;
revoke all on function public._require_admin()                    from public;
revoke all on function public.admin_stats()                       from public;
revoke all on function public.admin_list_bills(text, int, int)    from public;
revoke all on function public.admin_save_bill(text, jsonb)        from public;
revoke all on function public.admin_delete_bills(text[])          from public;
revoke all on function public.admin_delete_older_than(int)        from public;
revoke all on function public.admin_reset_key(text, text)         from public;
grant execute on function public.is_admin()                       to authenticated;
grant execute on function public.admin_stats()                    to authenticated;
grant execute on function public.admin_list_bills(text, int, int) to authenticated;
grant execute on function public.admin_save_bill(text, jsonb)     to authenticated;
grant execute on function public.admin_delete_bills(text[])       to authenticated;
grant execute on function public.admin_delete_older_than(int)     to authenticated;
grant execute on function public.admin_reset_key(text, text)      to authenticated;

-- =========================================================
--  เพิ่มตัวเองเป็นแอดมิน (ทำหลังจากสร้างผู้ใช้ใน Authentication → Users แล้ว)
--  เปลี่ยนอีเมลเป็นของคุณ แล้วรันเฉพาะบรรทัดนี้:
--
--  insert into public.admins (user_id)
--  select id from auth.users where email = 'อีเมลของคุณ@example.com'
--  on conflict do nothing;
-- =========================================================
