# 🍜 หารค่าอาหาร — วิธีเอาขึ้นออนไลน์ (Vercel + Supabase)

```
index.html            ← ตัวเว็บ
config.js             ← ใส่ URL + key ของ Supabase
supabase/schema.sql   ← สร้างตารางและฟังก์ชันในฐานข้อมูล
```

## ทำงานยังไง
- แต่ละบิลมีรหัสสุ่มของตัวเองใน URL เช่น `https://your-app.vercel.app/#b=k3j9x0a2m1p8qz`
- ส่งลิงก์นี้ให้เพื่อน แล้วทุกคนแก้บิลเดียวกันได้ และเห็นการเปลี่ยนแปลงแบบเรียลไทม์
- มุมบนขวาบอกสถานะว่าบันทึกออนไลน์แล้วหรือยัง และมีกี่คนกำลังดูบิลอยู่ (👀)
- ข้อมูลถูกเก็บไว้ใน Supabase และสำรองไว้ในเครื่องด้วย ถ้าเน็ตหลุดก็ยังใช้ต่อได้ พอกลับมาออนไลน์จะซิงก์ให้เอง
- ความปลอดภัย: หน้าเว็บอ่านหรือแก้บิลได้เฉพาะเมื่อรู้รหัสบิลเท่านั้น และไม่มีทางไล่ดูบิลของคนอื่นทั้งหมดได้ (ใช้ RLS ร่วมกับฟังก์ชัน `get_bill` / `save_bill`)

---

## ขั้นที่ 1 — ตั้งค่า Supabase
1. สมัครหรือเข้าสู่ระบบที่ https://supabase.com แล้วกด **New project** (ตั้งชื่อโปรเจกต์และรหัสผ่านฐานข้อมูล แนะนำให้เลือก Region เป็น Singapore)
2. ไปที่ **SQL Editor** แล้วกด **New query** วางเนื้อหาทั้งหมดของ `supabase/schema.sql` จากนั้นกด **Run**
3. ไปที่ **Project Settings → API** (หรือ **API Keys**) แล้วคัดลอกค่าต่อไปนี้
   - **Project URL** เช่น `https://abcdefgh.supabase.co`
   - **anon public key** หรือ **publishable key** (`sb_publishable_...`)
   > ⚠️ ห้ามใช้ `service_role` / `secret` key เพราะ key นี้จะอยู่ในหน้าเว็บที่ใครก็เปิดดูได้
4. ใส่ทั้งสองค่าลงใน `config.js`
   ```js
   window.APP_CONFIG = {
     SUPABASE_URL: "https://abcdefgh.supabase.co",
     SUPABASE_ANON_KEY: "eyJhbGciOi... หรือ sb_publishable_..."
   };
   ```
5. ตรวจ Realtime: ไปที่ **Realtime → Settings** แล้วดูว่าปิดตัวเลือก *"Allow public access" / private channels only* อยู่หรือเปล่า ต้องเปิดให้ public channel ใช้ได้ ซึ่งเป็นค่าเริ่มต้นอยู่แล้ว ถ้าตัวเลือกนี้ปิดอยู่ ข้อมูลยังบันทึกได้ แต่จะไม่อัปเดตแบบเรียลไทม์

ทดสอบในเครื่องได้เลยโดยเปิด `index.html` ป้ายมุมบนควรเปลี่ยนเป็น **☁️ บันทึกออนไลน์แล้ว**
(ถ้าใช้ไม่ได้ ให้เปิดผ่าน local server แทน เช่น `npx serve .`)

## ขั้นที่ 2 — Deploy ขึ้น Vercel

### วิธี A: ผ่าน GitHub (แนะนำ เพราะแก้โค้ดแล้ว push ขึ้นไป เว็บจะอัปเดตเอง)
1. สร้าง repository บน GitHub แล้ว push ไฟล์ทั้งหมดในโฟลเดอร์นี้ขึ้นไป
2. ไปที่ https://vercel.com/new แล้วกด **Import** repo นั้น
3. ตั้ง Framework Preset เป็น **Other** ไม่ต้องใส่ Build Command แล้วกด **Deploy**

### วิธี B: ใช้ Vercel CLI (ไม่ต้องใช้ GitHub)
```powershell
npm i -g vercel
```
```powershell
vercel
```
```powershell
vercel --prod
```
(รันในโฟลเดอร์นี้ ตอนรันครั้งแรกระบบจะให้ล็อกอินและถามตั้งค่าโปรเจกต์ ให้กด Enter ใช้ค่าเริ่มต้นได้เลย)

เมื่อเสร็จจะได้ลิงก์ `https://<ชื่อโปรเจกต์>.vercel.app` 🎉

---

## หมายเหตุ
- ใครที่มีลิงก์บิลจะแก้บิลนั้นได้ ดังนั้นควรแชร์เฉพาะในกลุ่มเพื่อน
- ถ้าแก้พร้อมกันหลายคน ข้อมูลที่บันทึกทีหลังสุดจะชนะ (last write wins)
- ถ้าอยากลบบิลเก่าที่ไม่ได้ใช้ มีคำสั่ง SQL ตัวอย่างไว้ท้ายไฟล์ `schema.sql`
- แพ็กเกจฟรีของ Supabase จะ *pause* โปรเจกต์อัตโนมัติถ้าไม่มีการใช้งานเกิน 7 วัน ให้เข้า Dashboard แล้วกด Restore เพื่อเปิดใช้ใหม่
