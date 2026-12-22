# 打包 Windows 版：做出一個解壓縮就能用的資料夾（Python、繪圖引擎、介面、範例都在裡面）
# 用法（在 Windows 的 PowerShell 裡）：powershell -ExecutionPolicy Bypass -File windows\build.ps1
#   結果在 build.noindex\windows\Pearlite，壓縮檔是旁邊的 Pearlite-<版本>-windows-x64.zip
# 需要：.NET SDK 8 以上、任何版本的 Python 3（只用來下載套件）、網路
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
$Root = Split-Path $PSScriptRoot -Parent
$Win = $PSScriptRoot
$Out = Join-Path $Root 'build.noindex\windows'
$App = Join-Path $Out 'Pearlite'
$PyVersion = '3.14.2'
function Run { param([string]$Exe, [string[]]$A) & $Exe @A; if ($LASTEXITCODE) { throw "$Exe failed ($LASTEXITCODE)" } }

if (Test-Path $App) { Remove-Item $App -Recurse -Force }
New-Item $App -ItemType Directory -Force | Out-Null

# 1. Python：python.org 的可攜版＋套件（下載過就不再下載）
$Py = Join-Path $App 'python'
$Zip = Join-Path $Out "python-$PyVersion-embed-amd64.zip"
if (-not (Test-Path $Zip)) { Invoke-WebRequest "https://www.python.org/ftp/python/$PyVersion/python-$PyVersion-embed-amd64.zip" -OutFile $Zip }
Expand-Archive $Zip $Py
$Sig = Get-AuthenticodeSignature (Join-Path $Py 'python.exe')
if ($Sig.Status -ne 'Valid' -or $Sig.SignerCertificate.Subject -notmatch 'Python Software Foundation') { throw "python.exe signature: $($Sig.Status) $($Sig.SignerCertificate.Subject)" }
$Site = Join-Path $Py 'site-packages'
Run python @('-m', 'pip', 'install', '--disable-pip-version-check', '--no-deps', '--no-compile', '--only-binary=:all:', '--platform', 'win_amd64',
    '--python-version', '3.14', '--implementation', 'cp', '--target', $Site, '-r', (Join-Path $Win 'requirements.txt'))
# 只從這個資料夾找模組，不碰使用者自己裝的 Python
Set-Content (Join-Path $Py 'python314._pth') "python314.zip`r`n.`r`nsite-packages`r`n" -Encoding ascii
Get-ChildItem $Site -Recurse -Directory | Where-Object { $_.Name -in 'tests', 'sample_data', '__pycache__' -or $_.FullName -eq (Join-Path $Site 'bin') } | Sort-Object { $_.FullName.Length } -Descending | ForEach-Object { if (Test-Path $_.FullName) { Remove-Item $_.FullName -Recurse -Force } }
Get-ChildItem $Site -Recurse -File -Include *.pyi, *.pxd, *.h, *.c, *.lib, *.a | Remove-Item -Force

# 套件需要的 C++ 執行階段：乾淨的 Windows 不一定有，把它放在 python.exe 旁邊
$Plain = Get-ChildItem $Site -Recurse -Include *.pyd, *.dll | Where-Object { [Text.Encoding]::ASCII.GetString([IO.File]::ReadAllBytes($_.FullName)) -match '(?i)[^\w-]msvcp140\.dll' }
if ($Plain) {
    Write-Host "needs msvcp140.dll: $($Plain.Name -join ', ')"
    foreach ($n in 'msvcp140.dll', 'msvcp140_1.dll', 'msvcp140_2.dll') { $f = Join-Path $env:SystemRoot "System32\$n"; if (Test-Path $f) { Copy-Item $f $Py } }
}

# 2. 外殼程式
Run dotnet @('build', (Join-Path $Win 'host\Pearlite.csproj'), '-c', 'Release', '-nologo', '-v', 'minimal', '-o', (Join-Path $Out 'host'))
$HostOut = Join-Path $Out 'host'
Copy-Item (Join-Path $HostOut 'Pearlite.exe'), (Join-Path $HostOut 'Pearlite.exe.config') $App
Get-ChildItem $HostOut -Filter *.dll | Where-Object { $_.Name -notlike '*Wpf*' } | Copy-Item -Destination $App
$Loader = Get-ChildItem $HostOut -Recurse -Filter WebView2Loader.dll | Where-Object { $_.FullName -match 'x64' } | Select-Object -First 1
if ($Loader) { Copy-Item $Loader.FullName $App -Force }
if (-not (Test-Path (Join-Path $App 'WebView2Loader.dll'))) { throw 'WebView2Loader.dll is missing' }

# 3. 引擎、介面、範例、手冊、授權
foreach ($d in 'engine', 'templates', 'backend', 'ui') { New-Item (Join-Path $App $d) -ItemType Directory | Out-Null }
Copy-Item (Join-Path $Root 'engine\*.py') (Join-Path $App 'engine')
Copy-Item (Join-Path $Root 'templates\[0-9][0-9]_*.py') (Join-Path $App 'templates')
Copy-Item (Join-Path $Win 'backend\*.py') (Join-Path $App 'backend')
Copy-Item (Join-Path $Win 'ui\*') (Join-Path $App 'ui') -Recurse
Copy-Item (Join-Path $Root 'data') (Join-Path $App 'data') -Recurse
Copy-Item (Join-Path $Root 'figkit.py'), (Join-Path $Root 'paper.mplstyle'), (Join-Path $Root 'LICENSE'), (Join-Path $Root 'THIRD_PARTY_LICENSES.md'), (Join-Path $Win 'manual\*.html') $App
$Nuget = if ($env:NUGET_PACKAGES) { $env:NUGET_PACKAGES } else { Join-Path $env:USERPROFILE '.nuget\packages' }
Get-ChildItem (Join-Path $Nuget 'microsoft.web.webview2') -Recurse -Filter LICENSE.txt | Select-Object -First 1 | Copy-Item -Destination (Join-Path $App 'WebView2-LICENSE.txt')

# 4. 先編好 .pyc（開得比較快）；記在裡面的路徑用 Pearlite\…，不留這台電腦的資料夾
$Exe = Join-Path $Py 'python.exe'
foreach ($d in 'python\site-packages', 'engine', 'backend', 'templates', 'figkit.py') { & $Exe -m compileall -q -j 0 -s $App -p Pearlite --invalidation-mode unchecked-hash (Join-Path $App $d) | Out-Null }
Run $Exe @('-B', '-c', 'import sys, matplotlib.pyplot, pandas, numpy, openpyxl, PIL.Image, ssl; print(sys.version)')

# 5. 壓縮
$Version = [Diagnostics.FileVersionInfo]::GetVersionInfo((Join-Path $App 'Pearlite.exe')).ProductVersion -replace '\+.*', ''
$Pack = Join-Path $Out "Pearlite-$Version-windows-x64.zip"
if (Test-Path $Pack) { Remove-Item $Pack }
Add-Type -AssemblyName System.IO.Compression.FileSystem
[IO.Compression.ZipFile]::CreateFromDirectory($App, $Pack, [IO.Compression.CompressionLevel]::Optimal, $true)
Write-Host ("{0}  {1:N0} MB  SHA-256 {2}" -f (Split-Path $Pack -Leaf), ((Get-Item $Pack).Length / 1MB), (Get-FileHash $Pack -Algorithm SHA256).Hash.ToLower())
