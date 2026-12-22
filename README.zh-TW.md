<p align="center"><img src="docs/images/icon.png" width="128" alt="Pearlite 圖示"></p>

<h1 align="center">Pearlite</h1>

<p align="center"><b>從電鏡照片、EDS 線掃，到一張完整的論文組圖。</b><br>
線掃對齊照片，比例尺自動讀取，拼圖自動對齊。免費，全中文，不用學 Origin。</p>

<p align="center">
  <a href="../../releases/latest"><b>下載 Mac 版</b></a> · macOS 26 以上 · Apple 晶片<br>
  <a href="../../releases/latest"><b>下載 Windows 測試版</b></a> · Windows 10、11 · 64 位元<br>
  中文介面 · 免費
</p>

<p align="center"><a href="README.md">English</a> · 繁體中文 · <a href="README.zh-CN.md">简体中文</a></p>

<p align="center"><img src="docs/images/zh-TW/scan-to-figure.gif" width="820" alt="一張電鏡照片和一個 EDS 線掃檔，變成一張組圖：自動分區、掃描線吸附到分層、拼圖對齊"></p>

<p align="center"><i>真實數據：Nb₃Sn 超導線材的截面，來自 <a href="https://doi.org/10.5281/zenodo.3362837">Pantsyrny、Moros、Eisterer</a>，CC BY 4.0。</i></p>

## 從電鏡到論文圖

- **直接用你手上的檔案。** FEI／Thermo、Zeiss、Tescan、Hitachi、JEOL 的照片，自動讀出比例，並去掉下方的資訊列。線掃支援 EDAX 的 `.csv` 和 `.xls`；其他軟體的，貼上或匯入表格就行。
- **自動分區。** 依成分變化分出各個區域，名稱和邊界都能再改。
- **掃描線會自己吸附。** 長度照照片的比例自動設好，拖到附近，區域交界就會吸附到照片上的分層。照片上已經畫好的掃描線，也會直接找到。
- **同一個距離軸。** 照片和每個元素共用同一個距離軸，放進組圖也一樣。

## 拼在一起，自動對齊

把圖表和照片拼成一張，座標軸會自動對齊，同倍率的照片會用一樣的比例尺，標號也自動加好。改了其中一張，拼版會跟著更新。

![同樣四張圖，自己貼在一起和用 Pearlite 拼的對照](docs/images/zh-TW/auto-align.png)

一篇論文的圖可以放進同一個專案：自動編號、一次匯出，投稿前還能檢查字太小、線太細、照片解析度不足和重複使用的照片。

## 截圖就能匯入

<p align="center"><img src="docs/images/zh-TW/screenshot-to-figure.gif" width="720" alt="框選螢幕上的表格，數據自動填好，圖就出來了"></p>

框選螢幕上的表格就好，Excel、PDF、論文裡的都可以。Pearlite 讀出數字，讓你核對後匯入，圖就畫好了。用的是系統內建的文字辨識，不用連網。

也可以從 Excel 或 Origin 直接貼上，或拖入 CSV、Excel、`.xy` 檔。

## 簡單好上手

- **不用學龐大的軟體。** Origin、SigmaPlot 功能很多，也要花時間學。Pearlite 只專心做論文圖：選一種圖，放入數據，匯出。
- **不用看懂英文。** 介面和使用手冊都是繁體中文。
- **Mac 和 Windows 都能用。** Origin 是 Windows 軟體，在 Mac 上要[先裝虛擬機和 Windows](https://docs.originlab.com/quick-help/install-origin-on-mac-m1/)。Pearlite 有原生的 Mac App，也有 Windows 測試版。
- **免費。** 不用買授權，原始碼公開。

![用 Pearlite 打開一張 XRD 圖，介面全是中文](docs/images/zh-TW/app.png)

## 圖上哪裡要改，就點哪裡

標題、刻度、圖例都能直接在圖上改。上標、下標和希臘字母的打法和 Word 一樣。

<p align="center"><img src="docs/images/zh-TW/click-to-edit.gif" width="620" alt="點軸標題、改字，圖跟著更新"></p>

## 14 種圖

XRD、XPS、差熱、折線、直條、雷達、文獻對比等等。

![14 種圖，全部用內建的示範數據](docs/images/zh-TW/figure-types.png)

**曲線擬合。** 線性、多項式、指數、冪函數和對數，方程式和 R² 直接寫在圖上。

## 照期刊的規格

內建 ACS、Nature、Elsevier、RSC、Wiley 的欄寬和子圖標號格式。換期刊時，整張圖一起跟著變。

![同一張拼版，ACS 和 Nature 的版本](docs/images/zh-TW/journals.png)

字型、刻度和線寬一開始就是論文的樣子，不用一項一項調。

![同一組 XRD 數據，matplotlib 預設畫法和 Pearlite 的對照](docs/images/zh-TW/before-after.png)

## 三步上手

1. 選一種圖。打開時帶著示範數據，方便看格式。
2. 放入數據：框選螢幕上的表格、貼上，或拖入檔案。
3. 匯出 PDF、SVG、TIFF（600 dpi）或 PNG。

## 安裝

### Mac

1. 從 [Releases](../../releases/latest) 下載 `Pearlite.zip`，解壓縮後把 Pearlite 拖到「應用程式」。
2. 打開它。第一次會被 macOS 擋下，因為這個 App 沒有經過蘋果公證。到「系統設定 › 隱私權與安全性」按「強制打開」。[蘋果的說明在這裡。](https://support.apple.com/zh-tw/102445)

### Windows（測試版）

> Windows 版只在 GitHub 的 Windows 電腦上自動測試過，還沒有人在自己的電腦上實際用過。遇到問題請[回報](../../issues)。

1. 從 [Releases](../../releases/latest) 下載名稱有 `windows` 的壓縮檔，**整個解壓縮**到想放的位置。
2. 打開資料夾裡的 `Pearlite.exe`。第一次會出現「Windows 已保護您的電腦」，因為這個程式沒有購買簽章。按「其他資訊」，再按「仍要執行」。

和 Mac 版的差別：沒有選單列小工具，也不能換 App 圖示。截圖匯入用的是 Windows 內建的文字辨識，準確度比 Mac 版低，匯入前請核對數字。Windows 的語言要有 English，數字才讀得準。其他功能相同，圖庫檔案兩邊通用。

兩個版本都不用另外安裝東西，Python 和需要的套件都在裡面。

## 數據留在你的電腦

Pearlite 可以離線使用。圖都存在自己的電腦：Mac 在 `~/Library/Application Support/Pearlite`，Windows 在 `%APPDATA%\Pearlite`。

只有一個例外，而且預設是關閉的：辨識截圖裡的表格時，可以不用系統內建的文字辨識，改用自己的 AI 模型。這時截圖會傳送到你選擇的服務。

## 從原始碼建立

需要 Xcode Command Line Tools 和 [python.org 的 Python 3.14](https://www.python.org/downloads/macos/)。

```bash
python3.14 -m venv .venv && .venv/bin/pip install -r requirements.txt
zsh build.sh --install
```

Windows 版在 Windows 上執行 `windows\build.ps1`，需要 .NET SDK 和 Python 3。

Mac 的介面用 SwiftUI，Windows 的介面用 WebView2，圖都由 matplotlib 繪製。

## 說明

- 這是第一個版本。遇到問題請[回報](../../issues)。
- 第一張動圖使用[公開數據](https://doi.org/10.5281/zenodo.3362837)（CC BY 4.0，經裁切和重畫），其他範例都是合成數據。
- Windows 版還在測試階段。
- 期刊名稱只用來說明尺寸設定。投稿前請再核對最新的作者須知。
- 這裡提到的軟體、儀器、期刊和 AI 服務名稱屬於各自的公司，Pearlite 和它們都沒有關係。

## 授權

[MIT](LICENSE)。App 內含 Python、matplotlib、NumPy、pandas 等開源軟體，見 [THIRD_PARTY_LICENSES.md](THIRD_PARTY_LICENSES.md)。

配色：Okabe–Ito、Paul Tol，以及參考 [ggsci](https://github.com/nanxstats/ggsci) 的期刊風格配色。
