# 測試打包好的 Windows 版：windows\tests\run.ps1 <解壓縮後的 Pearlite 資料夾> <結果資料夾> [要測的部分]
# 部分：engine、backend、templates-<語言>（每種範本的每個開關）、ui-<語言>（其他操作），語言＝zh-Hant、zh-Hans、en；
#       ocr-<Windows 的語言>（內建識圖考試，那個語言要裝好「光學字元辨識」）；不寫就全部測。各部分互不相干，可以分開同時跑
param([string]$App, [string]$Out, [string[]]$Parts = @('engine', 'backend', 'ui-zh-Hant', 'ui-zh-Hans', 'ui-en', 'templates-zh-Hant', 'templates-zh-Hans', 'templates-en', 'ocr-en-US'), [int]$Seed = 84)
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
    $null = & $Py -X utf8 -c 'import matplotlib.pyplot'                 # 字體清單先建好，下面四份才不會同時建
    $Jobs = 1..4 | ForEach-Object {
        Start-Process $Py @('-X', 'utf8', ('"' + (Join-Path $Root 'tests\render_all.py') + '"'), ('"' + $App + '"'), ('"' + (Join-Path $Out "render-$_.json") + '"'), '--fuzz', '--shard', "$_/4") -NoNewWindow -PassThru -RedirectStandardOutput (Join-Path $Out "engine-$_.txt") -RedirectStandardError (Join-Path $Out "engine-$_-err.txt")
    }
    $Jobs | ForEach-Object { $null = $_.Handle }
    $Jobs | ForEach-Object { $_.WaitForExit() }
    foreach ($i in 1..4) {
        Get-Content (Join-Path $Out "engine-$i.txt"), (Join-Path $Out "engine-$i-err.txt") -Encoding utf8
        if ($Jobs[$i - 1].ExitCode -or (Get-Content (Join-Path $Out "render-$i.json") -Raw -Encoding utf8 | ConvertFrom-Json).errors.Count) { $Failed += "engine $i" }
    }
}
# 2. 匯入、四種格式的匯出；後端：加密、資源回收筒、範本程式
if ($Parts -contains 'backend') {
& $Py -X utf8 (Join-Path $Root 'tests\commands.py') $App (Join-Path $Work 'cmd') 2>&1 | Tee-Object (Join-Path $Out 'commands.txt')
if ($LASTEXITCODE) { $Failed += 'commands' }
& $Py -X utf8 (Join-Path $PSScriptRoot 'backend_test.py') $App (Join-Path $Work 'd2') 2>&1 | Tee-Object (Join-Path $Out 'backend.txt')
if ($LASTEXITCODE) { $Failed += 'backend' }
}
# 3. 真的打開視窗，照使用者的操作走一遍
foreach ($part in $Parts | Where-Object { $_ -match '^(ui|templates)-' }) {
    $env:PEARLITE_TEST_PART, $lang = $part -split '-', 2
    $o = Join-Path $Out $part
    New-Item (Join-Path $o 'saved') -ItemType Directory -Force | Out-Null
    $env:PEARLITE_DATA = Join-Path $Work "資料 $part"; $env:PEARLITE_CACHE = Join-Path $Work "快取 $part"
    New-Item $env:PEARLITE_DATA -ItemType Directory | Out-Null
    Set-Content (Join-Path $env:PEARLITE_DATA 'settings.json') "{`"language`": `"$lang`"}" -Encoding ascii
    $p = Start-Process (Join-Path $App 'Pearlite.exe') @('--test', ('"' + (Join-Path $PSScriptRoot 'ui_test.js') + '"'), ('"' + $o + '"')) -PassThru
    $null = $p.Handle
    if (-not $p.WaitForExit(420000)) {
        # 卡住了：拍下整個畫面再結束
        Add-Type -AssemblyName System.Windows.Forms, System.Drawing
        $b = [Windows.Forms.Screen]::PrimaryScreen.Bounds; $m = New-Object Drawing.Bitmap $b.Width, $b.Height
        [Drawing.Graphics]::FromImage($m).CopyFromScreen($b.Location, [Drawing.Point]::Empty, $b.Size); $m.Save((Join-Path $o 'stuck.png'))
        $p.Kill(); $Failed += "$part (timeout)"
    } elseif ($p.ExitCode) { $Failed += "$part ($($p.ExitCode))" }
    foreach ($f in 'ui-results.json', 'host-error.txt') { if (Test-Path (Join-Path $o $f)) { Write-Host "--- $part $f"; Get-Content (Join-Path $o $f) -Encoding utf8 } }
    foreach ($d in 'Library', 'Projects', 'images') { Copy-Item (Join-Path $env:PEARLITE_DATA $d) (Join-Path $o "saved\$d") -Recurse -ErrorAction SilentlyContinue }      # 存下來的圖：拿回 Mac 上確認兩邊通用
    Copy-Item (Join-Path $env:PEARLITE_CACHE 'log.txt'), (Join-Path $env:PEARLITE_CACHE 'host.txt') $o -ErrorAction SilentlyContinue
}
# 4. 內建識圖：29 張固定考題＋40 張隨機考題，整理成表格後和標準答案逐格比
foreach ($part in $Parts | Where-Object { $_ -like 'ocr-*' }) { foreach ($set in 'cases', 'random') {
    $o = Join-Path $Out "$part\$set"; $q = Join-Path $Work $set
    New-Item $o -ItemType Directory -Force | Out-Null
    if ($set -eq 'cases') { & $Py -X utf8 (Join-Path $Root 'tests\ocr\make_cases.py') $q } else { & $Py -X utf8 -c "import sys, runpy; sys.path.insert(0, sys.argv[1]); p = sys.argv[1] + '/make_random.py'; sys.argv = [p, *sys.argv[2:]]; runpy.run_path(p, run_name='__main__')" (Join-Path $Root 'tests\ocr') $q $Seed 40 }
    $env:PEARLITE_TEST_DATA = Join-Path $Work 'files.json'; $env:PEARLITE_OCR_LANG = $part.Substring(4)
    [IO.File]::WriteAllText($env:PEARLITE_TEST_DATA, (ConvertTo-Json @((Get-ChildItem $q -Filter *.png).FullName)))
    $p = Start-Process (Join-Path $App 'Pearlite.exe') @('--test', ('"' + (Join-Path $PSScriptRoot 'ocr_test.js') + '"'), ('"' + $o + '"')) -PassThru
    $null = $p.Handle
    if (-not $p.WaitForExit(300000)) { $p.Kill(); $Failed += "$part (timeout)" } elseif ($p.ExitCode) { $Failed += "$part ($($p.ExitCode))" }
    & $Py -X utf8 (Join-Path $PSScriptRoot 'ocr_score.py') $App $q (Join-Path $o 'data.json') 2>&1 | Tee-Object (Join-Path $o 'score.txt')
    if ($LASTEXITCODE) { $Failed += "$part score" }
    Copy-Item (Join-Path $env:PEARLITE_CACHE 'host.txt') $o -ErrorAction SilentlyContinue
} }
Start-Sleep 3
if (Get-Process python -ErrorAction SilentlyContinue | Where-Object { $_.Path -eq $Py }) { $Failed += 'python left running' }
if ($Failed) { Write-Host "FAILED: $($Failed -join '; ')"; Set-Content (Join-Path $Out 'FAILED.txt') ($Failed -join "`n"); exit 1 }
Write-Host 'ALL PASSED'
