# SESSION HANDOFF BRIEF

Handoff ID: HND-20261220-073427
Timestamp: 2026-12-20 07:34:27 +07:00
Branch/Workspace: `feature/add-phase-2` ที่ `84d7aba` (นำ origin อยู่ 1 commit ยังไม่ push), `d:\!Project\BreakScamWakeUp` ก่อนเขียนไฟล์นี้ไม่มีงานค้าง commit

Brief ก่อนหน้า `HND-20261220-063254` เป็นประวัติแล้ว ดูได้ด้วย `git show 84d7aba:SESSION_HANDOFF.md`

## 1. Objective And Authorization

Active Task ID: none assigned. Phase 2 (สายคุยสองทางผ่านแอป) ใน `docs/PLANS.md` โดย Phase 0 และ 1 ยังมีงานค้าง

Authorized scope: ผู้ใช้สั่งทำ Phase 2 ต่อ และสั่งเพิ่ม foreground service ทำครบแล้ว ไม่มีคำสั่งค้าง ผู้ใช้ปฏิเสธการใช้ `independent-reviewer` กับงานรอบนี้

## 2. Completed And Verified Work

ผู้ใช้เป็นคน commit เอง (`84d7aba`) ทั้งหมดอยู่ใน `mobile/`, `TODO.md` และ `SESSION_HANDOFF.md`:

- `call_controller.dart`: สายที่จบไประหว่างสัญญาณหลุด แสดงว่าจบทันทีที่ถาม API ได้ เดิมค้างที่ "กำลังเชื่อมต่อใหม่"
- `CallService.kt`, `background_call.dart`, `MainActivity.kt`, `AndroidManifest.xml`: foreground service แบบ microphone พร้อมการแจ้งเตือน และปุ่มย้อนกลับพับแอปแทนการปิด

Test Results (รันใน session นี้กับโค้ดชุดสุดท้ายก่อน commit ไม่ได้รันซ้ำตอนเขียน handoff):

- `mobile`: `dart format`, `flutter analyze` ผ่าน และ `flutter test` ผ่าน 58/58
- `backend` ไม่ได้แก้และไม่ได้รันเทสต์ ผลล่าสุดอยู่ใน brief ก่อนหน้า

บน emulator Android 17 กับคนโทรจำลอง ผ่าน:

- ก่อนเพิ่ม service: ปฏิเสธ, ปิดและเปิดไมค์, วางสายระหว่างเข้าห้อง 22 จังหวะ, รับซ้ำจากอีกเครื่อง (จำลอง) แล้วดึงกลับ, แอปถูกปิดกลางสาย และสัญญาณหลุด 6 กับ 20 วินาที
- หลังเพิ่ม service: กลับหน้าหลัก, ปิดหน้าจอ 15 วินาที, ย้อนกลับ, สัญญาณหลุด 6 วินาทีขณะอยู่เบื้องหลัง, แตะการแจ้งเตือน, คนโทรวาง, วางสายเร็ว 8 จังหวะ, ไม่อนุญาตการแจ้งเตือน และปัดแอปทิ้ง

## 3. Pending Work

ดู Phase 2 ใน `TODO.md` เกณฑ์ที่ยังไม่ผ่านคือคุยกันด้วยโทรศัพท์จริงสองเครื่อง วิธีทำอยู่ใน `mobile/README.md` ไม่มี container หรือ port ของโปรเจกต์ค้างอยู่

## 4. Verified Decisions

- Service ผูกกับสาย ไม่ใช่ห้อง เริ่มเมื่อรับสายและไม่เริ่มใหม่ตอน rejoin เพราะ Android ไม่ให้เริ่มจากเบื้องหลัง
- ใช้ `startService` ไม่ใช่ `startForegroundService` เพราะแบบหลังทำให้แอปล่มได้ถ้าหยุดก่อน service ทำงาน
- บน emulator Android 17 ปุ่มย้อนกลับไม่ผ่าน `popSystemNavigator` จึงลงทะเบียน `OnBackInvokedCallback` เองตั้งแต่ Android 13 ส่วน `popSystemNavigator` เตรียมไว้สำหรับรุ่นเก่า ยังไม่ได้ทดสอบ
- จบสายเมื่อ backend ไม่มีสายแล้ว เฉพาะตอนสัญญาณหลุด เพราะ API ที่ restart จะลืมสายทั้งที่เสียงยังคุยได้
- Flutter 3.50.3 อยู่ที่ `C:\Users\title\develop\flutter` ไม่ได้อยู่ใน PATH ส่วน Android SDK อยู่ที่ `%LOCALAPPDATA%\Android\Sdk`
- `kotlin.incremental=false` จำเป็น เพราะ pub cache อยู่ `C:` แต่โปรเจกต์อยู่ `D:`
- คำสั่งเสียงต้องผ่าน `SafeAudioRoom` ห้ามเรียก `LiveKitEngine` ตรง และปิดไมค์ด้วย `stopOnMute: false`
- `disableLogging()` จำเป็น เพราะ LiveKit SDK เขียน URL ที่มี token ลง log ได้

ยังเป็นข้อเสนอ: เวลารอรับสาย 45 วินาที และลบข้อมูลสายภายใน 1 ชั่วโมงหลังจบสาย

## 5. Known Failures And Limits

- ยังไม่เคยรันบนโทรศัพท์จริง ไม่เคยทดสอบเสียงพูดจริง, Android รุ่นเก่า, ปิดหน้าจอนานหลายนาที หรือโหมดประหยัดแบตของแต่ละยี่ห้อ
- สิทธิ์ไมโครโฟนเบื้องหลังและส่วนที่แก้ใน `65df9bf` กับ `84d7aba` ยังไม่มีผู้ตรวจอิสระดู
- ปัดแอปทิ้งกลางสาย ไมค์หยุด แต่สายยังค้างจนคนโทรวาง หรือผู้ใช้เปิดแอปมาวางเอง
- `stopLocalRecording` เป็นคำสั่งภายในของ SDK บน emulator ไมค์ดับทุกครั้ง แต่ต้องตรวจซ้ำบนเครื่องจริงและเมื่ออัปเดต `livekit_client`
- เครื่องแรกที่เน็ตหลุดแล้วกลับมาอาจแย่งสายคืน ต้องผูกสายกับอุปกรณ์เดียวก่อนใช้จริง
- แอปรับสายได้เฉพาะตอนเปิดค้างไว้ และมีแค่สั่น
- Build แบบ profile ยังทำได้ และ APK มี `DEV_USER_TOKEN` อยู่ข้างใน ห้ามแจก
- Emulator พร้อม Docker และ IDE เคยทำให้ RAM เหลือราว 500 MB แล้ว Claude Code ปิดตัว (ยังไม่ยืนยันสาเหตุ) ตรวจ RAM ก่อนเปิด และ build ให้เสร็จก่อน
- ปัญหาค้างจาก Phase 0 และ 1 (CRITICAL ซ้ำมาไม่ทัน 0/20, เวลาตอบ p95 16.4 วินาที, ป้ายกำกับ 170 สายยังไม่มีคนตรวจ, Twilio/AIS/True/กฎหมาย) ยังเหมือนเดิม ดู `TODO.md` และ `docs/EXTERNAL_QUESTIONS.md`

## 6. Resume Boundary

Next Authorized Action: รอคำสั่งใหม่ แนะนำให้ทดสอบด้วยโทรศัพท์ Android จริงสองเครื่อง: ได้ยินกันชัด, ปิดหน้าจอคุยต่อ 5–10 นาที และไฟไมค์ดับเมื่อวางสาย รวมถึงตอนวางระหว่างเข้าสาย

Required Approval (ตาม `CLAUDE.md` และ `AGENTS.md`): การใช้ subagent รวมถึงผู้ตรวจอิสระ, ชุดคำขอใหม่ไป 9router รวมถึง `test` 467 คำขอ, บริการเสียเงินและการโทรจริง, dependency หลักใหม่ และ git commit/push
