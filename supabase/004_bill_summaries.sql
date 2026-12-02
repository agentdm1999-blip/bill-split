-- =========================================================
--  รายการ "บิลล่าสุด" ดึงชื่อ/ยอดจาก Supabase (ไม่ใช้ข้อมูลที่ค้างในเบราว์เซอร์)
--  วิธีใช้: Supabase → SQL Editor → New query → วางทั้งไฟล์ → Run (รันซ้ำได้)
--  ต้องรัน 003_admin.sql มาก่อน (ใช้ฟังก์ชัน _bill_total)
-- =========================================================

-- คืนข้อมูลสรุปเฉพาะบิลที่ส่งรหัสมา (ต้องรู้รหัสบิลก่อนถึงจะเห็น เหมือน get_bill)
create or replace function public.get_bill_summaries(p_ids text[])
returns table (id text, title text, total numeric, updated_at timestamptz)
language plpgsql stable security definer set search_path = public
as $$
#variable_conflict use_column
begin
  if p_ids is null or array_length(p_ids, 1) is null then
    return;
  end if;
  if array_length(p_ids, 1) > 100 then
    raise exception 'too many ids';
  end if;
  return query
  select b.id, coalesce(b.data->>'title', ''), public._bill_total(b.data), b.updated_at
  from public.bills b
  where b.id = any(p_ids)
  order by b.updated_at desc;
end;
$$;

revoke all on function public.get_bill_summaries(text[]) from public;
grant execute on function public.get_bill_summaries(text[]) to anon, authenticated;
