# AI worker

โปรแกรม Python ที่เข้าไปฟังสายเมื่อ backend สั่ง ถอดเสียงแยกฝั่ง ขอความเห็นจากโมเดล แล้วส่งเฉพาะระดับความเสี่ยงกับรหัสพฤติกรรมให้ backend ใช้สำหรับพัฒนาด้วยบทสนทนาจำลองเท่านั้น

ยังไม่เคยทดสอบกับ Deepgram หรือโมเดลจริง ทดสอบแล้วเฉพาะกับผู้ให้บริการจำลอง ชุดวัดผลโมเดลอยู่ใน [benchmark/](benchmark/README.md)

## รันในเครื่อง

ดู[วิธีรันโปรเจกต์](../README.md#วิธีรันโปรเจกต์) ที่โฟลเดอร์หลัก ใช้วิธีนั้นวิธีเดียว [uv](https://docs.astral.sh/uv/) จะเตรียม Python 3.12 และ dependency ให้เอง

เมื่อกด "เริ่มวิเคราะห์" ในแอป เสียงทั้งสองฝั่งจะถูกส่งไป Deepgram (ใช้เครดิต) และข้อความไป 9router (ใช้โควตา) ไม่เกินหนึ่งคำขอพร้อมกันต่อสาย และห่างกันอย่างน้อย 3 วินาที จึงให้ใช้บทพูดที่แต่งขึ้นเท่านั้น

| ตัวแปร | ค่า |
|---|---|
| `APP_ENV` | ต้องเป็น `development` |
| `LIVEKIT_API_KEY`, `LIVEKIT_API_SECRET` | ชุดเดียวกับ backend |
| `DEEPGRAM_API_KEY` | จำเป็น |
| `NINEROUTER_API_KEY` | จำเป็น |
| `NINEROUTER_BASE_URL` | ค่าเริ่มต้น `http://localhost:20128/v1` รับเฉพาะเครื่องนี้ |
| `SCAM_MODEL` | ค่าเริ่มต้น `LLM-Model` |
| `LIVEKIT_URL` | ค่าเริ่มต้น `ws://127.0.0.1:7880` |
| `API_URL` | `http://127.0.0.1:8080` ตาม `.env.example` ห้ามเว้นว่างไว้ ถ้าเป็นเครื่องอื่นต้องใช้ https |

## ทดสอบ

```powershell
uv run python -m unittest discover -s tests -t .
```

เช็กโควตาหรือยอดเหลือของ Deepgram และ 9router (อ่านจาก environment ไม่ส่งเสียงหรือเรียกโมเดล ค่าที่ไม่ทราบจะแสดง "ไม่ทราบ"):

```text
uv run --env-file ../.env python -m worker.quota
```

อ้างอิงเอกสารทางการ:
- Deepgram Project & Balances API: <https://developers.deepgram.com/reference/manage/projects/list> และ <https://developers.deepgram.com/reference/manage/billing/list-balances> (คืนยอดเงินคงเหลือ แต่ไม่คืน rate limit หรือเวลารีเซ็ต)
- 9router (OpenAI-compatible local proxy): <https://github.com/decolua/9router> (ตรวจสอบผ่าน `GET /v1/models` และ header หากมี หรือดูที่หน้า dashboard `http://localhost:20128`)

เทสต์ครบวงจรใช้ LiveKit จริง, API จริง และผู้ให้บริการจำลอง ให้เตรียมตามหัวข้อ Integration test ใน [backend/README.md](../backend/README.md#integration-test) แล้วรันจากโฟลเดอร์ `ai-worker` ในหน้าต่างเดียวกันแทนคำสั่ง `go test` ใช้เวลาราว 1 นาที:

```powershell
uv run python -m unittest integration.test_call
```

## พฤติกรรม

- ฟังเฉพาะคนโทรกับผู้ใช้ และไม่มีสิทธิ์ส่งเสียงหรือข้อมูลในห้อง
- เสียงและบทสนทนาอยู่ในหน่วยความจำเท่านั้น และทิ้งเมื่อออกจากสาย log มีแค่ชนิดของ error ห้ามลดระดับ log ต่ำกว่า INFO เพราะ SDK อาจเขียนบทสนทนา
- บอกว่าใช้งานได้เมื่อ Deepgram รับเสียงฝั่งคนโทรแล้วเท่านั้น (ราว 5 วินาทีหลังเริ่ม) ถ้าถอดเสียงหรือโมเดลล่ม จะแจ้งทันทีแล้วลองใหม่เอง
- คำตอบผิดรูปแบบหรือช้ากว่า 30 วินาที เป็น `unknown`
- สายที่ยาวมากจะเก็บเฉพาะบทสนทนา 20,000 ตัวอักษรล่าสุด
- ส่ง `mip_opt_out=true` ให้ Deepgram ทุกครั้ง เพื่อไม่ให้เก็บเสียงไปปรับปรุงโมเดล
- ใช้ prompt เดียวกับที่วัดผลไว้ใน `benchmark/prompts/` ถ้าจะเปลี่ยนให้วัดผลใหม่ก่อน
- ถูกสั่งหยุด หรือติดต่อ backend ไม่ได้ราว 30 วินาที จะออกจากสายเอง
