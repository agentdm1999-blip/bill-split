-- =========================================================
--  เรียลไทม์แบบเร็วและปลอดภัย
--  - ฐานข้อมูลส่งข้อมูลบิลใหม่ให้ทุกคนที่เปิดบิลอยู่ทันทีหลังบันทึก (ไม่ต้องโหลดซ้ำ)
--  - ช่องเรียลไทม์เป็นแบบ private: หน้าเว็บส่งข้อความปลอมหากันไม่ได้ (ส่งได้แค่สถานะ "กำลังดู")
--  - หลังบ้านได้รับการแจ้งเตือนเมื่อมีบิลเปลี่ยน/ถูกลบ
--  วิธีใช้: Supabase → SQL Editor → New query → วางทั้งไฟล์ → Run (รันซ้ำได้)
--  ต้องรัน 002_view_only.sql และ 003_admin.sql มาก่อน
-- =========================================================

-- ส่งข้อความเรียลไทม์ (ถ้าส่งไม่สำเร็จ ห้ามทำให้การบันทึกล้ม)
create or replace function public._rt_send(p_topic text, p_event text, p_payload jsonb)
returns void
language plpgsql security definer set search_path = public
as $$
begin
  perform realtime.send(p_payload, p_event, p_topic, true);
exception when others then
  null;
end;
$$;
revoke all on function public._rt_send(text, text, jsonb) from public, anon, authenticated;

-- แจ้งทุกคนที่เปิดบิล + หลังบ้าน
create or replace function public._bill_changed(p_id text, p_data jsonb)
returns void
language plpgsql security definer set search_path = public
as $$
begin
  perform public._rt_send('bill:' || p_id, 'state', jsonb_build_object('id', p_id, 'data', p_data));
  perform public._rt_send('admin:bills', 'changed', jsonb_build_object('id', p_id));
end;
$$;
revoke all on function public._bill_changed(text, jsonb) from public, anon, authenticated;

create or replace function public._bill_deleted(p_id text)
returns void
language plpgsql security definer set search_path = public
as $$
begin
  perform public._rt_send('bill:' || p_id, 'deleted', jsonb_build_object('id', p_id));
  perform public._rt_send('admin:bills', 'changed', jsonb_build_object('id', p_id));
end;
$$;
revoke all on function public._bill_deleted(text) from public, anon, authenticated;

-- บันทึกบิล (เจ้าของ) + ส่งเรียลไทม์
create or replace function public.save_bill(p_id text, p_data jsonb, p_key text)
returns void
language plpgsql security definer set search_path = public
as $$
declare
  v_hash text;
  v_row  public.bills%rowtype;
begin
  if p_id !~ '^[a-z0-9]{8,64}$' then raise exception 'invalid bill id'; end if;
  if p_key is null or p_key !~ '^[a-z0-9]{20,64}$' then raise exception 'invalid edit key'; end if;
  if pg_column_size(p_data) > 200000 then raise exception 'bill too large'; end if;

  v_hash := encode(sha256(convert_to(p_key, 'UTF8')), 'hex');
  select * into v_row from public.bills where id = p_id for update;

  if not found then
    insert into public.bills (id, data, edit_key_hash, updated_at) values (p_id, p_data, v_hash, now());
    perform public._bill_changed(p_id, p_data);
    return;
  end if;

  if v_row.edit_key_hash is not null and v_row.edit_key_hash <> v_hash then
    raise exception 'forbidden: wrong edit key';
  end if;

  update public.bills
     set data = p_data, edit_key_hash = v_hash, updated_at = now()
   where id = p_id
     and coalesce((data->>'_ts')::bigint, 0) <= coalesce((p_data->>'_ts')::bigint, 0);
  if found then
    perform public._bill_changed(p_id, p_data);
  end if;
end;
$$;

-- บันทึกบิล (แอดมิน) + ส่งเรียลไทม์
create or replace function public.admin_save_bill(p_id text, p_data jsonb)
returns void
language plpgsql security definer set search_path = public
as $$
begin
  perform public._require_admin();
  if pg_column_size(p_data) > 200000 then raise exception 'bill too large'; end if;
  update public.bills set data = p_data, updated_at = now() where id = p_id;
  if not found then raise exception 'bill not found'; end if;
  perform public._bill_changed(p_id, p_data);
end;
$$;

-- ลบบิล (แอดมิน) + แจ้งหน้าที่เปิดบิลนั้นอยู่ทันที
create or replace function public.admin_delete_bills(p_ids text[])
returns int
language plpgsql security definer set search_path = public
as $$
declare r record; n int := 0;
begin
  perform public._require_admin();
  for r in delete from public.bills where id = any(p_ids) returning id loop
    perform public._bill_deleted(r.id);
    n := n + 1;
  end loop;
  return n;
end;
$$;

create or replace function public.admin_delete_older_than(p_days int)
returns int
language plpgsql security definer set search_path = public
as $$
declare r record; n int := 0;
begin
  perform public._require_admin();
  if p_days is null or p_days < 1 then raise exception 'days must be >= 1'; end if;
  for r in delete from public.bills where updated_at < now() - make_interval(days => p_days) returning id loop
    perform public._bill_deleted(r.id);
    n := n + 1;
  end loop;
  return n;
end;
$$;

-- นโยบายช่องเรียลไทม์ (private channels)
-- is_admin ต้องเรียกได้จาก anon ด้วย (คืน false) เพราะถูกใช้ในนโยบายด้านล่าง
grant execute on function public.is_admin() to anon;

drop policy if exists "billsplit: receive bill and admin topics" on realtime.messages;
create policy "billsplit: receive bill and admin topics"
  on realtime.messages for select to anon, authenticated
  using (
    realtime.topic() like 'bill:%'
    or (realtime.topic() = 'admin:bills' and public.is_admin())
  );

-- หน้าเว็บส่งได้แค่ presence (นับคนที่กำลังดู) ส่ง broadcast เองไม่ได้
drop policy if exists "billsplit: presence on bill topics" on realtime.messages;
create policy "billsplit: presence on bill topics"
  on realtime.messages for insert to anon, authenticated
  with check (
    realtime.messages.extension = 'presence'
    and realtime.topic() like 'bill:%'
  );
