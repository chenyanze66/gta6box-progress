param([switch]$NoPush, [string]$Root = 'D:\Apps\Progress')
$ErrorActionPreference = 'Stop'
$api = 'https://chuanpiao.ltd/gta6-ops-k7m3x9'
$tokFile = Join-Path $env:LOCALAPPDATA 'gta6-progress\token.txt'
$token = if (Test-Path $tokFile) { (Get-Content $tokFile -Raw).Trim() } else { '' }
if (-not $token) { throw '缺少 admin token（放在 ' + $tokFile + '）' }
$hdr = @{ 'X-Admin-Token' = $token }
function GetJson($path) { (curl.exe -s -H ('X-Admin-Token: ' + $token) ($api + $path)) | ConvertFrom-Json }

$now = Get-Date
$stamp = $now.ToString('yyyy-MM-dd')
$overview = GetJson '/api/overview'
$queue = GetJson '/api/admin/queue'
$devices = (GetJson '/api/admin/devices?size=100').items
$health = (curl.exe -s -o NUL -w '%{http_code}' 'https://chuanpiao.ltd/gta6/health')

# 问题清单
$issues = @()
foreach ($d in $devices) {
    if ($d.age -gt 3600) { $issues += ('离线 ' + [math]::Round($d.age/3600,1) + ' 小时：' + $d.id + ' (' + $d.host + ')') }
    if ($d.payload_ver -ne $overview.latest) { $issues += ('版本落后：' + $d.id + ' ' + $d.payload_ver + ' → ' + $overview.latest) }
}

$metrics = [pscustomobject]@{
    time = $now.ToString('o')
    health = $health
    latest = $overview.latest
    client_latest = $overview.client.version
    devices = $overview.devices
    updated = $overview.updated
    pending = $overview.pending
    coverage = $overview.coverage
    app_running = $overview.app_running
    failures = $overview.failures
    queue_owner = $queue.now
    queue = @($queue.items | ForEach-Object { [pscustomobject]@{ id = $_.id; ver = $_.ver; position = $_.position } })
    deviceList = @($devices | ForEach-Object { [pscustomobject]@{ id = $_.id; host = $_.host; gpu = $_.gpu; ram_mb = $_.ram_mb; payload = $_.payload_ver; client = $_.client_ver; app = $_.app_running; age = $_.age } })
    issues = $issues
}
$jsonPath = Join-Path $Root ('metrics\' + $stamp + '-' + $now.ToString('HHmm') + '.json')
$metrics | ConvertTo-Json -Depth 6 | Set-Content $jsonPath -Encoding UTF8

$md = @()
$md += '# ' + $stamp + ' ' + $now.ToString('HH:mm') + ' 进度快照'
$md += ''
$md += '- 最新版本：' + $overview.latest + '（客户端 ' + $overview.client.version + '）'
$md += '- 设备：' + $overview.devices + ' 台，已更新 ' + $overview.updated + '，覆盖率 ' + $overview.coverage + '%'
$md += '- 在线 ' + $overview.app_running + ' 台，失败 ' + $overview.failures + ' 台'
$md += '- 名额占用：' + $(if ($queue.now) { $queue.now } else { '空闲' })
if ($issues.Count) { $md += '- 问题：'; $issues | ForEach-Object { $md += '  - ' + $_ } } else { $md += '- 问题：无' }
$mdPath = Join-Path $Root ('daily\' + $stamp + '.md')
$md -join "`n" | Add-Content -Path $mdPath -Encoding UTF8
Write-Host ('已采集：' + $jsonPath)

if (-not $NoPush) {
    Set-Location $Root
    git add -A
    git -c user.email=progress@local -c user.name=progress commit -q -m ('metrics: ' + $stamp + ' ' + $now.ToString('HH:mm') + ' 快照') 2>$null
    git push origin main 2>&1 | Out-Null
}
