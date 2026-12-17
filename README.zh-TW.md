<p align="center"><img src="docs/images/icon.png" width="128" alt="Pearlite 圖示"></p>

<h1 align="center">Pearlite</h1>

<p align="center"><b>不用學 Origin，也能畫好論文圖。</b><br>
截一張表格的圖，數據自動填好，圖就出來了。</p>

<p align="center">
  <a href="../../releases/latest"><b>下載 Mac 版</b></a> · macOS 26 以上 · Apple 晶片 · 中文介面 · 免費
</p>

<p align="center"><a href="README.md">English</a> · 繁體中文 · <a href="README.zh-CN.md">简体中文</a></p>

## 截圖就能匯入

<p align="center"><img src="docs/images/zh-TW/screenshot-to-figure.gif" width="720" alt="框選螢幕上的表格，數據自動填好，圖就出來了"></p>

框選螢幕上的表格就好，Excel、PDF、論文裡的都可以。Pearlite 讀出數字，讓你核對後匯入，圖就畫好了。用的是 macOS 內建的文字辨識，不用連網。

也可以從 Excel 或 Origin 直接貼上，或拖入 CSV、Excel、`.xy` 檔。

## 簡單好上手

- **不用學龐大的軟體。** Origin、SigmaPlot 功能很多，也要花時間學。Pearlite 只專心做論文圖：選一種圖，放入數據，匯出。
- **不用看懂英文。** 介面和使用手冊都是繁體中文。
- **為 Mac 設計。** Origin 是 Windows 軟體，在 Mac 上要[先裝虛擬機和 Windows](https://docs.originlab.com/quick-help/install-origin-on-mac-m1/)。Pearlite 是原生的 Mac App。
- **免費。** 不用買授權，原始碼公開。

![用 Pearlite 打開一張 XRD 圖，介面全是中文](docs/images/zh-TW/app.png)

## 圖上哪裡要改，就點哪裡

標題、刻度、圖例都能直接在圖上改。上標、下標和希臘字母的打法和 Word 一樣。

<p align="center"><img src="docs/images/zh-TW/click-to-edit.gif" width="620" alt="點軸標題、改字，圖跟著更新"></p>

## 拼在一起，自動對齊

把圖表和照片拼成一張，座標軸會自動對齊，同倍率的照片會用一樣的比例尺，標號也自動加好。改了其中一張，拼版會跟著更新。

![同樣四張圖，自己貼在一起和用 Pearlite 拼的對照](docs/images/zh-TW/auto-align.png)

一篇論文的圖可以放進同一個專案：自動編號、一次匯出，投稿前還能檢查字太小、線太細、照片解析度不足和重複使用的照片。

## 為材料論文設計

14 種圖，從 XRD、XPS 到線掃和帶比例尺的電鏡照片。

![14 種圖，全部用內建的示範數據](docs/images/zh-TW/figure-types.png)

**線掃自動分區，自動對齊照片。**

- **自動分區**：依成分變化分出各個區域，名稱和邊界都能再改。
- **自動對齊照片**：拖動掃描線時，區域交界會吸附到照片上的分層。照片和每個元素共用同一個距離軸。
- **自動找掃描線**：照片上已經畫好的掃描線會直接找到。EDAX 的線掃檔連照片和位置都一起帶入。

<p align="center"><img src="docs/images/line-scan.png" width="480" alt="EDS 線掃：照片、四個元素和分區在同一個距離軸上"></p>

**比例尺直接讀照片。** 讀取 FEI／Thermo、Zeiss、Tescan、Hitachi、JEOL 照片裡的比例，並去掉下方的資訊列。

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

1. 從 [Releases](../../releases/latest) 下載 `Pearlite.zip`，解壓縮後把 Pearlite 拖到「應用程式」。
2. 打開它。第一次會被 macOS 擋下，因為這個 App 沒有經過蘋果公證。到「系統設定 › 隱私權與安全性」按「強制打開」。[蘋果的說明在這裡。](https://support.apple.com/zh-tw/102445)

不用另外安裝任何東西，Python 和需要的套件都在 App 裡。

## 數據留在你的 Mac

Pearlite 可以離線使用。圖都存在 `~/Library/Application Support/Pearlite`。

只有一個例外，而且預設是關閉的：辨識截圖裡的表格時，可以不用 macOS 內建的文字辨識，改用自己的 AI 模型。這時截圖會傳送到你選擇的服務。

## 從原始碼建立

需要 Xcode Command Line Tools 和 [python.org 的 Python 3.14](https://www.python.org/downloads/macos/)。

```bash
python3.14 -m venv .venv && .venv/bin/pip install -r requirements.txt
zsh build.sh --install
```

介面用 SwiftUI，圖由 matplotlib 繪製。

## 說明

- 這是第一個版本。遇到問題請[回報](../../issues)。
- 這裡的範例全部使用合成數據。
- 目前只有 Mac 版，希望之後能補上 Windows 版。
- 期刊名稱只用來說明尺寸設定。投稿前請再核對最新的作者須知。
- 這裡提到的軟體、儀器、期刊和 AI 服務名稱屬於各自的公司，Pearlite 和它們都沒有關係。

## 授權

[MIT](LICENSE)。App 內含 Python、matplotlib、NumPy、pandas 等開源軟體，見 [THIRD_PARTY_LICENSES.md](THIRD_PARTY_LICENSES.md)。

配色：Okabe–Ito、Paul Tol，以及參考 [ggsci](https://github.com/nanxstats/ggsci) 的期刊風格配色。
