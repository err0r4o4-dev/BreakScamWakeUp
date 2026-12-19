# SESSION HANDOFF BRIEF

Handoff ID: HND-20261220-013656
Timestamp: 2026-12-20 01:36:56 +07:00
Branch/Workspace: `feature/add-phase-2` at `8bffc12`, `d:\!Project\BreakScamWakeUp` (working tree สะอาดก่อนเขียนไฟล์นี้)

Brief ก่อนหน้า `HND-20261220-001405` เป็นประวัติแล้ว ดูได้ด้วย `git show 8bffc12:SESSION_HANDOFF.md`

## 1. Objective And Authorization

Active Task ID: none assigned. Phase 1 (Detection Benchmark) ใน `docs/PLANS.md` โดย Phase 0 ยังมีงานค้าง

Authorized scope: ผู้ใช้อนุมัติส่งบทสนทนาจำลอง split `dev` ไป `LLM-Model` ผ่าน 9router **รวมไม่เกิน 155 คำขอ** ครั้งเดียว ไม่รวม split `test` หรือการรัน prompt ใหม่

## 2. Completed And Verified Work

Changed Files (ผู้ใช้ commit แล้วทั้งหมด):

- `ai-worker/benchmark/`: ชุดข้อมูล 100 สาย, `evaluate.py`, `predict.py`, `prompts/v1.md`, tests, `README.md`
- `docs/adr/0004-do-not-keep-call-history.md` และเอกสารกับ `docs/openapi.yaml` ที่แก้ตาม
- `docs/DESIGN_SYSTEM.md` ตาม Figma, `docs/design/figma/` (ภาพ export), `docs/design/assets/` (โลโก้)
- Canvas หน้าจอ A, C, D, F: https://claude.ai/artifact/JyHrWwD1BTzbqDEs9d2f5p version `1797705276-0708` ส่วนตัวของผู้ใช้

Test Results (รันใน session นี้ ไม่ได้รันซ้ำตอนเขียน handoff):

- `python -m unittest` ใน `ai-worker/benchmark`: ผ่าน 27/27 หลังเขียน `predict.py` และ `python -m unittest test_benchmark` ผ่าน 14/14 หลังแก้ `openapi.yaml`
- `openapi.yaml`: parse ได้ `$ref` ครบ ไม่มี schema ค้าง 49 operations ยังไม่ผ่าน validator เต็มรูปแบบ
- ลิงก์เอกสาร: ครบ ยกเว้น `logo-draft.svg` ที่ยังไม่ถูกสร้างตอนตรวจ ตอนนี้ไฟล์มีแล้ว
- หน้าจอ 78 ภาพ: ไม่มีเนื้อหาล้นใน headless Edge และคู่สีข้อความที่ตรวจผ่าน WCAG AA

## 3. Pending Work

ดู `TODO.md` สำหรับรายการทั้งหมด งานที่ค้างกลางทาง:

- ชุด `dev` ได้คำตอบ 38/155 แถว ณ เวลาที่บันทึก ใน `ai-worker/benchmark/runs/dev-v1.jsonl` (ไม่ถูก commit) ทุกแถว `ok` และ gateway แจ้ง `servedModel` เป็น `gemini-4-hydrogen`
- Process เบื้องหลังของ session เดิมอาจยังส่งต่ออยู่ หรืออาจหยุดเมื่อปิด session
- เมื่อครบแล้วให้คะแนนด้วย `evaluate.py` และรายงานผู้ใช้

## 4. Verified Decisions

ผู้ใช้ตัดสินใจใน session นี้:

- ไม่เก็บประวัติสาย และตัดหน้า B2, B3 (ADR-0004)
- ใช้สไตล์ Figma เป็นหลัก และใช้ `docs/design/assets/logo.png` เป็นโลโก้
- รับตามข้อเสนอ: Chi, LiveKit ในเครื่องแล้ว pilot ด้วย Cloud, สีขอบ Light `#7F8FA3`
- Deepgram และ combo `LLM-Model` เป็นตัวเริ่มต้นสำหรับพัฒนาเท่านั้น

ยังเป็นข้อเสนอ: ลบข้อมูลสายภายใน 1 ชั่วโมงหลังจบสาย และเก็บความเห็นการเตือนเป็นจำนวนรวมต่อวัน

## 5. Known Failures And Limits

- 5 คำขอแรกใช้ 5.7–10.2 วินาที ช้ากว่าที่เคยวัดกับ Claude Haiku 5.5 (ค่ากลาง 3.7) ยังไม่มีผลความแม่นยำ
- ยังไม่มีคนตรวจป้ายกำกับชุดข้อมูล และจำนวนสายไม่พอยืนยันเป้าหมาย PRD
- Figma MCP อ่านหรือเขียนไม่ได้ เพราะชนโควตา Starter plan ผู้ใช้ต้องแก้ไฟล์ Figma เอง
- `logo.png` มีขนาด 32×36 ส่วน `logo-draft.svg` เป็นภาพที่ agent วาดตาม รอไฟล์จริง
- Canvas ยังไม่ได้เปิดดูจริง และยังไม่ทดสอบตัวอักษร 200% จอ 320/360 หรือกับผู้สูงอายุ
- สคริปต์สร้างหน้าจอเป็นไฟล์ชั่วคราวใน `C:\Users\title\AppData\Local\Temp\claude\s\758590339169\scratchpad\` (`kit.py`, `screens.py`, `build.py`) อาจถูกลบได้ ถ้าหายให้แก้จากไฟล์ใน canvas
- เอกสารความปลอดภัยยังไม่มีผู้ตรวจอิสระ

## 6. Resume Boundary

Next Authorized Action:

1. นับแถวใน `runs/dev-v1.jsonl` สองครั้งห่างกันราว 40 วินาที ถ้ายังเพิ่ม แปลว่า process เดิมยังทำงาน **ห้ามรันซ้อน** เพราะจะเสียโควตาซ้ำและได้แถวซ้ำ
2. ถ้าหยุดแล้วและยังไม่ครบ ให้รันจาก `ai-worker/benchmark`: `python predict.py runs/dev-v1.jsonl --send <155 ลบจำนวนแถว>` สคริปต์จะทำต่อจากจุดเดิม ถ้าหยุดกลางคำขอ คำขอนั้นอาจถูกนับโควตาไปแล้วโดยไม่มีแถว ให้หักออกหนึ่งคำขอและแจ้งผู้ใช้
3. เมื่อครบ 155 แถว: `python evaluate.py runs/dev-v1.jsonl --split dev --json runs/dev-v1.result.json`
4. รายงานผล แล้วเสนอแนวทางปรับ prompt จาก `dev` เท่านั้น

ต้องมี `NINEROUTER_API_KEY` ใน environment ห้ามแสดงค่า

Required Approval: คำขอเกิน 155, split `test`, prompt เวอร์ชันใหม่, บริการเสียเงิน, โทรจริง และ git commit/push
