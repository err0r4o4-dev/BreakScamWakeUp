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

## เทคโนโลยี

| ส่วน | เทคโนโลยี | สถานะ |
|---|---|---|
| Mobile | Flutter | ยืนยันแล้ว |
| Backend | Go | ยืนยันแล้ว |
| คุมสาย | LiveKit | ยืนยันแล้ว |
| เบอร์และ SIP Trunk | Twilio | ยืนยันเส้นทางแล้ว รอทดสอบ |
| AI worker | Python + LiveKit Agents | ยืนยันแล้ว |
| ถอดเสียง | Deepgram Nova-3 | ยืนยันเป็นตัวเริ่มต้น รอทดสอบเสียงไทย |
| วิเคราะห์ | combo `LLM-Model` ผ่าน 9router | ยืนยันเป็นตัวเริ่มต้นสำหรับพัฒนา ยังไม่เลือกผู้ให้บริการสำหรับใช้จริง |
| ฐานข้อมูล | PostgreSQL 18 | ใช้ในการพัฒนาแล้ว เก็บบัญชี, session และคนที่ไว้ใจ |
| Cache | Redis | ใช้จำกัดจำนวนคำขอในการพัฒนาแล้ว ยังไม่ยืนยันสำหรับใช้จริง |
| OTP ทาง SMS | Twilio Verify | เลื่อนไว้ ใช้แบบจำลองไปก่อน |

## วิธีรันโปรเจกต์

รันด้วยวิธีนี้วิธีเดียว คำสั่งใช้ได้เหมือนกันใน PowerShell, CMD, Git Bash, macOS และ Linux

ต้องมี Docker, Flutter 3.50.3, JDK 17, Android SDK และ emulator หรือโทรศัพท์ที่เชื่อมด้วย USB ถ้าจะใช้ AI worker ต้องมี [uv](https://docs.astral.sh/uv/) ด้วย บน Windows ให้ใช้ Docker Desktop ในโหมด Linux containers

### 1. เตรียม `.env` (ครั้งแรกเท่านั้น)

คัดลอก `.env.example` เป็น `.env` ที่โฟลเดอร์หลัก (git ignore แล้ว) แล้วใส่ค่าเหล่านี้:

| ตัวแปร | ค่า |
|---|---|
| `LIVEKIT_API_KEY` | ใช้ `devkey` ตามตัวอย่างได้ |
| `LIVEKIT_API_SECRET`, `DEV_USER_TOKEN`, `JWT_SECRET` | สุ่มคนละค่า |
| `POSTGRES_PASSWORD`, `REDIS_PASSWORD` | สุ่มคนละค่า |
| `PHONE_ENC_KEY`, `PHONE_HASH_KEY` | สุ่มคนละค่า |
| `DATABASE_URL` | `postgres://breakscam:<POSTGRES_PASSWORD>@postgres:5432/breakscam?sslmode=disable` |
| `REDIS_URL` | `redis://:<REDIS_PASSWORD>@redis:6379/0` |
| `DEV_LOGIN_PHONE` | เบอร์สมมติสำหรับเข้าสู่ระบบ ขึ้นต้นด้วย `+66` ห้ามใช้เบอร์ของคนจริง |
| `DEV_OTP_CODE` | ตัวเลขสมมติ 6 หลัก |

แทน `<POSTGRES_PASSWORD>` และ `<REDIS_PASSWORD>` ด้วยค่าจริง ค่าที่ต้องสุ่มให้รันคำสั่งนี้ใหม่ทุกตัว:

```text
docker run --rm alpine:3.23 sh -c "head -c 32 /dev/urandom | od -An -tx1 | tr -d ' \n'; echo"
```

ตัวแปรอื่นอยู่ใน [backend/README.md](backend/README.md) และ [ai-worker/README.md](ai-worker/README.md)

### 2. เปิดระบบ

รันจากโฟลเดอร์หลัก:

```text
docker compose up --build -d
```

คำสั่งนี้เปิด PostgreSQL, Redis, LiveKit และ backend พร้อมรัน migration ให้ ใช้คำสั่งเดิมซ้ำเมื่อแก้โค้ด backend หรือ `.env` ตรวจสถานะด้วย `docker compose ps` ซึ่ง `backend` ต้องขึ้น `healthy`

### 3. เปิดแอป

```text
cd mobile
adb reverse tcp:8080 tcp:8080
adb reverse tcp:7880 tcp:7880
adb reverse tcp:7881 tcp:7881
flutter run --dart-define=API_URL=http://127.0.0.1:8080
```

เข้าสู่ระบบด้วย `DEV_LOGIN_PHONE` และ `DEV_OTP_CODE` วิธีทดสอบสายเข้าและญาติจำลองด้วยหลายเครื่องอยู่ใน [mobile/README.md](mobile/README.md)

### 4. เปิด AI worker (เมื่อต้องการทดสอบการวิเคราะห์)

ใส่ `DEEPGRAM_API_KEY` และ `NINEROUTER_API_KEY` ใน `.env` แล้วรันจากโฟลเดอร์หลักในหน้าต่างใหม่:

```text
cd ai-worker
uv run --env-file ../.env python -m worker.main
```

เมื่อกดเริ่มวิเคราะห์ในแอป จะใช้เครดิต Deepgram และโควตา 9router จึงให้ใช้บทพูดที่แต่งขึ้นเท่านั้น

### หยุดระบบ

หยุดแอปและ worker ด้วย `Ctrl+C` แล้วรันจากโฟลเดอร์หลัก:

```text
docker compose down
```

ข้อมูลใน PostgreSQL จะยังอยู่ จึงต้องใช้ `POSTGRES_PASSWORD`, `PHONE_ENC_KEY` และ `PHONE_HASH_KEY` ค่าเดิมในครั้งต่อไป

## วิธีทดสอบ

เทสต์ชุดนี้ไม่ต้องเปิดระบบ และไม่ใช้เครดิตหรือโควตา แต่ละชุดเริ่มจากโฟลเดอร์หลัก

Backend:

```text
cd backend
go vet ./...
go test ./...
```

แอป:

```text
cd mobile
flutter analyze
flutter test
```

AI worker:

```text
cd ai-worker
uv run python -m unittest discover -s tests -t .
```

Integration test ต้องใช้ LiveKit ดูวิธีใน [backend/README.md](backend/README.md#integration-test)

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
| [backend/README.md](backend/README.md) | ตัวแปร, เอกสาร API และการทดสอบ backend |
| [ai-worker/README.md](ai-worker/README.md) | ตัวแปรและการทดสอบ AI worker |
| [mobile/README.md](mobile/README.md) | การทดสอบแอปและการจำลองสายด้วยหลายเครื่อง |
| [infra/vm/README.md](infra/vm/README.md) | วิธี deploy บน VM ของทีมพัฒนา |
| [TODO.md](TODO.md) | งานปัจจุบัน |

