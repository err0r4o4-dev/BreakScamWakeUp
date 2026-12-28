# VM Deployment (Team Dev / Staging Only)

ชุด Docker Compose และสคริปต์ Auto-Deploy (แนวทางเดียวกับ `refline`) สำหรับรัน API + PostgreSQL 18 + Redis + LiveKit (ภายใน) บน VM หลัง Cloudflare Tunnel (`cloudflared`) สำหรับทีมพัฒนาด้วยข้อมูลจำลองเท่านั้น ห้ามใช้กับสายจริงหรือเบอร์จริง

## โครงสร้าง

- `postgres`: `postgres:18.7-alpine` อยู่ในเครือข่าย `data` (`internal: true`) ไม่เปิดพอร์ตออก host, เก็บข้อมูลใน volume `/var/lib/postgresql`
- `redis`: `redis:7.4-alpine` อยู่ในเครือข่าย `data` (`internal: true`) ไม่เปิดพอร์ตออก host, ปิดการเขียนลงดิสก์ (`--save "" --appendonly no`) ใช้เฉพาะ rate limit แบบ sliding window และ `/readyz`
- `migrate`: รันแยกผ่าน `--profile tools` ตอน deploy เท่านั้น เพื่อไม่ให้การ restart แก้ schema เอง
- `livekit`: รันภายในเครือข่าย `web` เพื่อให้ `/readyz` ผ่าน (WebRTC media ไม่ผ่าน Cloudflare Tunnel)
- `api`: เปิดเฉพาะ `127.0.0.1:8300:8080` เพื่อรับทราฟฟิกจาก `cloudflared` และตั้ง `TRUST_CLOUDFLARE_PROXY=true`

## Auto-Deploy จาก branch `develop`

1. เมื่อ merge หรือ push เข้า branch **`develop`** (และ CI job `backend` ผ่านทั้งหมด) GitHub Actions job `publish-dev-image` ใน `.github/workflows/ci.yml` จะ build และ push image `ghcr.io/err0r4o4-dev/breakscamwakeup-api:<commit>` และ `:develop`
   - Branch **`main`** ไม่เรียก job นี้ เพื่อแยกสภาพแวดล้อม production ออกจาก VM สำหรับพัฒนา
2. Cron บน VM รัน `auto-deploy.sh` ทุก 1 นาที:
   - ตรวจ commit ล่าสุดบน `refs/heads/develop` และรอจน manifest บน GHCR พร้อม
   - ดึงไฟล์ `compose.yaml`, `deploy.sh`, `auto-deploy.sh`, `docs/openapi.yaml` และ `docs/openapi.en.yaml` ของ commit นั้นมาอัปเดต
   - เรียก `./deploy.sh <commit>` เพื่อ `pull`, รัน `migrate up`, สลับ container `api`, ตรวจ `/readyz` (ทั้งในเครื่องและ `PUBLIC_API_URL` ถ้าตั้งไว้ใน `.env`) แล้วลบ image เก่า (เก็บไว้เฉพาะปัจจุบันและก่อนหน้า)
3. **ย้อนกลับ (Rollback):**
   ```bash
   cd ~/apps/breakscamwakeup
   ./deploy.sh --undo
   ```
   *(หมายเหตุ: `--undo` ย้อนเฉพาะ container image ไม่ได้ย้อน SQL migration)*

## การตั้งค่าบน VM ครั้งแรก

1. เตรียม `~/apps/breakscamwakeup/.env` (`chmod 600`) พร้อมค่าลับที่สุ่มใหม่ (ห้าม commit) และ `PUBLIC_API_URL=https://breakscamwakeup-api.thirawat.dev` (ตัวเลือกสำหรับเช็กหลัง deploy)
2. วาง `compose.yaml`, `deploy.sh` (`chmod 700`), `auto-deploy.sh` (`chmod 700`) และเพิ่ม cron:
   ```cron
   * * * * * /home/thirawat-dev/apps/breakscamwakeup/auto-deploy.sh >> /home/thirawat-dev/apps/breakscamwakeup/auto-deploy.log 2>&1
   ```
3. หลัง push เข้า `develop` ครั้งแรก ให้ตรวจใน GitHub Packages ว่า package `breakscamwakeup-api` ตั้งค่า Visibility เป็น **Public** (เพื่อให้ VM `pull` ได้โดยไม่ต้องเก็บ token)
