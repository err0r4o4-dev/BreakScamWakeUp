# โหลดค่าจากไฟล์ที่อยู่นอก repo เข้า environment ของหน้าต่างนี้เท่านั้น
# ต้องรันแบบ dot-source เพื่อให้ค่าติดอยู่ในหน้าต่างเดิม:
#   . .\scripts\load-env.ps1
#   . .\scripts\load-env.ps1 -Path D:\keys\breakscam.env
# ไม่พิมพ์ค่าลับ ไม่เขียนค่าลงไฟล์ ไฟล์ต้องเป็นรูปแบบ KEY=value หนึ่งบรรทัดต่อหนึ่งตัวแปร
param(
    [string]$Path = (Join-Path $HOME '.secrets\breakscam.env')
)

function New-DevSecret {
    [Convert]::ToHexString([Security.Cryptography.RandomNumberGenerator]::GetBytes(24))
}

$loaded = @()
if (Test-Path -LiteralPath $Path) {
    foreach ($line in Get-Content -LiteralPath $Path) {
        if ($line -match '^\s*(?:export\s+)?([A-Za-z_][A-Za-z0-9_]*)\s*=\s*(.*?)\s*$') {
            $value = $Matches[2].Trim('"', "'")
            Set-Item -Path "env:$($Matches[1])" -Value $value
            $loaded += $Matches[1]
        }
    }
} else {
    Write-Warning "ไม่พบไฟล์ $Path จะตั้งเฉพาะค่าสำหรับพัฒนาที่สุ่มใหม่"
}

# ค่าที่ README ให้สุ่มใหม่ทุกรอบ ตั้งเมื่อยังไม่มีเท่านั้น
if (-not $env:APP_ENV) { $env:APP_ENV = 'development'; $loaded += 'APP_ENV' }
if (-not $env:LIVEKIT_API_KEY) { $env:LIVEKIT_API_KEY = 'devkey'; $loaded += 'LIVEKIT_API_KEY' }
if (-not $env:LIVEKIT_API_SECRET) { $env:LIVEKIT_API_SECRET = New-DevSecret; $loaded += 'LIVEKIT_API_SECRET' }
if (-not $env:DEV_USER_TOKEN) { $env:DEV_USER_TOKEN = New-DevSecret; $loaded += 'DEV_USER_TOKEN' }

Write-Host ('ตั้งแล้ว (เฉพาะชื่อ): ' + (($loaded | Sort-Object -Unique) -join ', '))
