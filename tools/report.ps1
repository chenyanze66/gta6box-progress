param([string]$Root = 'D:\Apps\Progress', [string]$Out = (Join-Path $env:USERPROFILE 'Desktop\GTA6Box-进度.html'))
$ErrorActionPreference = 'Stop'
$files = Get-ChildItem (Join-Path $Root 'metrics') -Filter '*.json' | Sort-Object Name -Descending | Select-Object -First 30
if (-not $files) { throw '没有指标数据，先跑 collect.ps1' }
$all = @($files | ForEach-Object { Get-Content $_.FullName -Raw -Encoding UTF8 | ConvertFrom-Json })
$latest = $all[0]
$first = $all[-1]
$daily = Get-ChildItem (Join-Path $Root 'daily') -Filter '*.md' | Sort-Object Name -Descending | Select-Object -First 3
$issues = @($latest.issues)

# 估算带宽消耗：每次发版 ≈ 客户端 68MB + 运行环境 130MB，按已更新设备数
$perDeviceMB = 198
$trafficGB = [math]::Round(($latest.updated * $perDeviceMB) / 1024, 1)

$rows = ($latest.deviceList | ForEach-Object {
  '<tr><td>' + $_.id + '</td><td>' + $_.host + '</td><td>' + $_.gpu + '</td><td>' + $_.payload + '</td><td>' + $_.client + '</td><td>' + $(if ($_.app) {'在线'} else {'离线'}) + '</td><td>' + [math]::Round($_.age/60,1) + ' 分钟前</td></tr>'
}) -join "`n"

$issueHtml = ($issues | ForEach-Object { '<li>' + $_ + '</li>' }) -join "`n"
if (-not $issueHtml) { $issueHtml = '<li>暂无</li>' }

$dailyHtml = ($daily | ForEach-Object { '<pre>' + (Get-Content $_.FullName -Raw -Encoding UTF8) + '</pre>' }) -join "`n"

$html = @"
<!doctype html><html lang='zh-CN'><head><meta charset='utf-8'><title>GTA6Box 进度</title>
<style>
body{background:#141415;color:#ededed;font-family:'Microsoft YaHei UI',system-ui;margin:0;padding:32px}
h1{font-size:22px;margin:0 0 4px}h2{font-size:15px;color:#a1a1a6;margin:32px 0 12px;font-weight:500}
.sub{color:#85858b;font-size:13px}
.kpi{display:flex;gap:12px;flex-wrap:wrap;margin-top:16px}
.card{background:#19191b;border:1px solid rgba(255,255,255,.08);border-radius:10px;padding:16px;min-width:150px}
.card .v{font-size:24px;font-variant-numeric:tabular-nums}.card .k{font-size:12px;color:#85858b}
table{width:100%;border-collapse:collapse;font-size:13px}
th,td{border-bottom:1px solid rgba(255,255,255,.08);padding:8px 10px;text-align:left}
th{color:#a1a1a6;font-weight:500;font-size:12px}
li{color:#e5484d;margin:4px 0}
pre{background:#19191b;border:1px solid rgba(255,255,255,.08);border-radius:8px;padding:12px;overflow:auto;font-size:12px;color:#a1a1a6}
</style></head><body>
<h1>GTA6Box 进度周报</h1>
<div class='sub'>生成时间：$((Get-Date).ToString('yyyy-MM-dd HH:mm'))　数据点：$($all.Count) 个（约 $([math]::Round(($all.Count*3))) 小时内）</div>
<div class='kpi'>
<div class='card'><div class='k'>当前版本</div><div class='v'>$($latest.latest)</div></div>
<div class='card'><div class='k'>覆盖率</div><div class='v'>$($latest.coverage)%</div></div>
<div class='card'><div class='k'>设备 / 在线</div><div class='v'>$($latest.devices) / $($latest.app_running)</div></div>
<div class='card'><div class='k'>失败设备</div><div class='v'>$($latest.failures)</div></div>
<div class='card'><div class='k'>本次流量估算</div><div class='v'>${trafficGB} GB</div></div>
</div>
<h2>钱花在哪</h2>
<div class='sub'>服务器固定成本（2C1.6G 云主机）+ 带宽。每次发版每个在线设备约消耗 198 MB。</div>
<div class='kpi'><div class='card'><div class='k'>已更新设备</div><div class='v'>$($latest.updated)</div></div>
<div class='card'><div class='k'>估算消耗</div><div class='v'>${trafficGB} GB</div></div>
<div class='card'><div class='k'>当前下载速度</div><div class='v'>$($latest.rate_kbps) KB/s</div></div></div>
<h2>需要关注</h2><ul>$issueHtml</ul>
<h2>设备明细</h2>
<table><thead><tr><th>设备</th><th>主机</th><th>显卡</th><th>运行环境</th><th>客户端</th><th>程序</th><th>最后心跳</th></tr></thead>
<tbody>$rows</tbody></table>
<h2>最近快照</h2>$dailyHtml
</body></html>
"@
$html | Set-Content $Out -Encoding UTF8
Write-Host ('已生成：' + $Out)
