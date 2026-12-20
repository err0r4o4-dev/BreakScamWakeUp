# SESSION HANDOFF BRIEF

Handoff ID: HND-20261220-160121
Timestamp: 2026-12-20 16:01:21 +07:00
Branch/Workspace: `feature/add-phase-2` ที่ `be297ea` (นำ origin อยู่ 1 commit ยังไม่ push), `d:\!Project\BreakScamWakeUp` ก่อนเขียนไฟล์นี้ไม่มีงานค้าง commit

Brief ก่อนหน้า `HND-20261220-073427` เป็นประวัติแล้ว ดูได้ด้วย `git show be297ea:SESSION_HANDOFF.md`

## 1. Objective And Authorization

Active Task ID: none assigned. Phase 3 (วิเคราะห์สด) ใน `docs/PLANS.md` โค้ดเสร็จ แต่ยังไม่ปิด phase และ Phase 0–2 ยังมีงานค้าง

Authorized scope: ผู้ใช้สั่งทำ Phase 3 โดยข้ามการทดสอบ Phase 2 ด้วยโทรศัพท์จริง ทำครบแล้ว ต่อมาผู้ใช้สั่งข้าม Deepgram, โมเดลจริง และโทรศัพท์จริงไปก่อน ผมเสนอ Phase 4 และอธิบายแล้วว่าคืออะไร **ผู้ใช้ยังไม่ได้สั่งให้เริ่ม**

## 2. Completed And Verified Work

Changed Files: ทั้งหมดอยู่ใน `be297ea` ซึ่งไม่ได้ commit โดย Claude ส่วนหลัก:

- `backend/internal/risk/`: risk policy; `backend/internal/calls/analysis.go`: เริ่ม หยุด token และตรวจว่า worker ยังอยู่
- `ai-worker/worker/`: ถอดเสียงแยกฝั่ง เรียกโมเดล และรายงานสถานะ
- `mobile/lib/src/analysis_view.dart`, `call_controller.dart`, `MainActivity.kt`: การ์ดวิเคราะห์ แถบเตือน และการสั่น

Test Results (รันใน session นี้ก่อน commit ไม่ได้รันซ้ำตอนเขียน handoff และไม่ได้เก็บไฟล์ผล):

- `backend`: `gofmt`, `go vet`, `go test ./...` และ integration เดิมผ่าน
- `ai-worker`: `unittest discover -s tests -t .` ผ่าน 25; `integration.test_call` ผ่าน 2 กับ LiveKit และ API จริง แต่ใช้ตัวถอดเสียงและโมเดลปลอม; benchmark ผ่าน 28
- `mobile`: `dart format`, `flutter analyze` ผ่าน และ `flutter test` ผ่าน 69
- Kotlin: `:app:compileDebugKotlin` ผ่าน ยังไม่ได้ build APK หรือรันบนอุปกรณ์
- ลิงก์เอกสารและการอ่าน `docs/openapi.yaml` ผ่าน

เทสต์ครบวงจรยืนยันว่า ระดับความเสี่ยงขึ้นระหว่างคุย, กดหยุดแล้ว worker ออกจากห้อง, สายไม่หลุดเมื่อตัวถอดเสียง โมเดล หรือ worker ล่ม และไม่พบคำพูดหรือ token ใน log ของ API, worker และ LiveKit

## 3. Pending Work

ดู Phase 2 และ 3 ใน `TODO.md` เกณฑ์ที่ยังไม่ผ่านคือการทดสอบกับ Deepgram, โมเดลจริง, โทรศัพท์จริง และการตรวจอิสระ

## 4. Verified Decisions

- Token ของ worker สุ่มใหม่ทุกครั้งที่เริ่มวิเคราะห์ และส่งผ่าน metadata ของ LiveKit dispatch จึงไม่มี `WORKER_TOKEN` ใน environment
- STT ใช้ `max_retry=0` แล้วลองใหม่เอง เพราะการลองซ้ำของ SDK จะทำให้แอปแสดงว่ายังฟังอยู่ทั้งที่ไม่ได้ฟัง
- Worker รันด้วย `python -m worker.main` ไม่ใช่ CLI ของ LiveKit เพราะโหมด `dev` เปิด log ระดับ DEBUG
- Worker ใช้ prompt ใน `ai-worker/benchmark/prompts/` ตรง ๆ และมีเทสต์คุมให้ตรงกับ benchmark
- ใช้ Python 3.12 ผ่าน `uv` และ `livekit-agents` 1.9.6
- `flutter` ไม่อยู่ใน PATH ใช้ `C:\Users\title\develop\flutter\bin`
- `gradle.properties` ตั้ง `-Xmx8G` ตอน compile Kotlin รอบนี้ลดด้วย `-Dorg.gradle.jvmargs=-Xmx1536m` เพราะ RAM น้อย

ผมเลือกเองและผู้ใช้ยังไม่ยืนยัน: เริ่มวิเคราะห์เมื่อผู้ใช้กดเท่านั้น, ระดับไม่ลดลงหลังถึง HIGH, เตือนซ้ำเมื่อระดับสูงขึ้นเท่านั้น และแอปถาม API ทุก 1 วินาทีแทน WebSocket

ข้อเสนอ Phase 4 ที่ยังไม่ได้รับคำตอบ: ทดลองวิธีแยกสายก่อน (แนะนำย้ายผู้ใช้ไปห้องใหม่) แล้วบันทึกเป็น ADR, ใช้ญาติจำลอง และปิดการโทรหาญาติอัตโนมัติเป็นค่าเริ่มต้น

## 5. Known Failures And Limits

- โมเดลอย่างเดียวเคยวัด p95 ได้ 16.4 วินาที เป้าทั้งระบบคือ 6 วินาที
- ยังไม่ได้ส่งคำขอไป Deepgram หรือ 9router เลยใน session นี้ และไม่พบ `DEEPGRAM_API_KEY` ใน environment
- Token ของ worker และการหยุดวิเคราะห์ยังไม่มีผู้ตรวจอิสระดู ซึ่ง `CLAUDE.md` ของผู้ใช้กำหนดให้ตรวจ ส่วนไมโครโฟนเบื้องหลังของ Phase 2 ก็ยังค้างอยู่
- การสั่นตอนปิดหน้าจอยังไม่ได้ทดสอบบนอุปกรณ์
- CRITICAL ยังเป็นแถบเตือน ไม่ใช่เต็มจอ ยังไม่มีเสียงแจ้งต้นสายและระบบความยินยอม จึงห้ามใช้กับสายจริง
- เทสต์ worker เคยไม่ผ่านเป็นบางครั้งเพราะ timeout ในเทสต์สั้นไป แก้แล้ว และผ่านทั้ง 6 ชุดที่รันพร้อมกัน
- เทสต์ครบวงจรทั้งสองชุดใช้ port 8080 จึงรันพร้อมกันหรือพร้อม `cmd/api` ไม่ได้
- LiveKit ของโปรเจกต์ปิดแล้ว container `refline-*` ที่รันอยู่เป็นของโปรเจกต์อื่น ห้ามแตะ
- ข้อจำกัดของ Phase 0–2 ใน brief ก่อนหน้ายังเหมือนเดิม

## 6. Resume Boundary

Next Authorized Action: รอคำสั่งใหม่ คำถามที่ค้างคือให้เริ่ม Phase 4 ตามข้อเสนอในหัวข้อ 4 หรือไม่

Required Approval (ตาม `CLAUDE.md` และ `AGENTS.md`): การใช้ subagent รวมถึงผู้ตรวจอิสระ, คำขอไป Deepgram และ 9router, บริการเสียเงินและการโทรจริง, dependency หลักใหม่ และ git commit/push
