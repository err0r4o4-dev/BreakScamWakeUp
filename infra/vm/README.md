# VM Deployment (Team Dev / Staging Only)

ชุด Docker Compose และสคริปต์ Auto-Deploy (แนวทางเดียวกับ `refline`) สำหรับรัน API + PostgreSQL 18 + Redis + LiveKit บน VM หลัง Cloudflare Tunnel (`cloudflared`) สำหรับทีมพัฒนาด้วยข้อมูลจำลองเท่านั้น ห้ามใช้กับสายจริงหรือเบอร์จริง

## โครงสร้าง

- `postgres`: `postgres:18.7-alpine` อยู่ในเครือข่าย `data` (`internal: true`) ไม่เปิดพอร์ตออก host, เก็บข้อมูลใน volume `/var/lib/postgresql`
- `redis`: `redis:7.4-alpine` อยู่ในเครือข่าย `data` (`internal: true`) ไม่เปิดพอร์ตออก host, ปิดการเขียนลงดิสก์ (`--save "" --appendonly no`) ใช้เฉพาะ rate limit แบบ sliding window และ `/readyz`
- `migrate`: รันแยกผ่าน `--profile tools` ตอน deploy เท่านั้น เพื่อไม่ให้การ restart แก้ schema เอง
- `livekit`: เปิดสัญญาณ (HTTP/WebSocket) เฉพาะ `127.0.0.1:8301:7880` (ปรับพอร์ตได้ด้วย `BREAKSCAM_LIVEKIT_PORT`) เพื่อรับทราฟฟิกจาก `cloudflared`, เปิดพอร์ตสื่อ WebRTC ที่ `0.0.0.0:7881:7881` (TCP) และ `0.0.0.0:7882:7882/udp` (UDP) และตั้ง `rtc.node_ip` จากตัวแปร `LIVEKIT_NODE_IP` (ค่าเริ่มต้น `127.0.0.1`) โดย `api` เรียกภายในผ่านเครือข่าย `web` ที่ `http://livekit:7880`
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

## การเปิด LiveKit สำหรับทดสอบสายจำลองจากภายนอก

ใช้สำหรับทดสอบสายจำลองของทีมพัฒนาเท่านั้น **ห้ามใช้กับสายจริงหรือเบอร์จริง** ห้ามเปิด recording, transcript storage หรือ payload log ใน LiveKit และต้องผ่านการตรวจอิสระก่อนเปิดใช้งาน

1. **Port Forwarding (Router และ VirtualBox NAT):**
   - ส่งต่อเฉพาะสองพอร์ตสื่อเสียง **TCP `7881` -> `7881`** และ **UDP `7882` -> `7882`** จาก Router -> เครื่องโฮสต์ -> VirtualBox NAT (Guest) โดยคงเลขพอร์ตเดิมให้ตรงกับ `rtc.tcp_port` และ `rtc.udp_port`
   - **ห้ามเปิดพอร์ตอื่นออกอินเทอร์เน็ต** โดยเฉพาะ SSH (`22`), LiveKit signaling (`7880`/`8301`), API (`8300`/`8080`), PostgreSQL (`5432`) และ Redis (`6379`)
   - ตรวจกฎ firewall บนเครื่องโฮสต์และ VM ให้เปิดรับเฉพาะ TCP `7881` และ UDP `7882`
2. **Cloudflare Tunnel (`cloudflared`):**
   - เพิ่ม Public Hostname สำหรับสัญญาณ LiveKit ชี้มาที่ `http://127.0.0.1:8301` (หรือพอร์ตที่ตั้งใน `BREAKSCAM_LIVEKIT_PORT`)
   - **บล็อกเส้นทาง `/twirp` (เช่น `/twirp/*`) บน Cloudflare** เพราะ Twirp Admin API ใช้เฉพาะ `api` ภายในเครือข่าย Docker (`http://livekit:7880`) เท่านั้น ไม่ควรเปิดให้เรียกจากอินเทอร์เน็ต
3. **ตั้งค่า `.env` บน VM (ห้าม commit):**
   - `LIVEKIT_NODE_IP=<public-ipv4>`: IPv4 สาธารณะที่ client จะส่งสื่อ WebRTC เข้ามา (ถ้าไม่ตั้งจะเป็น `127.0.0.1` หาก IP ของเน็ตบ้านเปลี่ยนต้องอัปเดตค่านี้แล้วสร้าง container `livekit` ใหม่)
   - `LIVEKIT_PUBLIC_URL=wss://<livekit-hostname>`: URL ของ Cloudflare Tunnel สำหรับ LiveKit ที่แอปจะใช้เชื่อมต่อสัญญาณ
   - `BREAKSCAM_LIVEKIT_PORT` (ตัวเลือก): พอร์ตบน `127.0.0.1` สำหรับสัญญาณ LiveKit ค่าเริ่มต้น `8301`
4. **สร้าง container ใหม่ด้วยมือ:**
   - `deploy.sh` ใช้ `up -d --no-recreate livekit` ดังนั้นเมื่ออัปเดต `compose.yaml` หรือแก้ `LIVEKIT_NODE_IP` ใน `.env` จะต้องสร้าง container `livekit` ใหม่เองบน VM:
     ```bash
     cd ~/apps/breakscamwakeup
     docker compose -f compose.yaml --env-file .env --env-file release.env up -d --force-recreate livekit
     ```
   - เมื่อเปลี่ยน `LIVEKIT_PUBLIC_URL` ใน `.env` ให้สร้าง container `api` ใหม่เพื่อให้รับค่าใหม่:
     ```bash
     docker compose -f compose.yaml --env-file .env --env-file release.env up -d --no-deps --force-recreate api
     ```
5. **การทดสอบ:**
   - ทดสอบจากเครือข่ายนอกบ้าน (เช่น มือถือ 4G/5G) เพื่อเลี่ยงข้อจำกัด NAT hairpinning ของเราเตอร์ในบ้าน
   - เนื่องจาก VM ใช้ PostgreSQL 18 การจำลองสายเข้าด้วย `devcall` ต้องระบุเจ้าของสายด้วย `-user <user-uuid>`
