# SESSION HANDOFF BRIEF

Handoff ID: HND-20261220-211624
Timestamp: 2026-12-20 21:16:24 +07:00
Branch/Workspace: `feature/add-phase-2` ที่ `79f8e92` (นำ origin 9 commit ยังไม่ push), `d:\!Project\BreakScamWakeUp`, working tree สะอาดก่อนเขียนไฟล์นี้

Brief ก่อนหน้า `HND-20261220-201548` และ `HND-20261220-210500` เป็นประวัติแล้ว ดูได้ด้วย `git show 0a312f9:SESSION_HANDOFF.md` และ `git show 79f8e92:SESSION_HANDOFF.md`

## 1. Objective And Authorization

Active Task ID: Phase 4 (ช่วยเหลือผู้ใช้และแยกสาย) ใน `docs/PLANS.md` สถานะ in progress

Authorized scope: ผู้ใช้สั่งให้แก้ข้อของผู้ตรวจระดับต่ำที่ทำได้ในรอบนี้ แล้วเขียนไฟล์แจกงานเล็กให้เพื่อน การโทรหาญาติอัตโนมัติและนับถอยหลัง**ปิดไว้** ใช้ญาติจำลอง ไม่ใช้เครื่องจริง (ผู้ใช้ยังไม่มีเครื่อง) ไม่ได้อนุญาต subagent ในรอบนี้

## 2. Completed And Verified Work

Changed Files (commit `4c2c484`, `7a47720`, `79f8e92` ทำโดยผู้ใช้ ไม่มีงานค้างที่ยังไม่ commit):

- `backend/internal/calls/intervention.go`: Idempotency-Key เดิมกับ `contactId` ต่างกันคืน `ErrKeyReused` (422)
- `backend/internal/calls/redact.go`: `LogSafe` ตัดชื่อห้องกับ UUID ออกจาก error ที่ log ใช้ใน `httpapi.unexpected` และ `cmd/api` sweep
- เทสต์: `intervention_test.go`, `redact_test.go`, `httpapi/intervention_test.go`
- `docs/openapi.yaml` (คำอธิบาย 422), `TODO.md`
- `docs/TASKS_FOR_CONTRIBUTORS.md`: แจกงานเล็ก 7 งาน (B1 ถึง B3, F1 ถึง F4) พร้อมตารางสถานะและกฎ "Claude ห้ามแตะงานของเพื่อน", บรรทัดชี้ไฟล์นี้ใน `TODO.md`

Test Results (รันในรอบนี้ หลังแก้ backend ก่อน commit `4c2c484`):

- `backend`: `gofmt -l .` ไม่มีผลลัพธ์, `go vet ./...` ผ่าน, `go test -count=1 ./...` ผ่านทุก package
- `docs/openapi.yaml` อ่านด้วย YAML parser ได้
- ไม่ได้รัน: integration test กับ LiveKit (ไม่ได้แก้ call flow), `go test -race` (ไม่มี gcc), `mobile` ทุกชุด, worker, benchmark ผลเทสต์ mobile ล่าสุด (87 ผ่าน) เป็นของ session ก่อนและไม่ได้รันซ้ำ

## 3. Pending Work

ดูหัวข้อ Phase 4 ใน `TODO.md` ที่ยังไม่ผ่าน: ทดสอบ 3 เครื่องและลองปุ่ม 1441/191 บนเครื่องจริง (รอเครื่อง), ตรวจอิสระซ้ำพร้อมอ่านเทสต์, ปุ่ม "ฉันปลอดภัย" ยังไม่แจ้ง backend, ตรวจ ADR-0005 กับ SIP จริง (Phase 6)

ข้อของผู้ตรวจที่ยังไม่แก้และรอผู้ใช้ตัดสินใจ: นโยบายเมื่อ `Dial` หมดเวลาแต่อาจกำลังโทรอยู่, สายที่แยกแล้วล้มเหลวค้าง 10 นาที, ห้องญาติที่ญาติเข้าก่อนระบบสร้างห้อง (โค้ดลงทะเบียน attempt ก่อน `Dial` แล้ว ยังไม่ยืนยันว่าเกิดจริง)

## 4. Verified Decisions

- งาน B1 ถึง B3 และ F1 ถึง F4 เป็นของเพื่อนผู้ใช้ **Claude ห้ามแตะหรือทำซ้ำ** ดูสถานะที่ตารางใน `docs/TASKS_FOR_CONTRIBUTORS.md` ก่อนแก้ไฟล์ในขอบเขตเหล่านั้น (`redact_test.go`, ส่วน `Idempotency-Key` ใน `ARCHITECTURE.md` กับ `SECURITY.md`, `mobile/lib/` ในประเด็นสี ข้อความ และธีม)
- ไม่แจกงานปุ่ม "ฉันปลอดภัย" เพราะต้องแก้ API ให้ตกลง contract กับผู้ใช้ก่อน
- แยกสายด้วยการถอดผู้ใช้ออกจากห้องคนโทรแล้วยืนยันว่าออกแล้ว แล้วโทรญาติในห้อง `help-<uuid>` แยก (ADR-0005 สถานะ Proposed) ถ้าผู้ใช้เลือกญาติ โทรเฉพาะคนนั้น
- โมเดลให้ความเห็นเท่านั้น Go risk policy ตัดสินทุกการกระทำ แอปเปิดแป้นโทร 1441 และ 191 ด้วย `ACTION_DIAL` ผู้ใช้กดโทรเอง
- `flutter` ไม่อยู่ใน PATH ใช้ `C:\Users\title\develop\flutter\bin`; Gradle ใช้ `-Dorg.gradle.jvmargs=-Xmx1536m`; Python ใช้ `PYTHONUTF8=1`
- แก้ไฟล์ด้วย Python บน Windows ต้องเปิดด้วย `newline=''` ไม่เช่นนั้นไฟล์ LF กลายเป็น CRLF

## 5. Known Failures And Limits

- ยังไม่มีเสียงสรุปให้ญาติ ไม่มีการโทรจริง ใช้ญาติจำลองผ่าน `DEV_CONTACT_TOKEN`
- ผู้ตรวจอิสระรอบแรกอ่านโค้ดอย่างเดียว ข้อที่แก้แล้วยังไม่มีใครตรวจซ้ำ ผู้ใช้สั่งว่าไม่ต้องตรวจในรอบนี้
- `dev_contact.dart` และปุ่มโทรไม่เคยรันบนอุปกรณ์
- ยังไม่ได้ส่งคำขอไป Deepgram หรือ 9router ยังไม่ได้วัดอัตราเตือนผิดบน test split (467 คำขอ)
- งานฝั่ง mobile ในไฟล์แจกงาน (F1 ถึง F4) เขียนจากกฎโปรเจกต์ ไม่ได้ตรวจโค้ด mobile ว่ามีปัญหาจริง
- ห้ามใช้กับสายจริง (ยังไม่มีเสียงแจ้งต้นสาย ความยินยอม และข้อจำกัดของ Phase 0 ถึง 3 ยังเหมือนเดิม)
- Container `refline-*` เป็นของโปรเจกต์อื่น ห้ามแตะ

## 6. Resume Boundary

Next Authorized Action: รอคำสั่งใหม่ ตัวเลือกที่ทำได้โดยไม่ซ้ำกับเพื่อน: เขียนขั้นตอนทดสอบ 3 เครื่อง, สรุปทางเลือกของนโยบายที่ค้าง 2 ข้อให้ผู้ใช้เลือก, ออกแบบ contract ปุ่ม "ฉันปลอดภัย"

Required Approval (ตาม `CLAUDE.md` และ `AGENTS.md`): การใช้ subagent ทุกครั้ง, คำขอไป Deepgram และ 9router (รวม batch 467 คำขอ), บริการเสียเงินและการโทรจริง, เปิดการโทรอัตโนมัติ, dependency หลักใหม่, git push (เพื่อนต้อง push ก่อนจึงจะเห็นไฟล์แจกงาน), การแก้ไฟล์ในขอบเขตงานของเพื่อน
