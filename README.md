# BreakScamWakeUp

แอปมือถือที่ใช้ AI ฟังสายโทรศัพท์แบบสด ตรวจจับการหลอกลวงจากเจตนาและพฤติกรรม แล้วช่วยพาผู้ใช้ออกจากสายไปคุยกับคนที่ไว้ใจก่อนเกิดความเสียหาย

**Detect. Intervene. Protect.**

> **สถานะ:** กำลังทำ Phase 3 โดย Phase 0–2 ยังมีงานค้าง มีชุดทดสอบการตรวจจับ, backend, AI worker และแอป Android สำหรับทดสอบในเครื่อง ยังไม่เคยทดสอบกับเสียงพูดไทยจริง และยังใช้กับสายจริงไม่ได้

## ทำงานอย่างไร

```text
คนโทรเข้า → เบอร์ผู้ใช้ → AIS/True โอนสาย → เบอร์ Twilio → LiveKit → แอปผู้ใช้
                                                          ↓
                                              AI ถอดเสียงและวิเคราะห์
                                                          ↓ เสี่ยงวิกฤต
                                        แยกสายต้องสงสัย → โทรหาคนที่ไว้ใจ
```

ผู้ใช้ติดตั้งแอปฝ่ายเดียว คนโทรเข้าโทรเบอร์เดิมตามปกติ

## ขอบเขตเวอร์ชันแรก

- **มี:** รับสายในแอป วิเคราะห์สายสด เตือนตามระดับความเสี่ยง และโทรหาคนที่ไว้ใจ
- **ไม่มี:** LINE, Messenger, WhatsApp, วิดีโอ, การเก็บไฟล์เสียง และการโทรหาตำรวจอัตโนมัติ

## เทคโนโลยีที่วางแผนไว้

| ส่วน | เทคโนโลยี | สถานะ |
|---|---|---|
| Mobile | Flutter | ยืนยันแล้ว |
| Backend | Go | ยืนยันแล้ว |
| คุมสาย | LiveKit | ยืนยันแล้ว |
| เบอร์และ SIP Trunk | Twilio | ยืนยันเส้นทางแล้ว รอทดสอบ |
| AI worker | Python + LiveKit Agents | ยืนยันแล้ว |
| ถอดเสียง | Deepgram Nova-3 | ยืนยันเป็นตัวเริ่มต้น รอทดสอบเสียงไทย |
| วิเคราะห์ | combo `LLM-Model` ผ่าน 9router | ยืนยันเป็นตัวเริ่มต้นสำหรับพัฒนา ยังไม่เลือกผู้ให้บริการสำหรับใช้จริง |
| Data | PostgreSQL 18 | ยืนยันแล้ว ยังไม่ implement |
| OTP ทาง SMS | Twilio Verify | ยืนยันแล้ว ยังไม่ implement |
| Cache | Redis | เสนอ |

## รันในเครื่องด้วย Docker Compose

เปิด Docker Desktop ในโหมด Linux containers แล้วคัดลอก `.env.example` เป็น `.env` ที่โฟลเดอร์หลัก (git ignore แล้ว) ใส่ `LIVEKIT_API_KEY` และสุ่ม `LIVEKIT_API_SECRET` กับ `DEV_USER_TOKEN` ให้ยาวอย่างน้อย 32 ตัวอักษร เช่นด้วย `[Convert]::ToHexString([Security.Cryptography.RandomNumberGenerator]::GetBytes(24))` จากนั้นรัน:

```powershell
docker compose up -d
```

Compose อ่าน `.env` ที่โฟลเดอร์หลักเอง และ build image ครั้งแรกให้ ถ้าแก้โค้ด backend ให้ใช้ `docker compose up --build -d`

ตรวจสถานะด้วย `docker compose ps` และ `Invoke-RestMethod http://127.0.0.1:8080/readyz`

สำหรับแอป ต้องมี Flutter 3.50.3, JDK 17, Android SDK และ emulator หรือโทรศัพท์ที่เชื่อมด้วย USB ดูชื่ออุปกรณ์จาก `adb devices` แล้วรันจาก PowerShell หน้าต่างเดิม:

```powershell
cd mobile
$device = 'emulator-5554'
foreach ($p in 8080, 7880, 7881) { adb -s $device reverse tcp:$p tcp:$p }
flutter run -d $device "--dart-define=DEV_USER_TOKEN=$env:DEV_USER_TOKEN"
```

วิธีทดสอบสายเข้าและญาติจำลองอยู่ใน [mobile/README.md](mobile/README.md) เมื่อเลิกใช้งานให้หยุด Flutter แล้วกลับมาที่โฟลเดอร์หลักและรัน `docker compose down`

หากต้องการรัน integration tests เดิม ให้หยุด Compose ที่โฟลเดอร์หลักก่อน แล้วใช้ LiveKit ใน `infra/compose.yaml` ตาม [backend/README.md](backend/README.md)

## เอกสาร

| ไฟล์ | เนื้อหา |
|---|---|
| [docs/PRD.md](docs/PRD.md) | ความต้องการและเกณฑ์ตรวจรับ |
| [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) | โครงสร้างระบบและลำดับการทำงานของสาย |
| [docs/DATABASE.md](docs/DATABASE.md) | ตารางข้อมูลและระยะเวลาเก็บ |
| [docs/openapi.yaml](docs/openapi.yaml) | สัญญา API |
| [docs/SECURITY.md](docs/SECURITY.md) | ความปลอดภัยและความเป็นส่วนตัว |
| [docs/DESIGN_SYSTEM.md](docs/DESIGN_SYSTEM.md) | สี ตัวอักษร และ component |
| [docs/UI_DESIGN_BRIEF.md](docs/UI_DESIGN_BRIEF.md) | รายละเอียดหน้าจอสำหรับส่งให้ผู้ออกแบบ |
| [docs/PLANS.md](docs/PLANS.md) | แผนพัฒนา |
| [ai-worker/benchmark/README.md](ai-worker/benchmark/README.md) | ชุดบทสนทนาจำลองและวิธีวัดผล |
| [docs/adr/](docs/adr/) | เหตุผลของการตัดสินใจหลัก |
| [backend/README.md](backend/README.md) | วิธีรันและทดสอบ backend |
| [ai-worker/README.md](ai-worker/README.md) | วิธีรันและทดสอบ AI worker |
| [mobile/README.md](mobile/README.md) | วิธีรันและทดสอบแอป |
| [TODO.md](TODO.md) | งานปัจจุบัน |

