# Mobile

แอป Flutter สำหรับ Android ตอนนี้ทำได้เฉพาะ Phase 2: รับสาย ปฏิเสธ คุย ปิดไมค์ เปิดลำโพง และวางสาย ใช้สำหรับพัฒนาเท่านั้น และ build แบบ release ไม่ได้

ยังไม่มี: การเข้าระบบจริง, การดังเมื่อแอปปิดหรืออยู่เบื้องหลัง, เสียงเรียกเข้า (มีแค่สั่น), การวิเคราะห์, การขอความช่วยเหลือ, แป้นตัวเลข และ iOS

## รันในเครื่อง

ต้องมี Flutter 3.50.3, Android SDK และ JDK 17 เปิด LiveKit และ API ตาม [backend/README.md](../backend/README.md) ก่อน แล้วใช้ค่าลับชุดเดียวกันในหน้าต่างนี้

ต่อโทรศัพท์ด้วย USB หรือเปิด emulator แล้วส่ง port กลับมาที่คอมพิวเตอร์ จึงไม่ต้องเปิดบริการออก LAN:

```powershell
cd mobile
foreach ($p in 8080, 7880, 7881) { adb -s <device> reverse tcp:$p tcp:$p }
flutter run -d <device> "--dart-define=DEV_USER_TOKEN=$env:DEV_USER_TOKEN"
```

`DEV_USER_TOKEN` ติดไปในไฟล์ APK, ไฟล์ใน `build/` และ command line ของ `flutter run` จึงห้ามแจกไฟล์เหล่านี้ และให้สร้างค่าใหม่เมื่อเริ่มรอบใหม่ ถ้า API อยู่ที่อื่นให้ส่ง `--dart-define=API_URL=...`

## คุยกันสองเครื่อง

เครื่องที่สองเล่นเป็นคนโทร ส่ง port แบบเดียวกันก่อน แล้วรันจากโฟลเดอร์ `mobile`:

```powershell
$call = go -C ../backend run ./cmd/devcall | ConvertFrom-Json
flutter run -d <device2> -t lib/dev_caller.dart "--dart-define=CALLER_URL=$($call.url)" "--dart-define=CALLER_TOKEN=$($call.token)"
```

ต้องเข้าห้องภายใน 5 นาที การ build ครั้งแรกอาจนานกว่านั้น ให้รันซ้ำอีกรอบเพื่อขอ token ใหม่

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
- ปิด log ของ LiveKit SDK เพราะเขียน URL ที่มี token ได้

ฟอนต์ใน `assets/fonts/` ใช้ SIL Open Font License
