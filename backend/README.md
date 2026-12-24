# Backend

Go API ที่คุมสาย ตอนนี้รับเหตุการณ์จาก LiveKit, รับสาย ปฏิเสธ วางสาย, ออก token เข้าห้อง, เริ่มและหยุดวิเคราะห์ และตัดสินระดับความเสี่ยงที่แสดง ใช้สำหรับพัฒนาในเครื่องเท่านั้น

ยังไม่มี: การเข้าระบบจริง, ฐานข้อมูล, การเข้ารหัสเบอร์โทร, push, WebSocket, การแก้/พักสถานะการป้องกัน (`PATCH /v1/protection`, `/pause`, `/resume`), `/v1/line*`, `/v1/bypass-numbers*`, และการโทรหาญาติจริง (รวม `POST /v1/contacts/{contactId}/test`) หรือแบบอัตโนมัติ

## รันในเครื่อง

สำหรับการเปิด Backend ผ่าน Docker Compose ให้ดู [คู่มือที่โฟลเดอร์หลัก](../README.md#รันในเครื่องด้วย-docker-compose) ซึ่งรวม LiveKit และมีคำสั่ง `devcall` ใน container ด้วย

### รัน Go บนเครื่องโดยตรง

ต้องมี Go 1.27 และ Docker ค่าลับสร้างใหม่ใน environment ของหน้าต่างนี้ ไม่บันทึกลงไฟล์

```powershell
cd backend
$env:APP_ENV = 'development'
$env:LIVEKIT_API_KEY = 'devkey'
$env:LIVEKIT_API_SECRET = [Convert]::ToHexString([Security.Cryptography.RandomNumberGenerator]::GetBytes(24))
$env:DEV_USER_TOKEN = [Convert]::ToHexString([Security.Cryptography.RandomNumberGenerator]::GetBytes(24))
docker compose -f ../infra/compose.yaml up -d
go run ./cmd/api
```

จำลองสายเข้า: เปิดหน้าต่างใหม่ด้วย `Start-Process pwsh` จากหน้าต่างเดิมก่อนรัน API เพื่อให้ได้ค่าชุดเดียวกัน แล้วรัน `go run ./cmd/devcall` จะได้ URL และ token ของฝั่งคนโทร สายเริ่มดังเมื่อ client ใช้ token นั้นเข้าห้อง ห้ามนำ token ไปวางในเว็บภายนอก

หยุด LiveKit: `docker compose -f ../infra/compose.yaml down`

| ตัวแปร | ค่า |
|---|---|
| `LIVEKIT_URL` | URL ที่ backend ใช้ ค่าเริ่มต้น `http://127.0.0.1:7880` |
| `LIVEKIT_PUBLIC_URL` | URL ที่แอปใช้ ค่าเริ่มต้น `ws://127.0.0.1:7880` |
| `HTTP_ADDR` | ค่าเริ่มต้น `127.0.0.1:8080` ถ้าเปิดให้เครื่องอื่นเข้าถึง token และเบอร์จะวิ่งแบบไม่เข้ารหัส |
| `API_SPEC_PATH` | ไฟล์ OpenAPI ที่แสดงใน `/dev/docs` ค่าเริ่มต้น `../docs/openapi.yaml` (เทียบกับโฟลเดอร์ที่รันคำสั่ง) |
| `LIVEKIT_BIND`, `LIVEKIT_NODE_IP` | ใช้กับ compose เมื่อทดสอบด้วยโทรศัพท์จริงใน LAN ยังไม่ได้ทดสอบ |

## เอกสาร API (Scalar)

เปิด `http://127.0.0.1:8080/dev/docs` ขณะที่ API รันอยู่ หน้านี้อ่าน [docs/openapi.yaml](../docs/openapi.yaml) ใหม่ทุกครั้งที่โหลด แก้ไฟล์แล้ว refresh ได้เลย

- ต้องต่ออินเทอร์เน็ต เพราะโหลด Scalar จาก jsDelivr โดยล็อกเวอร์ชันและ hash ไว้
- ในส่วน Authentication เลือก `JWT` แล้วใส่ token จาก `devtoken` (หรือ `DEV_USER_TOKEN`) หรือเลือก `devContactAuth` แล้วใส่ `DEV_CONTACT_TOKEN` หน้าเว็บไม่บันทึก token และส่งไปที่อื่นนอกจาก backend ไม่ได้
- สวิตช์ TH/EN ข้างปุ่มสลับธีมที่ท้ายเมนู (จอแคบอยู่มุมขวาล่าง) สลับไทยและอังกฤษ คำแปลอยู่ใน [docs/openapi.en.yaml](../docs/openapi.en.yaml) เมื่อแก้ข้อความไทยใน `openapi.yaml` ให้แก้คำแปลด้วย แล้วรัน `go test ./internal/httpapi/` ซึ่งจะแจ้งข้อความที่ยังไม่แปล ศัพท์เทคนิคคงเป็นภาษาอังกฤษ
- ปุ่ม Test Request แล้ว Send ส่งคำขอจริงไปที่ backend endpoint ที่ยังไม่ได้ทำจะตอบ 404

## ทดสอบด้วย JWT

ใช้ทดสอบเท่านั้น ไม่ใช่ระบบ login: ไม่มี refresh token และยกเลิก token ก่อนหมดอายุไม่ได้ `DEV_USER_TOKEN` แบบเดิมยังใช้ได้

1. ใส่ `JWT_SECRET` (สุ่ม อย่างน้อย 32 ตัวอักษร ต่างจากค่าลับอื่น) ใน `.env` ที่โฟลเดอร์หลัก
2. ใช้ Docker Compose: `docker compose up --build -d` แล้ว `docker compose exec backend devtoken`
3. รัน Go โดยตรง: ตั้ง `JWT_SECRET` ใน environment ก่อนรัน API แล้วรัน `go run ./cmd/devtoken` ในหน้าต่างที่มีค่าเดียวกัน

token อายุ 15 นาที ปรับได้ด้วย `-ttl 8h` (ไม่เกิน `24h`) นำไปใส่ช่อง `JWT` ใน `/dev/docs` หรือ header `Authorization: Bearer <token>` ใช้กับ route ของผู้ใช้เท่านั้น ไม่ใช้กับ `/dev/v1/contact-call` เปลี่ยน `JWT_SECRET` แล้ว restart เพื่อยกเลิกทุก token

### เข้าระบบจำลอง (`/v1/auth/*`)

ใช้ทดสอบ flow OTP และ refresh/logout ในเครื่องเท่านั้น (เก็บในหน่วยความจำ มีผู้ใช้จำลองคนเดียว และไม่ส่ง SMS จริง) เปิดใช้งานเมื่อตั้ง `JWT_SECRET`, `DEV_LOGIN_PHONE` (รูปแบบ E.164 เช่น `+66812345678`) และ `DEV_OTP_CODE` (ตัวเลข 6 หลัก) ถ้าไม่ตั้ง endpoint กลุ่มนี้จะตอบ `404`

- `POST /v1/auth/otp` ตอบ `202` เหมือนกันทุกเบอร์ รหัสอายุ 5 นาที
- `POST /v1/auth/otp/verify` ใช้ได้ครั้งเดียว ผิดได้ 5 ครั้ง (เบอร์อื่นเข้าระบบไม่ได้ ตอบ `422`)
- `POST /v1/auth/refresh` ออก access token (15 นาที) และ refresh token ใหม่ (30 วัน เก็บเฉพาะ SHA-256 hash) ถ้าใช้ refresh token เก่าซ้ำจะตอบ `401` และยกเลิก session ทั้งชุด
- `POST /v1/auth/logout` ตอบ `204` และยกเลิกทั้ง access token และ refresh token ของ session นั้นทันที

## ทดสอบ

```powershell
go vet ./...
go test ./...
```

เครื่องที่ไม่มี gcc รัน race detector ใน container ได้ (รันจากโฟลเดอร์หลัก):

```powershell
docker run --rm -v "${PWD}/backend:/repo/backend" -v "${PWD}/docs:/repo/docs" -w /repo/backend golang:1.27 go test -race ./internal/...
```

Integration test ให้สอง client ส่งเสียงหากันผ่าน LiveKit จริง ต้องเปิด LiveKit ไว้ ใช้ค่าลับชุดเดียวกัน และปิด `cmd/api` ก่อนเพราะใช้ port 8080 เหมือนกัน:

```powershell
go test -tags integration -count=1 ./integration/
```

## พฤติกรรมของการวิเคราะห์

- เริ่มเมื่อผู้ใช้กดเท่านั้น ถ้าไม่มี [AI worker](../ai-worker/README.md) รันอยู่ สถานะเป็น `unavailable` ใน 30 วินาที และสายคุยต่อได้
- กดหยุดแล้วไม่รับผลเพิ่มทันที และนำ worker ออกจากห้อง ถ้านำออกไม่สำเร็จ worker จะออกเองเมื่อรายงานสถานะครั้งถัดไปแล้วถูกปฏิเสธ (ไม่เกินราว 5 วินาที)
- ระดับที่แสดงมาจาก `internal/risk` กฎอยู่ใน [ARCHITECTURE.md](../docs/ARCHITECTURE.md) หัวข้อ 4

## ขอความช่วยเหลือ (ญาติจำลอง)

- จัดการรายชื่อคนที่ไว้ใจได้ผ่าน `/v1/contacts` (เพิ่ม แก้ไข ลบ และเรียงลำดับ `PUT /v1/contacts/order`) โดยเก็บในหน่วยความจำและข้อมูลหายเมื่อ restart
- `GET /v1/protection` คืน `status: setup_incomplete` และ `issues` ที่มี `forwarding_unverified` เสมอ (เพิ่ม `no_trusted_contact` เมื่อรายชื่อว่าง)
- ตั้ง `DEV_CONTACT_TOKEN` (อย่างน้อย 32 ตัวอักษร และต่างจาก `DEV_USER_TOKEN`) เพื่อเปิดรายชื่อญาติจำลองเริ่มต้น 2 คนและ endpoint `/dev/v1/contact-call` สำหรับเครื่องที่เล่นเป็นญาติ ไม่มีการโทรออกจริงและไม่มีเสียง briefing ถ้าไม่ตั้ง `DEV_CONTACT_TOKEN` จะจัดการรายชื่อผ่าน `/v1/contacts` ได้ แต่ขอความช่วยเหลือระหว่างสายไม่ได้ (ตอบ `409`)

- เริ่มเมื่อผู้ใช้กดเท่านั้น ไม่มีระดับความเสี่ยงหรือเวลาใดสั่งโทรหาญาติเอง
- Go นำผู้ใช้ออกจากห้องเดิมแล้วยืนยันก่อนเรียกญาติ ถ้ายืนยันไม่ได้สถานะเป็น `failed` และไม่โทรหาใคร
- ผู้ใช้ได้ token ห้องญาติหลังญาติกด 1 (`/accept`) เท่านั้น ก่อนหน้านั้น `answer` ตอบ 409
- ญาติแต่ละคนรอ 30 วินาที แล้วไปคนถัดไป ยกเว้นผู้ใช้ระบุ `contactId` ซึ่งโทรเฉพาะคนนั้น ส่งคำขอได้ไม่เกิน 5 ครั้งต่อสาย
- ส่ง `Idempotency-Key` เดิมซ้ำ ได้รายการเดิมและไม่โทรซ้ำ

## พฤติกรรมของสาย

- สายดังเมื่อ `caller` เข้าห้องที่ชื่อขึ้นต้นด้วย `call-` ไม่รับภายใน 45 วินาที (ค่าที่เสนอ) นับเป็น `missed`
- เรียก `answer` ซ้ำระหว่างคุยได้ เพื่อขอ token ใหม่เมื่อหลุด
- วางสายหรือปฏิเสธแล้ว ระบบลบห้อง ทุกคนหลุด และ token เก่าเปิดห้องใหม่ไม่ได้
- เหตุการณ์จาก LiveKit ที่มาช้า ซ้ำ หรือสลับลำดับ ไม่ทำให้สายที่จบแล้วดังอีก หรือสายที่คุยอยู่ค้าง
- ถ้าลบห้องไม่สำเร็จ API ตอบ error และระบบลองใหม่ทุก 5 วินาที
- ข้อมูลสายอยู่ในหน่วยความจำ ลบ 1 ชั่วโมงหลังจบสาย และหายเมื่อ restart ระหว่างนั้นสายที่คุยอยู่จะสั่งวางผ่าน API ไม่ได้
