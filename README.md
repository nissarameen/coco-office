# COCO OFFICE

โมเดล SketchUp ล่าสุดและแบบก่อสร้าง 12 แผ่น พร้อมมุมมองภายนอก แปลน Isometric เดินชม และทัวร์ห้อง

เว็บ: https://nissarameen.github.io/coco-office/

ภาพเรนเดอร์: https://nissarameen.github.io/coco-office/iso/ (ไฟล์อยู่ใน `dist/iso/`) มุมไอโซทั้งหลังและแยกชั้น กลางวันกับกลางคืน ภาพภายนอก 3 มุม และภาพในห้องห้องละ 2 ภาพ

ทุกครั้งที่ merge เข้า `main` ไฟล์ใน `dist/` จะถูก deploy ขึ้น GitHub Pages อัตโนมัติ (`.github/workflows/pages.yml`)

## การแสดงผลวัสดุ (viewer-r9)

- วัสดุแบบ PBR: กำหนดความเงา (roughness/metalness) ตามชนิดวัสดุ, bump จาก texture เดิมของแต่ละวัสดุ และผิวปูนฉาบแบบ procedural สำหรับผนังที่ไม่มี texture โดยไม่ต้องโหลดไฟล์เพิ่ม
- แสง environment แบบ procedural + เงาแดดที่คำนวณครั้งเดียว (อัปเดตเมื่อเลื่อนแสงอาทิตย์) จึงเบาบนมือถือ
- มุมภายนอกโหลดเฉพาะส่วนชั้น 3 ของโมเดลเดิม (`exterior-upper-v8`) และโมเดลชั้น 1–2 แบบรวม vertex ซ้ำ (`latest-floor*-v8`)
- บังคับระดับคุณภาพได้ด้วย `?q=mobile` หรือ `?q=desktop`
