# SESSION HANDOFF BRIEF: ตรวจงาน P-F และเตรียมทดสอบสายผ่าน LiveKit บน VM

Handoff ID: HND-20261228-222208
Timestamp: 2026-12-28 22:22:08 +07:00
Branch/Workspace: `develop` ที่ `0ddf149` (ตรงกับ `origin/develop` ที่ fetch ล่าสุด), `d:\!Project\BreakScamWakeUp`, ก่อนเขียนไฟล์นี้ไม่มีงานค้าง

Brief ก่อนหน้า `HND-20261220-211624` เป็นประวัติแล้ว ดูได้ด้วย `git show 3fc2a05:SESSION_HANDOFF.md`

## 1. Objective And Authorization

Active Task ID: งาน P-F ใน `docs/tasks/P-F-Todo.md` (Phase 5) และการเปิด LiveKit บน VM ซึ่งยังไม่มี task ID

Authorized scope:

- ทำแล้วตามคำสั่ง: ตรวจงาน P-F, เขียนงานแก้ไขให้ cherlyn5, ตรวจว่าหน้าจอครบไหม และเข้า VM ผ่าน SSH เพื่อตรวจ
- ผู้ใช้ขอดูแนวทาง "ทาง ข" (เปิด LiveKit ออกอินเทอร์เน็ต) และได้รับแผนแล้ว **ยังไม่อนุมัติให้ลงมือ**
- ผู้ใช้อยากเปิดแอปบน emulator กับ API บน server แต่สั่งให้คุยเรื่องสายทดสอบก่อน

## 2. Completed And Verified Work

Changed Files:

- `docs/tasks/P-F-Todo.md`: ลบ PF9 ถึง PF13 เพิ่ม PF16 (แก้บั๊ก) และ PF17 (เทสต์และเมนู dev) อยู่ใน commit `87813a9` ของผู้ใช้แล้ว
- `SESSION_HANDOFF.md`: ไฟล์นี้ ยังไม่ commit

Test Results (รันใน session นี้ที่ `c2007c8` ไม่ได้รันซ้ำที่ HEAD ปัจจุบัน):

- ใน `mobile/`: `dart format --output=none --set-exit-if-changed lib test` ผ่าน, `flutter analyze` ไม่มีปัญหา, `flutter test` ผ่าน 189 เทสต์
- เทสต์ชั่วคราวนอก repo ยืนยันบั๊กทุกข้อใน PF16 (ยกเว้นข้อปุ่มย้อนกลับบนจอ ซึ่งมาจากการเทียบแบบ) และไม่พบการล้นที่ 320 px ตัวอักษร 200%
- ไม่ได้รัน: backend, worker, benchmark, integration test และการทดสอบสาย

## 3. Pending Work

- งาน P-F: PF16, PF17, PF7, PF8 และ PF15 ตาม `docs/tasks/P-F-Todo.md` ผู้รับ cherlyn5
- งาน F: `origin/fix/bug-fix` (punnanant) มีหน้าเข้าสู่ระบบ ฟอนต์ โลโก้ และ token `outline` ตอนตรวจยังไม่มี PR ลอง merge แบบไม่เขียนไฟล์แล้วไม่ชนกัน ยังไม่ได้รีวิวหรือรันเทสต์
- หน้า A1, A2, A4 ถึง A6, D5, E3, E5, F1 และหน้าย่อยของ E4 เปิดได้จาก `mobile/lib/dev_screens.dart` เท่านั้น มีเพียง D5 ที่มีงานต่อเข้าแอป (`docs/tasks/I-Todo.md`) ที่เหลือยังไม่มีเจ้าของงาน
- `TODO.md` บรรทัดงาน P-F ยังเขียนว่าหน้า E3, E4 และ E5 ยังไม่ได้ทำ ซึ่งไม่ตรงแล้ว ผู้ใช้ยังไม่ได้ตอบว่าให้แก้ไหม
- งานค้างของ Phase 4 ดู `TODO.md`

## 4. Verified Decisions

ยังไม่มีข้อสรุปเรื่องวิธีทดสอบสาย ข้อเท็จจริงที่ตรวจแล้ว:

- API บน server ตอบ `/healthz` และ `/readyz` เป็น 200 (เจอ 502 หนึ่งครั้งก่อนหน้า) แต่แอปยังคุยสายไม่ได้ เพราะ LiveKit บน VM ไม่เปิด port และตั้ง `node_ip: 127.0.0.1`
- VM เป็น VirtualBox แบบ NAT บนเครื่องอื่นในบ้าน เข้าด้วย `ssh thirawat-vm` จาก PowerShell ผ่าน Tailscale (SSH ของ Git Bash อ่าน config ไม่ได้เพราะมี BOM) `cloudflared` เป็น container แบบ host network
- เน็ตบ้านน่าจะไม่ติด CGNAT ดูจาก tracert ยังไม่ได้ลองเปิด port จริง
- `deploy.sh` ใช้ `--no-recreate livekit` ค่าใหม่ของ LiveKit จึงต้องสร้าง container ใหม่ด้วยมือ
- server ใช้ PostgreSQL ดังนั้น `devcall` ต้องระบุ `-user <uuid>`

แผนทาง ข ที่เสนอ:

1. แก้ `infra/vm/compose.yaml` และ `infra/vm/README.md`: สัญญาณที่ `127.0.0.1:8301`, เสียง TCP 7881 กับ UDP 7882 และตัวแปร `LIVEKIT_NODE_IP`
2. Router และ VirtualBox Port Forwarding ส่งเฉพาะสอง port เสียง ห้ามเปิด port 22
3. Cloudflare Tunnel เพิ่ม hostname ของ LiveKit และบล็อก `/twirp`
4. ผู้ใช้ตั้ง `LIVEKIT_NODE_IP` และ `LIVEKIT_PUBLIC_URL` ใน `.env` บน VM เอง
5. ทดสอบจากเน็ตนอกบ้าน

ลำดับที่แนะนำ: ทดสอบสายจากคอมผู้ใช้ผ่าน SSH tunnel ก่อน (ยังไม่เคยลอง), merge `fix/bug-fix` แล้วจึงทำทาง ข

## 5. Known Failures And Limits

- แอปจริงขึ้นจอว่างเมื่อรันโดยไม่ส่ง `DEV_USER_TOKEN` (ยืนยันจาก logcat)
- ในคอมผู้ใช้ port 8080 ถูก `jobjumweb_application-fakeoidc-1` ใช้อยู่ จึงเปิด backend ในเครื่องไม่ได้ container นี้เป็นของโปรเจกต์อื่น
- `flutter` อยู่ที่ `$HOME\develop\flutter\bin` และ `adb` อยู่ใน Android SDK `platform-tools` ทั้งคู่ไม่อยู่ใน PATH
- ยังไม่รู้กฎ firewall บน VM (ต้องใช้รหัส sudo) และไม่รู้ค่าใน `.env` ทั้งสองที่ เพราะไม่ได้อ่าน
- ทุกคนที่ใช้ `DEV_USER_TOKEN` ของ server เป็นผู้ใช้คนเดียวกัน
- PR #33 merge โดยไม่มีรีวิว
- ใช้ได้เฉพาะข้อมูลและสายจำลอง ไม่ได้เรียก Deepgram หรือ 9router ใน session นี้

## 6. Resume Boundary

Next Authorized Action: รอคำสั่งใหม่ คำถามที่ค้างคือให้เริ่มขั้นที่ 1 ของทาง ข ในเครื่อง (ยังไม่ commit และไม่แตะ VM) หรือไม่

Required Approval: แก้หรือ restart อะไรบน VM, เปิด port หรือแก้ Cloudflare, หยุด container ของโปรเจกต์อื่น, git commit และ push, ใช้ subagent, เรียก Deepgram หรือ 9router และบริการเสียเงิน การเปิด LiveKit ออกภายนอกต้องมีผู้ตรวจอิสระก่อนใช้
