# งาน B: เก็บงานคนที่ไว้ใจ, Authentication และเช็กโควตา

ตำแหน่ง: Backend (Go) และ AI worker (Python เฉพาะ B13) | สถานะ: ว่าง | ผู้รับ: -

API ของ `/v1/contacts` และ `GET /v1/protection` merge แล้ว (PR #9 ถึง #12) เหลืองานด้านล่าง

งานนี้คู่กับ [งาน F](F-Todo.md) และใช้สัญญาเดียวกันคือ [docs/openapi.yaml](../openapi.yaml) ห้ามเปลี่ยนรูปแบบคำขอหรือคำตอบโดยไม่ตกลงกับคนทำงาน F และเจ้าของโปรเจกต์

ติ๊ก `- [x]` เมื่อทำเสร็จและเทสต์ผ่านแล้วเท่านั้น ถ้าทำไม่ได้ให้เขียนเหตุผลต่อท้ายข้อนั้น

## ก่อนเริ่ม

- [ ] อ่าน [AGENTS.md](../../AGENTS.md), [backend/README.md](../../backend/README.md), [docs/ARCHITECTURE.md](../ARCHITECTURE.md) และ [docs/SECURITY.md](../SECURITY.md)
- [ ] แยก branch จาก `develop` ล่าสุด และส่ง pull request แยกกันตามลำดับนี้:

| ลำดับ | งาน | Branch |
|---|---|---|
| 1 | B6 ถึง B10 | `task/b-contacts-fixes` |
| 2 | B11 และ B12 | `task/b-auth` |
| 3 | B13 | `task/b-provider-quota` |

## รายการงาน

### B6 แก้ backend ล่มเมื่อขอความช่วยเหลือ (ทำก่อน)

เมื่อไม่ตั้ง `DEV_CONTACT_TOKEN` ระบบไม่มี `dialer` ถ้าเพิ่มคนผ่าน `POST /v1/contacts` แล้วขอความช่วยเหลือระหว่างสาย backend จะล่มทั้งตัวด้วย nil pointer ที่ `dialNext` ใน `backend/internal/calls/intervention.go`

- [ ] เขียนเทสต์ที่ล้มก่อน: ไม่เรียก `SetContacts`, รับสาย, `AddContact`, แล้ว `StartIntervention`
- [ ] ถ้าไม่มี `dialer` ให้ `StartIntervention` คืน `ErrConflict` (`409`) ก่อนแยกผู้ใช้ออกจากสาย และสายเดิมต้องคุยต่อได้
- [ ] แก้ comment ที่ไม่ตรงแล้วใน `backend/cmd/api/main.go` ("there is no contact list")
- [ ] เขียนใน `backend/README.md` ว่าถ้าไม่ตั้ง `DEV_CONTACT_TOKEN` จะจัดการรายชื่อได้ แต่ขอความช่วยเหลือไม่ได้

### B7 แก้ข้อความเมื่อเบอร์ซ้ำ

ตอนนี้ `POST` และ `PATCH` ที่เบอร์ซ้ำตอบว่า "สถานะสายตอนนี้ทำรายการนี้ไม่ได้"

- [ ] เปลี่ยน `message` เป็น "มีเบอร์นี้ในรายชื่อแล้ว" โดยคง status `409` และ `code` เป็น `conflict`
- [ ] `409` ของสายยังใช้ข้อความเดิม และมีเทสต์ทั้งสองกรณี

### B8 เพิ่มเทสต์ data race

- [ ] เทสต์ที่เพิ่ม แก้ ลบ และเรียงรายชื่อ พร้อมกับเรียก `StartIntervention` และ `Calling`
- [ ] แก้คำสั่ง race ใน `backend/README.md` ให้ mount `docs/` ด้วย เพราะคำสั่งเดิมทำให้เทสต์ Swagger ล้ม รันจากโฟลเดอร์หลัก:

  ```powershell
  docker run --rm -v "${PWD}/backend:/repo/backend" -v "${PWD}/docs:/repo/docs" -w /repo/backend golang:1.27 go test -race ./internal/...
  ```

### B9 แก้ `gofmt` บน Windows

`gofmt -l .` แสดงทุกไฟล์เมื่อ Git แปลงไฟล์เป็น CRLF ทั้งที่โค้ดใน Git ถูกต้องแล้ว

- [ ] เพิ่ม `.gitattributes` ที่โฟลเดอร์หลัก มีบรรทัด `*.go text eol=lf`
- [ ] รัน `gofmt -w .` ใน `backend/` หนึ่งครั้ง แล้ว `gofmt -l .` ต้องไม่มีผลลัพธ์ และ `git diff` ต้องมีเฉพาะไฟล์ที่ตั้งใจแก้

### B10 ลองใน Swagger

เปิด `http://127.0.0.1:8080/dev/docs` ใส่ `DEV_USER_TOKEN` ในช่อง `JWT` แล้วกด Test Request และ Send ผลต้องตรงกับ spec

- [ ] `GET /v1/contacts` ได้ `200`
- [ ] `POST /v1/contacts` ได้ `201`, เบอร์ซ้ำได้ `409`, ข้อมูลผิดได้ `422`
- [ ] `PATCH /v1/contacts/{contactId}` ได้ `200`, id ที่ไม่มีได้ `404`
- [ ] `PUT /v1/contacts/order` ได้ `200`, id ไม่ครบได้ `422`
- [ ] `DELETE /v1/contacts/{contactId}` ได้ `204`
- [ ] `GET /v1/protection` ได้ `200` และ `status` เป็น `setup_incomplete`

### B11 API Authentication (สำหรับพัฒนาเท่านั้น)

ทำตาม `docs/openapi.yaml` และหัวข้อ 2 ของ [docs/SECURITY.md](../SECURITY.md) เก็บในหน่วยความจำ ไม่ส่ง SMS จริง และมีผู้ใช้จำลองคนเดียว เพราะรายชื่อคนที่ไว้ใจยังไม่แยกตามผู้ใช้

- [ ] `POST /v1/auth/otp` ตอบ `202` เหมือนกันทุกเบอร์ รหัสอายุ 5 นาที
- [ ] `POST /v1/auth/otp/verify` ตอบ `200` คืน `Tokens` รหัสใช้ได้ครั้งเดียว ผิดได้ 5 ครั้ง รหัสผิดหรือหมดอายุตอบ `422`
- [ ] `POST /v1/auth/refresh` ออก token ใหม่ทุกครั้ง ถ้าใช้ refresh token เก่าซ้ำให้ตอบ `401` และยกเลิก session ทั้งชุด
- [ ] `POST /v1/auth/logout` ตอบ `204` แล้ว access token และ refresh token ของ session นั้นใช้ไม่ได้ทันที
- [ ] Access token อายุ 15 นาที, refresh token อายุ 30 วัน เก็บ refresh token เป็น hash เท่านั้น
- [ ] เบอร์และรหัสจำลองอ่านจาก environment (`DEV_LOGIN_PHONE`, `DEV_OTP_CODE`) ถ้าไม่ตั้งให้ปิด endpoint กลุ่มนี้ เบอร์อื่นได้ `202` แต่เข้าระบบไม่ได้
- [ ] ห้าม log เบอร์ รหัส หรือ token และใน `.env.example` ใส่แค่ชื่อตัวแปร
- [ ] ใช้ `golang-jwt` ที่มีอยู่แล้ว ไม่เพิ่ม dependency
- [ ] `DEV_USER_TOKEN` และ `devtoken` ยังใช้ได้เหมือนเดิม
- [ ] เทสต์ทุกข้อด้านบน รวมถึง refresh พร้อมกันสองคำขอต้องสำเร็จแค่หนึ่ง
- [ ] อัปเดต `backend/README.md`, `docs/SECURITY.md` และทำตาม[กฎ Swagger](#กฎ-ทุก-api-ต้องอยู่ใน-swagger)
- [ ] ให้คนที่ไม่ได้เขียนโค้ดนี้รีวิวความปลอดภัยก่อน merge

### B12 จำกัดคำขอของ Auth

- [ ] จำกัด `/v1/auth/otp` และ `/v1/auth/otp/verify` ตามเบอร์และ IP เกินแล้วตอบ `429` ค่าที่เสนอ: ขอรหัส 3 ครั้งต่อเบอร์ และ 10 ครั้งต่อ IP ใน 15 นาที
- [ ] ใช้ IP จากการเชื่อมต่อจริง ห้ามเชื่อ `X-Forwarded-For`
- [ ] ลบข้อมูลที่หมดเวลา เพื่อไม่ให้หน่วยความจำโตไม่หยุด
- [ ] เทสต์: เกินจำนวนได้ `429`, พ้นเวลาแล้วใช้ได้อีก และเบอร์ที่มีกับไม่มีบัญชีได้ผลเหมือนกัน

### B13 คำสั่งเช็กโควตาของบริการฟรี

ใช้ดูว่า Deepgram และ 9router เหลือให้ใช้เท่าไร อยู่ใน `ai-worker/` เป็นคำสั่งในเครื่อง ไม่ใช่ endpoint ใน backend อ่าน [ai-worker/README.md](../../ai-worker/README.md) ก่อนเริ่ม

- [ ] อ่านเอกสารทางการของ Deepgram และ 9router ก่อน แล้วบันทึกลิงก์ว่าดูยอดเหลือหรือ rate limit ได้อย่างไร
- [ ] เพิ่มคำสั่ง `uv run python -m worker.quota` แสดงยอดเหลือ ขีดจำกัด และเวลารีเซ็ตเท่าที่ผู้ให้บริการบอก
- [ ] ค่าที่ผู้ให้บริการไม่บอกให้แสดง "ไม่ทราบ" ห้ามเดา
- [ ] ห้ามส่งเสียงหรือเรียกโมเดลเพื่อเช็ก เพราะจะเสียโควตา
- [ ] อ่าน key จาก environment ห้ามแสดง key หรือเนื้อหา error จากผู้ให้บริการ
- [ ] เมื่อโมเดลตอบ `429` ให้ worker รอตาม `Retry-After` ถ้ามี ถ้าไม่มีให้รอแบบเดิม (10 ถึง 60 วินาที) แอปแสดงว่าวิเคราะห์ไม่ได้ และสายต้องไม่หลุด
- [ ] เทสต์ด้วยผู้ให้บริการจำลอง: เช็กได้, key ผิด, `429` และต่อไม่ได้
- [ ] อัปเดต `ai-worker/README.md`

### งานที่ F ขอเพิ่ม

รูปแบบ: `- [ ] B-F1 <method> <path> | เหตุผลจาก F: ... | สถานะ: รับแล้ว`

- (ยังไม่มี)

## กฎ: ทุก API ต้องอยู่ใน Swagger

1. แก้ `docs/openapi.yaml` ก่อนเขียนโค้ด การเพิ่มหรือเปลี่ยน schema ต้องให้เจ้าของโปรเจกต์อนุมัติก่อน
2. โค้ดต้องตรงกับ spec ถ้าเห็นว่า spec ผิดให้ถามก่อนแก้
3. เพิ่ม endpoint ที่เสร็จในหัวข้อ "ใช้งานได้แล้วใน backend สำหรับพัฒนา" ของ `docs/openapi.yaml`
4. ข้อความไทยใหม่ใน `openapi.yaml` ต้องมีคำแปลใน `docs/openapi.en.yaml`
5. ลอง endpoint ใน `/dev/docs` และรัน `go test ./internal/httpapi/`

## คำขอ API จาก F

1. F เพิ่มข้อใน [F-Todo.md](F-Todo.md) แล้วแจ้ง B
2. ถ้า API มีใน spec แล้ว ให้ B เพิ่มข้อ `B-F1`, `B-F2` ตามลำดับแล้วทำได้เลย ถ้ายังไม่มีหรือต้องเปลี่ยน schema ต้องให้เจ้าของโปรเจกต์อนุมัติก่อน
3. ถ้าขัดกับหัวข้อ "ห้าม" หรือ AGENTS.md ให้ตอบว่าทำไม่ได้พร้อมเหตุผล
4. เสร็จแล้วติ๊กทั้งสองไฟล์พร้อมวันที่ และแจ้ง F

สถานะที่ใช้: `รอตอบ`, `รับแล้ว`, `รออนุมัติ`, `ไม่ทำ (เหตุผล)`

## ห้าม

- log เบอร์โทร ชื่อ รหัส token หรือ body ของคำขอ
- เพิ่ม dependency ใหม่ หรือแก้ไฟล์ใน `mobile/`
- ส่ง SMS จริง โทรออกจริง หรือทำอะไรที่มีค่าใช้จ่าย
- คืนสถานะ `active` จาก `GET /v1/protection`
- เปลี่ยนการขอความช่วยเหลือ นอกจากที่ระบุใน B6
- ทำ `PATCH /v1/protection`, `/pause`, `/resume`, `/v1/line*`, `/v1/bypass-numbers*`, `POST /v1/contacts/{contactId}/test` หรือฐานข้อมูล โดยไม่ได้รับอนุมัติ

## เสร็จเมื่อ

ตรวจในทุก pull request เฉพาะข้อที่เกี่ยวกับส่วนที่แก้:

- [ ] ใน `backend/`: `gofmt -l .` ไม่มีผลลัพธ์, `go vet ./...` และ `go test -count=1 ./...` ผ่าน
- [ ] คำสั่ง race ใน B8 ผ่าน
- [ ] `go test -tags integration -count=1 ./integration/` ผ่าน (ต้องเปิด LiveKit ในเครื่อง ดู `backend/README.md`)
- [ ] เมื่อแก้ `ai-worker/`: `uv run python -m unittest discover -s tests -t .` และ `uv run python -m unittest integration.test_call` ผ่าน
- [ ] endpoint ใหม่ของ B11 ลองใน `/dev/docs` แล้วตรงกับ spec
- [ ] pull request บอกว่าแก้อะไร รันอะไรแล้วได้ผลอย่างไร และข้อจำกัดที่เหลือ และมีคนรีวิวก่อน merge
