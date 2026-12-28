# VM Deployment (Team Dev / Staging Only)

ชุด Docker Compose สำหรับรัน API + PostgreSQL 18 + LiveKit (ภายใน) บน VM หลัง Cloudflare Tunnel (`cloudflared`) สำหรับทีมพัฒนาด้วยข้อมูลจำลองเท่านั้น ห้ามใช้กับสายจริงหรือเบอร์จริง

## โครงสร้าง

- `postgres`: `postgres:18.7-alpine` อยู่ในเครือข่าย `data` (`internal: true`) ไม่เปิดพอร์ตออก host, เก็บข้อมูลใน volume `/var/lib/postgresql`
- `redis`: `redis:7.4-alpine` อยู่ในเครือข่าย `data` (`internal: true`) ไม่เปิดพอร์ตออก host, ปิดการเขียนลงดิสก์ (`--save "" --appendonly no`) ใช้เฉพาะ rate limit แบบ sliding window และ `/readyz`
- `migrate`: รันแยกผ่าน `--profile tools` ตอน deploy เท่านั้น เพื่อไม่ให้การ restart แก้ schema เอง
- `livekit`: รันภายในเครือข่าย `web` เพื่อให้ `/readyz` ผ่าน (WebRTC media ไม่ผ่าน Cloudflare Tunnel)
- `api`: เปิดเฉพาะ `127.0.0.1:8300:8080` เพื่อรับทราฟฟิกจาก `cloudflared` และตั้ง `TRUST_CLOUDFLARE_PROXY=true`

## ขั้นตอน Deploy บน VM

1. สร้างโฟลเดอร์แอป (เช่น `~/apps/breakscamwakeup`, `chmod 700`) และเตรียม `.env` (`chmod 600`) โดยสุ่มค่าลับใหม่ทั้งหมด:
   - `POSTGRES_PASSWORD`, `DATABASE_URL` (ชี้ไป `postgres:5432`)
   - `PHONE_ENC_KEY` และ `PHONE_HASH_KEY` (64 hex chars = 32 bytes ที่ไม่ซ้ำกัน ใช้ `openssl rand -hex 32`)
   - `JWT_SECRET`, `DEV_USER_TOKEN`, `LIVEKIT_API_SECRET` (อย่างน้อย 32 ตัวอักษรและไม่ซ้ำกัน)
   - `DEV_LOGIN_PHONE` (เบอร์จำลองคั่นด้วย `,` รูปแบบ E.164) และ `DEV_OTP_CODE` (ตัวเลข 6 หลัก)
2. เปิด PostgreSQL แล้วรัน migration:
   ```bash
   docker compose -f compose.yaml --env-file .env build api
   docker compose -f compose.yaml --env-file .env up -d postgres
   docker compose -f compose.yaml --env-file .env --profile tools run --rm migrate
   ```
3. เปิด LiveKit และ API แล้วตรวจ `/healthz` และ `/readyz`:
   ```bash
   docker compose -f compose.yaml --env-file .env up -d livekit api
   curl -fsS http://127.0.0.1:8300/readyz
   ```
4. ตั้งค่า Cloudflare Tunnel ให้ชี้โดเมนของทีมมาที่ `http://127.0.0.1:8300` (แนะนำให้ตั้ง rule บล็อก `/internal/*` จากภายนอกจนกว่าจะใช้ LiveKit Cloud)
