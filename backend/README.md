# Backend

Go API ที่คุมสาย ตอนนี้รับเหตุการณ์จาก LiveKit, รับสาย ปฏิเสธ วางสาย, ออก token เข้าห้อง, เริ่มและหยุดวิเคราะห์ และตัดสินระดับความเสี่ยงที่แสดง ใช้สำหรับพัฒนาในเครื่องเท่านั้น

ยังไม่มี: การเข้าระบบจริง, ฐานข้อมูล, push, WebSocket และการโทรหาญาติ

## รันในเครื่อง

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
| `LIVEKIT_BIND`, `LIVEKIT_NODE_IP` | ใช้กับ compose เมื่อทดสอบด้วยโทรศัพท์จริงใน LAN ยังไม่ได้ทดสอบ |

## ทดสอบ

```powershell
go vet ./...
go test ./...
```

เครื่องที่ไม่มี gcc รัน race detector ใน container ได้:

```powershell
docker run --rm -v "${PWD}:/src" -w /src golang:1.27 go test -race ./internal/...
```

Integration test ให้สอง client ส่งเสียงหากันผ่าน LiveKit จริง ต้องเปิด LiveKit ไว้ ใช้ค่าลับชุดเดียวกัน และปิด `cmd/api` ก่อนเพราะใช้ port 8080 เหมือนกัน:

```powershell
go test -tags integration -count=1 ./integration/
```

## พฤติกรรมของการวิเคราะห์

- เริ่มเมื่อผู้ใช้กดเท่านั้น ถ้าไม่มี [AI worker](../ai-worker/README.md) รันอยู่ สถานะเป็น `unavailable` ใน 30 วินาที และสายคุยต่อได้
- กดหยุดแล้วไม่รับผลเพิ่มทันที และนำ worker ออกจากห้อง ถ้านำออกไม่สำเร็จ worker จะออกเองเมื่อรายงานสถานะครั้งถัดไปแล้วถูกปฏิเสธ (ไม่เกินราว 5 วินาที)
- ระดับที่แสดงมาจาก `internal/risk` กฎอยู่ใน [ARCHITECTURE.md](../docs/ARCHITECTURE.md) หัวข้อ 4

## พฤติกรรมของสาย

- สายดังเมื่อ `caller` เข้าห้องที่ชื่อขึ้นต้นด้วย `call-` ไม่รับภายใน 45 วินาที (ค่าที่เสนอ) นับเป็น `missed`
- เรียก `answer` ซ้ำระหว่างคุยได้ เพื่อขอ token ใหม่เมื่อหลุด
- วางสายหรือปฏิเสธแล้ว ระบบลบห้อง ทุกคนหลุด และ token เก่าเปิดห้องใหม่ไม่ได้
- เหตุการณ์จาก LiveKit ที่มาช้า ซ้ำ หรือสลับลำดับ ไม่ทำให้สายที่จบแล้วดังอีก หรือสายที่คุยอยู่ค้าง
- ถ้าลบห้องไม่สำเร็จ API ตอบ error และระบบลองใหม่ทุก 5 วินาที
- ข้อมูลสายอยู่ในหน่วยความจำ ลบ 1 ชั่วโมงหลังจบสาย และหายเมื่อ restart ระหว่างนั้นสายที่คุยอยู่จะสั่งวางผ่าน API ไม่ได้
