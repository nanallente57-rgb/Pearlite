# 測試打包好的 Windows 版：windows\tests\run.ps1 <解壓縮後的 Pearlite 資料夾> <結果資料夾> [要測的部分]
# 部分：engine、backend、ui-zh-Hant、ui-zh-Hans、ui-en；不寫就全部測。各部分互不相干，可以分開同時跑
param([string]$App, [string]$Out, [string[]]$Parts = @('engine', 'backend', 'ui-zh-Hant', 'ui-zh-Hans', 'ui-en'))
$ErrorActionPreference = 'Stop'
$env:PYTHONUTF8 = '1'
[Console]::OutputEncoding = [Text.Encoding]::UTF8
$Root = Split-Path (Split-Path $PSScriptRoot -Parent) -Parent
$App = (Resolve-Path $App).Path
New-Item $Out -ItemType Directory -Force | Out-Null
$Out = (Resolve-Path $Out).Path
$Work = Join-Path $env:TEMP ('Pearlite 測試 ' + [Guid]::NewGuid().ToString('N').Substring(0, 6))
New-Item $Work -ItemType Directory | Out-Null
$Py = Join-Path $App 'python\python.exe'
$Failed = @()

$env:MPLBACKEND = 'Agg'; $env:MPLCONFIGDIR = Join-Path $Work 'fonts'; $env:PEARLITE_DATA = Join-Path $Work 'd1'; $env:PEARLITE_CACHE = Join-Path $Work 'c1'
New-Item $env:PEARLITE_DATA, $env:PEARLITE_CACHE, (Join-Path $Work 'cmd') -ItemType Directory | Out-Null
# 1. 引擎：每一種圖、每個開關和選項
if ($Parts -contains 'engine') {
& $Py -X utf8 (Join-Path $Root 'tests\render_all.py') $App (Join-Path $Out 'render.json') --fuzz 2>&1 | Tee-Object (Join-Path $Out 'engine.txt')
if ($LASTEXITCODE -or (Get-Content (Join-Path $Out 'render.json') -Raw -Encoding utf8 | ConvertFrom-Json).errors.Count) { $Failed += 'engine' }
}
# 2. 匯入、四種格式的匯出；後端：加密、資源回收筒、範本程式
if ($Parts -contains 'backend') {
& $Py -X utf8 (Join-Path $Root 'tests\commands.py') $App (Join-Path $Work 'cmd') 2>&1 | Tee-Object (Join-Path $Out 'commands.txt')
if ($LASTEXITCODE) { $Failed += 'commands' }
& $Py -X utf8 (Join-Path $PSScriptRoot 'backend_test.py') $App (Join-Path $Work 'd2') 2>&1 | Tee-Object (Join-Path $Out 'backend.txt')
if ($LASTEXITCODE) { $Failed += 'backend' }
}
# 3. 真的打開視窗，照使用者的操作走一遍
foreach ($lang in $Parts | Where-Object { $_ -like 'ui-*' } | ForEach-Object { $_.Substring(3) }) {
    $o = Join-Path $Out $lang
    $env:PEARLITE_DATA = Join-Path $Work "資料 $lang"; $env:PEARLITE_CACHE = Join-Path $Work "快取 $lang"
    New-Item $env:PEARLITE_DATA -ItemType Directory | Out-Null
    Set-Content (Join-Path $env:PEARLITE_DATA 'settings.json') "{`"language`": `"$lang`"}" -Encoding ascii
    $p = Start-Process (Join-Path $App 'Pearlite.exe') @('--test', ('"' + (Join-Path $PSScriptRoot 'ui_test.js') + '"'), ('"' + $o + '"')) -PassThru
    $null = $p.Handle
    if (-not $p.WaitForExit(900000)) { $p.Kill(); $Failed += "ui $lang (timeout)" } elseif ($p.ExitCode) { $Failed += "ui $lang ($($p.ExitCode))" }
    foreach ($f in 'ui-results.json', 'host-error.txt') { if (Test-Path (Join-Path $o $f)) { Write-Host "--- $lang $f"; Get-Content (Join-Path $o $f) -Encoding utf8 } }
    Get-Content (Join-Path $env:PEARLITE_CACHE 'log.txt') -Encoding utf8 -ErrorAction SilentlyContinue | Set-Content (Join-Path $o 'log.txt') -Encoding utf8
}
Start-Sleep 3
if (Get-Process python -ErrorAction SilentlyContinue | Where-Object { $_.Path -eq $Py }) { $Failed += 'python left running' }
if ($Failed) { Write-Host "FAILED: $($Failed -join '; ')"; Set-Content (Join-Path $Out 'FAILED.txt') ($Failed -join "`n"); exit 1 }
Write-Host 'ALL PASSED'
