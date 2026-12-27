# เปิดระบบสำหรับพัฒนาในเครื่องด้วยคำสั่งเดียว (ใช้บทสนทนาจำลองเท่านั้น)
#   .\scripts\dev-up.ps1                      LiveKit + API
#   .\scripts\dev-up.ps1 -Worker              เพิ่ม AI worker (ใช้เครดิต Deepgram และโควตา 9router เมื่อกดเริ่มวิเคราะห์)
#   .\scripts\dev-up.ps1 -Device emulator-5554  เพิ่มแอป Android (ดูชื่อด้วย adb devices)
#   .\scripts\dev-up.ps1 -Call                เพิ่มการสร้าง URL/token ฝั่งคนโทร (devcall)
#   .\scripts\dev-up.ps1 -Down                หยุด LiveKit (ปิดหน้าต่าง API/worker/แอปเอง)
# ต้องใช้ PowerShell 7 (pwsh) ค่าลับโหลดจาก scripts\load-env.ps1 และส่งต่อให้หน้าต่างลูกผ่าน environment
param(
    [switch]$Worker,
    [string]$Device,
    [switch]$Call,
    [switch]$Down
)

$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$compose = Join-Path $root 'infra\compose.yaml'

if ($Down) {
    docker compose -f $compose down
    Write-Host 'หยุด LiveKit แล้ว ปิดหน้าต่าง API, worker และแอปด้วยตัวเอง'
    return
}

& (Join-Path $PSScriptRoot 'load-env.ps1')

if ($Worker -and (-not $env:DEEPGRAM_API_KEY -or -not $env:NINEROUTER_API_KEY)) {
    throw 'ต้องมี DEEPGRAM_API_KEY และ NINEROUTER_API_KEY ใน .env ก่อนใช้ -Worker'
}

docker compose -f $compose up -d
if ($LASTEXITCODE -ne 0) { throw 'เปิด LiveKit ไม่สำเร็จ ตรวจว่า Docker Desktop เปิดอยู่' }

function Start-DevWindow([string]$Dir, [string]$Command) {
    $shell = if (Get-Command pwsh -ErrorAction SilentlyContinue) { 'pwsh' } else { 'powershell' }
    Start-Process $shell -WorkingDirectory (Join-Path $root $Dir) -ArgumentList '-NoExit', '-Command', $Command
}

Start-DevWindow 'backend' 'go run ./cmd/api'

if ($Worker) {
    Start-DevWindow 'ai-worker' 'uv sync; uv run python -m worker.main'
}

if ($Device) {
    # ใช้ single quote เพื่อให้หน้าต่างลูกอ่านค่า token เอง ไม่ฝังค่าลงใน command line ของหน้าต่างนี้
    Start-DevWindow 'mobile' ("foreach (`$p in 8080, 7880, 7881) { adb -s $Device reverse tcp:`$p tcp:`$p }; " +
        'flutter run -d ' + $Device + ' "--dart-define=DEV_USER_TOKEN=$env:DEV_USER_TOKEN"')
}

if ($Call) {
    Start-DevWindow 'backend' 'go run ./cmd/devcall'
}

Write-Host 'เปิดแล้ว: LiveKit (Docker) และหน้าต่างใหม่ตามที่เลือก API อาจใช้เวลาสักครู่กว่าจะพร้อม'
