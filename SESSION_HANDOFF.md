# SESSION HANDOFF BRIEF

Handoff ID: HND-20261220-201548
Timestamp: 2026-12-20 20:15:48 +07:00
Branch/Workspace: `feature/add-phase-2` ที่ `8017989` (นำ origin 5 commit ยังไม่ push), `d:\!Project\BreakScamWakeUp`, working tree สะอาดก่อนเขียนไฟล์นี้

Brief ก่อนหน้า `HND-20261220-160121` เป็นประวัติแล้ว ดูได้ด้วย `git show 8017989:SESSION_HANDOFF.md`

## 1. Objective And Authorization

Active Task ID: Phase 4 (ช่วยเหลือผู้ใช้และแยกสาย) ใน `docs/PLANS.md` สถานะ in progress

Authorized scope: ผู้ใช้สั่งเริ่ม Phase 4 โดย **ปิดการโทรหาญาติอัตโนมัติและนับถอยหลังไว้** ใช้ญาติจำลอง ให้ผู้ตรวจอิสระ (subagent อ่านอย่างเดียว) ตรวจการแยกสายหนึ่งรอบ แก้ข้อที่ 3 (โทรเฉพาะคนที่เลือก) และทำข้อ 1 กับ 2 (ปิดข้อ 4 ของผู้ตรวจ, ปุ่มเปิดแป้นโทร 1441 และ 191) การอนุญาต subagent ใช้กับรอบนั้นเท่านั้น

## 2. Completed And Verified Work

Changed Files (commit `fa954cb`, `1a10d88`, `d104dd3`, `8017989`; commit ทำโดยผู้ใช้):

- `docs/adr/0005-isolate-by-moving-the-user.md` (สถานะ Proposed), `docs/openapi.yaml`, `docs/ARCHITECTURE.md`, `docs/PLANS.md`, `TODO.md`, READMEs
- `backend/internal/calls/intervention.go` และเทสต์, `backend/internal/httpapi/intervention.go`, `backend/internal/rooms/livekit.go`, `cmd/api/main.go`, `integration/call_test.go`
- `mobile/lib/src/` (`call_api.dart`, `call_controller.dart`, `screens.dart`, `dialer.dart`), `mobile/lib/dev_contact.dart`, `MainActivity.kt` และเทสต์

Test Results (รันใน session ก่อน commit สุดท้าย ไม่ได้รันซ้ำตอนเขียน handoff และไม่ได้เก็บไฟล์ผล):

- `backend`: `gofmt -l .` ไม่มีผลลัพธ์, `go vet ./...` ผ่าน, `go test -count=1 ./...` ผ่าน
- integration `go test -tags integration -count=1 ./integration/` กับ LiveKit จริง ผ่าน 2 รอบติดกัน
- `mobile`: `dart format` exit 0, `flutter analyze` ไม่มีปัญหา, `flutter test` ผ่าน 87
- Kotlin `:app:compileDebugKotlin` ผ่าน (ไม่ได้ build APK ไม่ได้รันบนอุปกรณ์)
- `docs/openapi.yaml` อ่านได้ และลิงก์ในเอกสารที่แก้ไม่เสีย
- ไม่ได้รัน: `go test -race` (ไม่มี gcc), worker และ benchmark (ไม่ได้แก้ส่วนนั้น), การทดสอบบนอุปกรณ์จริงหรือ emulator

## 3. Pending Work

ดูหัวข้อ Phase 4 และรายการผู้ตรวจใน `TODO.md` เกณฑ์ที่ยังไม่ผ่าน: ทดสอบ 3 เครื่อง (คนโทร ผู้ใช้ ญาติ), ลองปุ่มโทรสายด่วนบนเครื่องจริง, ตรวจอิสระซ้ำหลังแก้โดยให้อ่านเทสต์ด้วย, ข้อ 5 ถึง 9 ของผู้ตรวจ (ระดับต่ำ), ปุ่ม "ฉันปลอดภัย" ยังไม่แจ้ง backend, ตรวจ ADR-0005 ซ้ำกับ SIP จริง (Phase 6)

## 4. Verified Decisions

- แยกสายด้วยการถอดผู้ใช้ออกจากห้องคนโทรแล้วยืนยันว่าออกแล้ว จากนั้นโทรญาติในห้อง `help-<uuid>` แยก การปิดสิทธิ์หรือถอดคนโทรไม่ได้ผลบน LiveKit v1.14.1 (คนโทรต่อใหม่ด้วย token เดิมแล้วได้ยิน) และ `MoveParticipant` ไม่รองรับ
- ผู้ใช้ได้ token ห้องญาติหลังญาติกด 1 เท่านั้น; ห้องคนโทรปิดตอนนั้น
- ผู้ใช้สั่งว่า ถ้าเลือกญาติ ให้โทรเฉพาะคนนั้น
- Token ห้องคนโทรของผู้ใช้อายุ 1 นาที และ `UserJoined` ถอดผู้ใช้ต่อแม้สายจบแล้วแต่ห้องยังไม่ปิด
- โมเดลให้ความเห็นเท่านั้น Go risk policy ตัดสินทุกการกระทำ (ADR-0003) แอปเปิดแป้นโทร 1441 และ 191 ด้วย `ACTION_DIAL` เท่านั้น ผู้ใช้ต้องกดโทรเอง
- `flutter` ไม่อยู่ใน PATH ใช้ `C:\Users\title\develop\flutter\bin`; Gradle ใช้ `-Dorg.gradle.jvmargs=-Xmx1536m`; Python ใช้ `PYTHONUTF8=1`

## 5. Known Failures And Limits

- ยังไม่มีการพูดสรุปให้ญาติฟัง (สถานะ `briefing` หมายถึงญาติเข้าห้องแล้ว) และไม่มีการโทรจริง ใช้ญาติจำลองผ่าน `DEV_CONTACT_TOKEN`
- ผู้ตรวจอิสระรอบแรกตรวจจากการอ่านโค้ด ไม่ได้อ่านเทสต์และไม่ได้รันอะไร ข้อ 1 ถึง 4 แก้แล้วแต่ยังไม่มีใครตรวจซ้ำ race ของ `workerID` ที่แก้แล้วไม่มีเทสต์ที่กำหนดผลได้และไม่ได้รัน `-race`
- `dev_contact.dart` และปุ่มโทรไม่เคยรันบนอุปกรณ์
- ยังไม่ได้ส่งคำขอไป Deepgram หรือ 9router ใน session นี้ ยังไม่ได้วัดอัตราเตือนผิดบน test split (467 คำขอ)
- ห้ามใช้กับสายจริง (ยังไม่มีเสียงแจ้งต้นสาย ความยินยอม และข้อจำกัดของ Phase 0 ถึง 3 ใน brief ก่อนหน้ายังเหมือนเดิม)
- Container `refline-*` เป็นของโปรเจกต์อื่น ห้ามแตะ

## 6. Resume Boundary

Next Authorized Action: รอคำสั่งใหม่ ตัวเลือกที่เสนอไว้: เขียนขั้นตอนทดสอบ 3 เครื่อง, ตรวจอิสระซ้ำ, หรือวัด test split

Required Approval (ตาม `CLAUDE.md` และ `AGENTS.md`): การใช้ subagent ทุกครั้ง, คำขอไป Deepgram และ 9router (รวม batch 467 คำขอ), บริการเสียเงินและการโทรจริง, เปิดการโทรอัตโนมัติ, dependency หลักใหม่, git commit และ push
