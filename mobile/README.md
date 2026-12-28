# Mobile

แอป Flutter สำหรับ Android ตอนนี้ทำได้: รับสาย ปฏิเสธ คุย ปิดไมค์ เปิดลำโพง วางสาย เริ่มและหยุดวิเคราะห์ เตือนเมื่อเสี่ยงสูง และขอความช่วยเหลือจากญาติจำลอง ใช้สำหรับพัฒนาเท่านั้น และ build แบบ release ไม่ได้

ยังไม่มี: การเข้าระบบจริง, การดังเมื่อแอปปิดหรืออยู่เบื้องหลัง, เสียงเรียกเข้า (มีแค่สั่น), การโทรหาญาติจริงและอัตโนมัติ, เสียง briefing, แป้นตัวเลข และ iOS

## รันในเครื่อง

ต้องมี Flutter 3.50.3, Android SDK และ JDK 17 เปิด LiveKit และ API ตาม [คู่มือ Docker Compose](../README.md#รันในเครื่องด้วย-docker-compose) หรือ [backend/README.md](../backend/README.md) ก่อน แล้วใช้ค่าลับชุดเดียวกันในหน้าต่างนี้

ต่อโทรศัพท์ด้วย USB หรือเปิด emulator แล้วส่ง port กลับมาที่คอมพิวเตอร์ จึงไม่ต้องเปิดบริการออก LAN:

```powershell
cd mobile
foreach ($p in 8080, 7880, 7881) { adb -s <device> reverse tcp:$p tcp:$p }
flutter run -d <device>
```

เมื่อไม่ส่ง `DEV_USER_TOKEN` แอปจะเปิดหน้าเข้าสู่ระบบ (ต้องตั้ง `JWT_SECRET`, `DEV_LOGIN_PHONE` และ `DEV_OTP_CODE` ฝั่ง backend ตาม [backend/README.md](../backend/README.md)) token จะเก็บไว้ในหน่วยความจำเท่านั้น ปิดแอปแล้วต้องเข้าสู่ระบบใหม่

หากต้องการข้ามหน้าเข้าสู่ระบบระหว่างพัฒนา ให้ส่ง `DEV_USER_TOKEN`:

```powershell
flutter run -d <device> "--dart-define=DEV_USER_TOKEN=$env:DEV_USER_TOKEN"
```

`DEV_USER_TOKEN` ติดไปในไฟล์ APK, ไฟล์ใน `build/` และ command line ของ `flutter run` จึงห้ามแจกไฟล์เหล่านี้ และให้สร้างค่าใหม่เมื่อเริ่มรอบใหม่ ถ้า API อยู่ที่อื่นให้ส่ง `--dart-define=API_URL=...`

## คุยกันสองเครื่อง

เครื่องที่สองเล่นเป็นคนโทร ส่ง port แบบเดียวกันก่อน แล้วรันจากโฟลเดอร์ `mobile`:

หากเปิด Backend ด้วย Docker Compose:

```powershell
$call = docker compose -f ../compose.yaml exec -T backend /usr/local/bin/devcall | ConvertFrom-Json
flutter run -d <device2> -t lib/dev_caller.dart "--dart-define=CALLER_URL=$($call.url)" "--dart-define=CALLER_TOKEN=$($call.token)"
```

หากรัน Go บนเครื่องโดยตรง:

```powershell
$call = go -C ../backend run ./cmd/devcall | ConvertFrom-Json
flutter run -d <device2> -t lib/dev_caller.dart "--dart-define=CALLER_URL=$($call.url)" "--dart-define=CALLER_TOKEN=$($call.token)"
```

ต้องเข้าห้องภายใน 5 นาที การ build ครั้งแรกอาจนานกว่านั้น ให้รันซ้ำอีกรอบเพื่อขอ token ใหม่

## ขอความช่วยเหลือ (ต้องมี 3 เครื่อง)

รัน API ด้วย `DEV_CONTACT_TOKEN` (ดู [backend/README.md](../backend/README.md)) เครื่องที่สามเล่นเป็นญาติ:

```powershell
flutter run -d <device3> -t lib/dev_contact.dart "--dart-define=DEV_CONTACT_TOKEN=$env:DEV_CONTACT_TOKEN"
```

เมื่อผู้ใช้กด "ออกจากสายและโทรหา…" เครื่องญาติจะแสดงสายเข้า กดรับแล้วกด "กด 1" ผู้ใช้จึงได้ยินญาติ และคนโทรเดิมไม่ได้ยินผู้ใช้ตั้งแต่ตอนกด ยังไม่ได้ทดสอบบนอุปกรณ์จริง

## ทดสอบ

```powershell
dart format --output=none --set-exit-if-changed lib test
flutter analyze
flutter test
```

## พฤติกรรมของแอป

- ถาม API ทุก 1 วินาทีว่ามีสายไหม เพราะยังไม่มี push
- ขอไมโครโฟนก่อนรับสาย ถ้าไม่อนุญาต สายจะยังดังต่อ
- วางสายแล้วแอปหยุดส่งเสียงทันที แม้ติดต่อ API ไม่ได้ แล้วแจ้ง API ซ้ำจนสำเร็จ ถ้าวางระหว่างกำลังเข้าห้อง การออกจากห้องอาจช้ากว่านั้น
- ปิดไมค์แล้วเสียงถูกตัดทันที บน emulator Android หยุดอัดเสียงระหว่างปิดไมค์ด้วย ยังไม่ได้ตรวจบนเครื่องจริง
- รับสายเดียวกันจากอีกเครื่อง เครื่องแรกจะหยุด ยกเว้นเครื่องแรกเน็ตหลุดอยู่ เมื่อเน็ตกลับมาอาจแย่งสายคืน
- API ล่มระหว่างสาย เสียงยังคุยต่อได้ ถ้าหลุดจากห้อง แอปลองกลับเข้าไปไม่เกิน 5 ครั้ง
- ถ้าสายจบไประหว่างที่สัญญาณหลุด แอปแจ้งว่าสายจบเมื่อถาม API ได้ ไม่ค้างที่ "กำลังเชื่อมต่อใหม่"
- สลับไปแอปอื่น กดย้อนกลับ หรือปิดหน้าจอระหว่างคุย คนโทรยังได้ยิน เพราะมี foreground service (`CallService`) และการแจ้งเตือน "กำลังคุยสาย" ตลอดสาย การแจ้งเตือนไม่แสดงเบอร์ ถ้าไม่อนุญาตการแจ้งเตือนก็ยังคุยได้
- แสดงว่า AI กำลังฟังเมื่อ backend ยืนยันแล้วเท่านั้น ถ้าติดต่อ API ไม่ได้ แสดงว่าตรวจสอบไม่ได้
- ถึงระดับ HIGH สั่นหนึ่งชุด ส่วน CRITICAL สั่นซ้ำจนกด "คุยต่อ" หรือวางสาย ออกแบบให้สั่นแม้ปิดหน้าจอ แต่ยังไม่ได้ทดสอบบนอุปกรณ์
- ปัดแอปทิ้งระหว่างคุย ไมค์หยุดทันที แต่สายยังค้างจนคนโทรวาง หรือผู้ใช้เปิดแอปมากดกลับเข้าสายหรือวางสาย
- ปุ่ม "โทรสายด่วน 1441" และ "โทร 191" เปิดแป้นโทรของเครื่องพร้อมเลขที่กรอกไว้ ผู้ใช้ต้องกดโทรเอง แอปส่งได้เฉพาะสองเบอร์นี้ ยังไม่ได้ลองบนเครื่อง
- ปิด log ของ LiveKit SDK เพราะเขียน URL ที่มี token ได้

ฟอนต์ใน `assets/fonts/` ใช้ SIL Open Font License
