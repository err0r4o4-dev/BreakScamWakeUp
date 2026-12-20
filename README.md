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
| Data | PostgreSQL, Redis | เสนอ |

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

