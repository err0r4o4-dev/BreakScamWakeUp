# SESSION HANDOFF BRIEF

Handoff ID: HND-20261220-063254
Timestamp: 2026-12-20 06:32:54 +07:00
Branch/Workspace: `feature/add-phase-2` ที่ `65df9bf`, `d:\!Project\BreakScamWakeUp` ก่อนเขียนไฟล์นี้ไม่มีงานค้าง commit

Brief ก่อนหน้า `HND-20261220-023645` เป็นประวัติแล้ว ดูได้ด้วย `git show 65df9bf:SESSION_HANDOFF.md`

## 1. Objective And Authorization

Active Task ID: none assigned. Phase 2 (สายคุยสองทางผ่านแอป) ใน `docs/PLANS.md` โดย Phase 0 และ 1 ยังมีงานค้าง

Authorized scope: ผู้ใช้สั่งทำ Phase 2 ต่อ ให้ `independent-reviewer` ตรวจสองรอบ และให้แก้ตามผล ทำครบแล้วทั้งสองรอบ ไม่มีคำสั่งค้าง

## 2. Completed And Verified Work

ผู้ใช้เป็นคน commit เอง (`cd5f99e`, `5d35a07`, `65df9bf`):

- `mobile/` (ใหม่): แอป Flutter เฉพาะ Android มีหน้าสายเข้าและหน้าคุย และ `lib/dev_caller.dart` สำหรับเครื่องที่เล่นเป็นคนโทร
- `backend/`: รับมือ webhook ที่มาช้า ซ้ำ หรือสลับลำดับ, คนโทรต่อกลับ, จำกัดเวลาปิดห้อง และ `devcall` ใช้ได้เฉพาะ `APP_ENV=development`
- อัปเดต `AGENTS.md`, `README.md`, `TODO.md`, `docs/ARCHITECTURE.md` และ README ของ `backend/` กับ `mobile/`

Test Results (รันใน session นี้กับโค้ดชุดสุดท้ายก่อน commit ไม่ได้รันซ้ำตอนเขียน handoff):

- `mobile`: `dart format`, `flutter analyze` ผ่าน และ `flutter test` ผ่าน 50/50
- `backend`: `gofmt -l .`, `go vet`, `go test ./...` และ `go test -tags integration -count=1 ./integration/` กับ LiveKit ในเครื่อง ผ่าน
- Race detector บน `./internal/...` ใน container `golang:1.27`: ผ่าน
- Debug APK build ได้ และ Gradle ปฏิเสธ release (ตรวจด้วย `assembleRelease --dry-run`)

บน emulator กับคนโทรจำลอง **ทดสอบก่อนแก้รอบสองเท่านั้น**: รับสาย ปิดไมค์ วางสาย ไม่อนุญาตไมค์ คนโทรหลุด และ API ล่มกลางสาย ผ่าน

## 3. Pending Work

ดู Phase 2 ใน `TODO.md` เกณฑ์ที่ยังไม่ผ่านคือคุยกันด้วยโทรศัพท์จริงสองเครื่อง วิธีทำอยู่ใน `mobile/README.md` ไม่มี container ของโปรเจกต์ค้างอยู่

## 4. Verified Decisions

- Flutter 3.50.3 อยู่ที่ `C:\Users\title\develop\flutter` ไม่ได้อยู่ใน PATH ส่วน Android SDK อยู่ที่ `%LOCALAPPDATA%\Android\Sdk` ตัว build โหลด NDK 28.2 และ Platform 36 เพิ่มเองด้วย license ที่มีอยู่แล้ว
- `kotlin.incremental=false` จำเป็น เพราะ pub cache อยู่ `C:` แต่โปรเจกต์อยู่ `D:`
- คำสั่งเสียงทั้งหมดต้องผ่าน `SafeAudioRoom` ซึ่งทำงานทีละอย่าง ห้ามเรียก `LiveKitEngine` ตรง
- ปิดไมค์ด้วย `stopOnMute: false` เพราะการเปิดไมค์ใหม่ตอนเลิกปิดช้าและแข่งกับการวางสาย
- `disableLogging()` จำเป็น เพราะ LiveKit SDK เขียน URL ที่มี token ลง log ได้
- LiveKit v1.14.1 ส่ง `participant_left` (`DUPLICATE_IDENTITY`) ก่อน `participant_joined` เมื่อคนโทรต่อกลับ วัดจริง 3/3

ยังเป็นข้อเสนอ: เวลารอรับสาย 45 วินาที และลบข้อมูลสายภายใน 1 ชั่วโมงหลังจบสาย

## 5. Known Failures And Limits

- แอปเวอร์ชันหลังแก้รอบสองยังไม่เคยรันบน emulator หรือโทรศัพท์ เปิด emulator สองครั้งแล้วตัวเฝ้าปิดเพราะ RAM ว่างต่ำกว่า 600 MB
- การหยุดไมค์เมื่อวางสายระหว่างเริ่มส่งเสียง ใช้คำสั่งภายในของ SDK (`stopLocalRecording` ผ่าน channel `livekit_client`) ยังไม่ยืนยันบนอุปกรณ์ และต้องตรวจซ้ำเมื่ออัปเดต `livekit_client`
- เครื่องแรกที่เน็ตหลุดแล้วกลับมา อาจแย่งสายคืนจากเครื่องที่สอง ต้องผูกสายกับอุปกรณ์เดียวก่อนใช้จริง
- ส่วนที่แก้รอบสอง (`65df9bf`) ยังไม่มีผู้ตรวจอิสระดูซ้ำ
- แอปรับสายได้เฉพาะตอนเปิดค้างไว้ มีแค่สั่น ไม่มีเสียงเรียกเข้า และยังไม่ทดสอบเสียงพูดจริง
- Build แบบ profile ยังทำได้ และ APK มี `DEV_USER_TOKEN` อยู่ข้างใน ห้ามแจก
- ปัญหาค้างจาก Phase 0 และ 1 (CRITICAL ซ้ำมาไม่ทัน 0/20, เวลาตอบ p95 16.4 วินาที, ป้ายกำกับ 170 สายยังไม่มีคนตรวจ, Twilio/AIS/True/กฎหมาย) ยังเหมือน brief ก่อนหน้า ดู `TODO.md` และ `docs/EXTERNAL_QUESTIONS.md`

## 6. Resume Boundary

Next Authorized Action: รอคำสั่งใหม่ แนะนำให้ผู้ใช้ลองคุยด้วยโทรศัพท์ Android สองเครื่อง แล้วตรวจไฟไมค์เมื่อวางสายระหว่างกำลังเข้าห้อง และการรับสายเดียวกันจากสองเครื่อง

Required Approval (ตาม `CLAUDE.md` และ `AGENTS.md`): การใช้ subagent รอบใหม่รวมถึงผู้ตรวจอิสระ, ชุดคำขอใหม่ไป 9router รวมถึง `test` 467 คำขอ, บริการเสียเงินและการโทรจริง, dependency หลักใหม่ และ git commit/push
