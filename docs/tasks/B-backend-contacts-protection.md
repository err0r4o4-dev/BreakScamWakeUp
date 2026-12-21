# งาน B: Backend คนที่ไว้ใจและสถานะการป้องกัน

ตำแหน่ง: Backend (Go) | สถานะ: ว่าง | ผู้รับ: -

งานนี้คู่กับ [งาน F](F-mobile-home-contacts-settings.md) ซึ่งทำหน้าจอในแอป ทั้งสองงานใช้สัญญาเดียวกันคือ [docs/openapi.yaml](../openapi.yaml) ห้ามเปลี่ยนรูปแบบคำขอหรือคำตอบโดยไม่ตกลงกับคนทำงาน F และเจ้าของโปรเจกต์ก่อน

## เป้าหมาย

ให้แอปจัดการรายชื่อคนที่ไว้ใจได้จริง (เพิ่ม แก้ ลบ เรียงลำดับ) และอ่านสถานะการป้องกันไปแสดงที่หน้าหลัก ตอนนี้ backend มีแค่ `GET /v1/contacts` ที่คืนรายชื่อจำลองซึ่งใส่ไว้ตอนเริ่มโปรแกรม

## ก่อนเริ่ม

1. แยก branch จาก `develop` ชื่อ `task/b-contacts-protection`
2. อ่าน [AGENTS.md](../../AGENTS.md), [backend/README.md](../../backend/README.md), [docs/SECURITY.md](../SECURITY.md) และ [docs/DATABASE.md](../DATABASE.md) ตาราง `trusted_contacts`
3. อ่านโค้ดที่เกี่ยวข้อง:
   - `backend/internal/calls/intervention.go`: `Contact`, `SetContacts`, `Contacts`, `queue` (ใช้รายชื่อตอนขอความช่วยเหลือ)
   - `backend/internal/httpapi/httpapi.go`: `require`, `decode`, `problem`, `fail`, `write`
   - `backend/internal/httpapi/intervention.go`: handler `contacts`
   - `backend/cmd/api/main.go`: รายชื่อญาติจำลอง

## สิ่งที่ต้องทำ

### 1. คนที่ไว้ใจ (R19 ใน PRD)

ทำ endpoint ตาม `docs/openapi.yaml` หัวข้อ `/v1/contacts`:

| Method | Path | ผลที่ต้องได้ |
| --- | --- | --- |
| `GET` | `/v1/contacts` | รายชื่อเรียงตาม `priority` (มีอยู่แล้ว ปรับให้ใช้ที่เก็บใหม่) |
| `POST` | `/v1/contacts` | `201` คืน `Contact` ที่สร้าง ต่อท้ายลำดับ |
| `PATCH` | `/v1/contacts/{contactId}` | `200` คืน `Contact` ที่แก้ |
| `DELETE` | `/v1/contacts/{contactId}` | `204` ลำดับของคนที่เหลือเลื่อนขึ้นให้ต่อเนื่อง 1, 2, 3 |
| `PUT` | `/v1/contacts/order` | `200` คืนรายชื่อทั้งหมดตามลำดับใหม่ |

กฎ:

- ตรวจข้อมูลตาม schema `ContactInput`, `ContactPatch`, `ContactOrder`: ชื่อและความสัมพันธ์ยาว 1 ถึง 80 ตัวอักษร (นับเป็นตัวอักษร ไม่ใช่ byte) เบอร์ตรงรูปแบบ E.164 `^\+[1-9][0-9]{7,14}$` ปฏิเสธ field ที่ไม่รู้จัก ข้อมูลผิดตอบ `422`
- `PATCH` ที่ไม่มี field เลยตอบ `422`
- เบอร์ซ้ำกับคนที่มีอยู่แล้วตอบ `409` (ตาม unique `(user_id, phone_hash)` ใน DATABASE.md)
- `PUT /v1/contacts/order` ต้องส่ง id ครบทุกคนและไม่ซ้ำ ถ้าขาด เกิน หรือมี id ที่ไม่รู้จักตอบ `422`
- id ที่ไม่มีอยู่ตอบ `404`
- id ใหม่ใช้ UUID v7 (`uuid.NewV7`)
- `testedAt` เป็น `null` เสมอในงานนี้
- เก็บในหน่วยความจำ ไม่ใช้ฐานข้อมูล เพราะ PostgreSQL ยังเป็นแค่ข้อเสนอ ข้อมูลหายเมื่อ restart ให้เขียนไว้ใน `backend/README.md`
- รายชื่อนี้ต้องเป็นชุดเดียวกับที่ `StartIntervention` ใช้โทรหา แก้ไขทุกครั้งต้องอยู่ใต้ lock เดียวกับที่ `queue` อ่าน (`s.mu`) การขอความช่วยเหลือที่เริ่มไปแล้วใช้รายชื่อที่ clone ไว้ จึงไม่ต้องเปลี่ยน
- เมื่อตั้ง `DEV_CONTACT_TOKEN` ยังต้องเริ่มด้วยญาติจำลอง 2 คนเหมือนเดิม เพื่อให้การทดสอบ 3 เครื่องยังใช้ได้

### 2. สถานะการป้องกัน (เฉพาะ `GET`)

ทำ `GET /v1/protection` ตาม schema `Protection`:

- `status` เป็น `setup_incomplete` เสมอในงานนี้ ห้ามคืน `active` เพราะยังไม่มีอะไรยืนยันการโอนสาย (กฎ Call Safety ใน AGENTS.md)
- `issues` มี `forwarding_unverified` เสมอ และเพิ่ม `no_trusted_contact` เมื่อรายชื่อว่าง
- `mode` เป็น `manual`, `autoCallEnabled` เป็น `false` (การโทรอัตโนมัติปิดอยู่), `pausedUntil` เป็น `null`

### 3. เอกสาร

- แก้ `description` บรรทัดบนสุดของ `docs/openapi.yaml` ให้บอกว่า endpoint ใดทำแล้ว ห้ามแก้ส่วนอื่นของ spec ถ้าเห็นว่า spec ผิด ให้ถามก่อน
- อัปเดต `backend/README.md` ส่วน "ยังไม่มี" และพฤติกรรมของรายชื่อ

## ไม่อยู่ในงานนี้

- `PATCH /v1/protection`, `/pause`, `/resume`, `/v1/line*`, `/v1/bypass-numbers*`
- `POST /v1/contacts/{contactId}/test` เพราะต้องโทรจริงและเสียเงิน
- ฐานข้อมูล การเข้ารหัสเบอร์ และการเข้าระบบจริง

## ห้าม

- log เบอร์โทร ชื่อ หรือ body ของคำขอ (middleware `observe` log แค่ route อยู่แล้ว ห้ามเพิ่ม)
- เพิ่ม dependency ใหม่
- แก้ไฟล์ใน `mobile/` (เป็นของงาน F)
- เปลี่ยนพฤติกรรมการขอความช่วยเหลือ นอกจากให้ใช้รายชื่อชุดใหม่

## ทดสอบ

เขียนเทสต์ที่ล้มก่อน แล้วค่อยเขียนโค้ด อย่างน้อยต้องมี:

- เพิ่ม แก้ ลบ เรียงลำดับ แล้ว `GET` ได้ลำดับและ `priority` ถูกต้อง
- ข้อมูลผิดแต่ละกรณีตอบ `422`, เบอร์ซ้ำตอบ `409`, id ไม่มีตอบ `404`, ไม่มี token ตอบ `401`
- ลบคนที่ 1 แล้วขอความช่วยเหลือ ระบบโทรหาคนที่เหลือ ไม่โทรหาคนที่ลบ
- `GET /v1/protection` ไม่เคยคืน `active` และมี `no_trusted_contact` เมื่อรายชื่อว่าง
- รันพร้อมกันหลายคำขอแล้วไม่มี data race: `docker run --rm -v "${PWD}:/src" -w /src golang:1.27 go test -race ./internal/...`

## เสร็จเมื่อ

รันใน `backend/` แล้วผ่านทั้งหมด:

```powershell
gofmt -l .
go vet ./...
go test -count=1 ./...
```

`gofmt -l .` ต้องไม่มีผลลัพธ์ ส่ง pull request โดยบอกว่าแก้อะไร รันอะไรแล้วได้ผลอย่างไร และข้อจำกัดที่เหลือ
