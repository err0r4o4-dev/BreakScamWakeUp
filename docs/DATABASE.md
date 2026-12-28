# Database Design

> ใช้ PostgreSQL 18 สำหรับบัญชี, session และคนที่ไว้ใจ ([ADR-0006](adr/0006-real-accounts.md)) ส่วนตารางอื่นยังเป็นฉบับร่าง และยังไม่มีตารางใดที่สร้างแล้ว

## 1. หลักการ

- Primary key เป็น **UUID v7** เพื่อให้เรียงตามเวลาได้และไม่เดาง่ายเหมือนเลขลำดับ ใช้ `DEFAULT uuidv7()` ของ PostgreSQL 18
- UUID v7 เปิดเผยเวลาที่สร้าง จึงห้ามใช้เป็นรหัสลับหรือ token
- เวลาเป็น `timestamptz` เก็บแบบ UTC
- **ไม่มีคอลัมน์สำหรับเสียงหรือบทสนทนา**
- เบอร์โทรเก็บแบบเข้ารหัส (`*_enc`) และใช้ HMAC (`*_hash`) สำหรับค้นหา
- ทุกตารางของผู้ใช้มี `user_id` และทุก query ต้องกรองด้วยค่านี้
- ค่าสถานะใช้ `text` พร้อม `CHECK`

## 2. ความสัมพันธ์

```mermaid
erDiagram
  users ||--o{ devices : has
  users ||--o{ sessions : has
  sessions ||--o{ refresh_tokens : rotates
  users ||--o{ consents : gives
  users ||--o| phone_lines : owns
  users ||--|| protection_settings : has
  users ||--o{ trusted_contacts : has
  users ||--o{ bypass_numbers : has
  users ||--o{ calls : receives
  inbound_numbers ||--o{ phone_lines : serves
  calls ||--o{ risk_assessments : has
  calls ||--o{ interventions : has
  interventions ||--o{ intervention_attempts : has
  trusted_contacts |o--o{ intervention_attempts : called
```

## 3. ตาราง

ทุกตารางมี `id uuid` เป็น primary key และ `created_at` เว้นแต่ระบุไว้

### บัญชี

| ตาราง | คอลัมน์หลัก | กติกา |
|---|---|---|
| `users` | `phone_enc`, `phone_hash`, `display_name`, `status`, `updated_at` | `phone_hash` ไม่ซ้ำ; status: `active`, `deleting` |
| `otp_challenges` | `phone_enc`, `phone_hash`, `provider_ref`, `attempts`, `expires_at`, `used_at` | ใช้ครั้งเดียว ลบหลังหมดอายุ 24 ชั่วโมง ไม่เก็บรหัส เพราะ Twilio Verify เป็นผู้ตรวจ |
| `sessions` | `user_id`, `device_id`, `expires_at`, `revoked_at` | ลบเมื่อหมดอายุหรือถูกยกเลิก; `device_id` เป็น NULL จนกว่าจะมี API อุปกรณ์ |
| `refresh_tokens` | `session_id`, `token_hash`, `used_at` | `token_hash` ไม่ซ้ำ; หมุน token ทุกครั้ง; ใช้ token ที่มี `used_at` ซ้ำให้ยกเลิก session; ลบพร้อม session |
| `devices` | `user_id`, `platform`, `push_token_enc`, `last_seen_at` | platform: `android`, `ios` |
| `consents` | `user_id`, `purpose`, `version`, `granted_at`, `withdrawn_at` | เก็บประวัติ ไม่แก้ทับ |

### การป้องกัน

| ตาราง | คอลัมน์หลัก | กติกา |
|---|---|---|
| `inbound_numbers` | `phone_enc`, `phone_hash`, `provider`, `status` | เบอร์ของระบบที่รับสายโอน |
| `phone_lines` | `user_id`, `inbound_number_id`, `carrier`, `forwarding_status`, `verified_at` | หนึ่งเบอร์ต่อผู้ใช้ในเวอร์ชันแรก |
| `protection_settings` | `user_id` (PK), `mode`, `auto_call_enabled`, `paused_until`, `updated_at` | mode: `automatic`, `manual` |
| `trusted_contacts` | `user_id`, `name`, `relationship`, `phone_enc`, `phone_hash`, `priority`, `tested_at` | `(user_id, priority)` และ `(user_id, phone_hash)` ไม่ซ้ำ |
| `bypass_numbers` | `user_id`, `label`, `phone_enc`, `phone_hash` | `(user_id, phone_hash)` ไม่ซ้ำ |

ช่วงทดสอบใช้ `inbound_number_id` ละหนึ่งผู้ใช้ การใช้เบอร์ร่วมกันต้องรอผลว่าค่ายส่งข้อมูลเบอร์ที่โอนมาหรือไม่ จึงยังไม่ใส่ unique constraint ถาวร

### สายและเหตุการณ์ (ชั่วคราว)

ใช้คุมสายที่กำลังคุยและป้องกันคำสั่งซ้ำเท่านั้น ลบทั้งหมดตามหัวข้อ 5 และไม่รวมในข้อมูลสำรอง ยกเว้น `feedback_counts` และ `audit_logs`

| ตาราง | คอลัมน์หลัก | กติกา |
|---|---|---|
| `calls` | `user_id`, `provider_call_id`, `room_name`, `caller_enc`, `caller_hash`, `status`, `analysis_status`, `max_risk`, `started_at`, `answered_at`, `ended_at` | `provider_call_id` ไม่ซ้ำ; เบอร์ผู้โทรเป็น NULL ได้ |
| `risk_assessments` | `call_id`, `sequence`, `risk`, `tactics text[]`, `model`, `prompt_version`, `latency_ms` | `(call_id, sequence)` ไม่ซ้ำ; `tactics` เป็นรหัสที่กำหนดไว้เท่านั้น |
| `interventions` | `call_id`, `trigger`, `status`, `isolated_at`, `completed_at` | มีรายการที่ยังทำงานได้ครั้งละหนึ่งต่อสาย |
| `intervention_attempts` | `intervention_id`, `contact_id`, `attempt_no`, `status`, `provider_call_id`, `started_at`, `ended_at` | `(intervention_id, attempt_no)` ไม่ซ้ำ |
| `feedback_counts` | `day`, `verdict`, `count` | PK คือ `(day, verdict)`; ไม่มีรหัสผู้ใช้ สาย หรือเบอร์ |
| `audit_logs` | `actor_type`, `actor_id`, `action`, `target_id`, `metadata` | ห้ามมีเบอร์ บทสนทนา หรือผลวิเคราะห์ของสาย |

### ค่าสถานะ

| ฟิลด์ | ค่า |
|---|---|
| `calls.status` | `ringing`, `active`, `isolated`, `ended`, `missed`, `declined` |
| `calls.analysis_status` | `off`, `starting`, `active`, `stopped`, `unavailable` |
| `risk` | `unknown`, `low`, `medium`, `high`, `critical` |
| `forwarding_status` | `not_configured`, `testing`, `verified`, `failed`, `disabled` |
| `interventions.trigger` | `user`, `repeated_critical`, `no_response` |
| `interventions.status` | `countdown`, `isolating`, `calling`, `briefing`, `connected`, `completed`, `cancelled`, `failed` |
| `intervention_attempts.status` | `ringing`, `accepted`, `no_answer`, `busy`, `rejected`, `failed` |
| `feedback_counts.verdict` | `correct`, `incorrect` |

### รหัสพฤติกรรม (`tactics`)

`impersonate_authority`, `impersonate_relative`, `fear`, `urgency`, `secrecy`, `isolation`, `trust_building`, `money_request`, `credential_request`, `remote_access`, `investment_offer`

แอปแปลงรหัสเป็นข้อความไทย จึงไม่ต้องเก็บคำพูดจากสาย

## 4. Index เริ่มต้น

- `calls (user_id)` สำหรับหาสายที่กำลังใช้งาน
- `calls (ended_at)` สำหรับงานลบข้อมูล
- `trusted_contacts (user_id, priority)` มาจาก unique constraint
- `interventions (call_id)` แบบ unique เฉพาะสถานะที่ยังทำงาน
- Foreign key ทุกตัวที่ไม่ได้ขึ้นต้น index อื่น

## 5. ระยะเวลาเก็บข้อมูล (เสนอ)

| ข้อมูล | เก็บนานเท่าไร |
|---|---|
| เสียงและบทสนทนา | **ไม่เก็บ (ยืนยันแล้ว)** อยู่ในหน่วยความจำระหว่างสาย |
| สายและเหตุการณ์ | ไม่เก็บเป็นประวัติ ([ADR-0004](adr/0004-do-not-keep-call-history.md)) ลบภายใน 1 ชั่วโมงหลังจบสาย |
| รหัส OTP | ลบภายใน 24 ชั่วโมงหลังหมดอายุ |
| Audit log | 1 ปี รอความเห็นทางกฎหมาย |
| บัญชีที่ขอลบ | ลบข้อมูลภายใน 30 วัน และข้อมูลสำรองหมดอายุตามรอบ |

## 6. Migration

- ใช้ไฟล์ SQL ที่มีเลขลำดับ และห้ามแก้ไฟล์ที่ใช้งานแล้ว
- การลบคอลัมน์หรือตารางต้องได้รับอนุมัติและมีแผนสำรองข้อมูล
