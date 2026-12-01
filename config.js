// ตั้งค่าการเชื่อมต่อ Supabase
// เอาค่ามาจาก Supabase Dashboard → Project Settings → API (หรือ Data API / API Keys)
// ถ้าเว้นว่างไว้ เว็บจะทำงานแบบบันทึกในเครื่องอย่างเดียว
window.APP_CONFIG = {
  SUPABASE_URL: "https://fuwhxeoyozxwosrwxsrk.supabase.co",       // เช่น "https://abcdefgh.supabase.co"
  SUPABASE_ANON_KEY: "sb_publishable_UUZ1nc7UKHS6-mDTawQTkg_U37nFZwy"   // ใช้ anon key หรือ publishable key (sb_publishable_...) เท่านั้น
                          // ห้ามใส่ service_role / secret key เด็ดขาด เพราะไฟล์นี้ใครก็เปิดดูได้
};
