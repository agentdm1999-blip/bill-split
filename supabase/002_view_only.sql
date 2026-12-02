-- =========================================================
--  อัปเดต: ลิงก์แชร์ = ดูอย่างเดียว, แก้ได้เฉพาะคนที่มี "รหัสแก้ไข"
--  วิธีใช้: Supabase → SQL Editor → New query → วางทั้งไฟล์ → Run (รันซ้ำได้)
-- =========================================================

-- เก็บรหัสแก้ไขแบบ hash (ไม่เก็บรหัสจริง)
alter table public.bills add column if not exists edit_key_hash text;

-- ลบฟังก์ชันบันทึกตัวเก่า (ที่ใครรู้รหัสบิลก็แก้ได้)
drop function if exists public.save_bill(text, jsonb);

-- บันทึกบิล: ต้องส่งรหัสแก้ไขที่ถูกต้องมาด้วย
create or replace function public.save_bill(p_id text, p_data jsonb, p_key text)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_hash text;
  v_row  public.bills%rowtype;
begin
  if p_id !~ '^[a-z0-9]{8,64}$' then
    raise exception 'invalid bill id';
  end if;
  if p_key is null or p_key !~ '^[a-z0-9]{20,64}$' then
    raise exception 'invalid edit key';
  end if;
  if pg_column_size(p_data) > 200000 then
    raise exception 'bill too large';
  end if;

  v_hash := encode(sha256(convert_to(p_key, 'UTF8')), 'hex');

  select * into v_row from public.bills where id = p_id for update;

  if not found then
    insert into public.bills (id, data, edit_key_hash, updated_at)
    values (p_id, p_data, v_hash, now());
    return;
  end if;

  -- บิลเก่าที่สร้างก่อนมีระบบนี้ (ยังไม่มีรหัส) → คนแรกที่บันทึกได้เป็นเจ้าของ
  if v_row.edit_key_hash is not null and v_row.edit_key_hash <> v_hash then
    raise exception 'forbidden: wrong edit key';
  end if;

  update public.bills
     set data = p_data,
         edit_key_hash = v_hash,
         updated_at = now()
   where id = p_id
     and coalesce((data->>'_ts')::bigint, 0) <= coalesce((p_data->>'_ts')::bigint, 0);
end;
$$;

revoke all on function public.save_bill(text, jsonb, text) from public;
grant execute on function public.save_bill(text, jsonb, text) to anon, authenticated;
