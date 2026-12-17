<p align="center"><img src="docs/images/icon.png" width="128" alt="Pearlite 图标"></p>

<h1 align="center">Pearlite</h1>

<p align="center"><b>不用学 Origin，也能画好论文图。</b><br>
截一张表格的图，数据自动填好，图就出来了。</p>

<p align="center">
  <a href="../../releases/latest"><b>下载 Mac 版</b></a> · macOS 26 以上 · Apple 芯片 · 中文界面 · 免费
</p>

<p align="center"><a href="README.md">English</a> · <a href="README.zh-TW.md">繁體中文</a> · 简体中文</p>

## 截图就能导入

<p align="center"><img src="docs/images/zh-CN/screenshot-to-figure.gif" width="720" alt="框选屏幕上的表格，数据自动填好，图就出来了"></p>

框选屏幕上的表格就好，Excel、PDF、论文里的都可以。Pearlite 读出数字，让你核对后导入，图就画好了。用的是 macOS 内置的文字识别，不用联网。

也可以从 Excel 或 Origin 直接粘贴，或拖入 CSV、Excel、`.xy` 文件。

## 简单好上手

- **不用学庞大的软件。** Origin、SigmaPlot 功能很多，也要花时间学。Pearlite 只专心做论文图：选一种图，放入数据，导出。
- **不用看懂英文。** 界面和使用手册都是简体中文。
- **为 Mac 设计。** Origin 是 Windows 软件，在 Mac 上要[先装虚拟机和 Windows](https://docs.originlab.com/quick-help/install-origin-on-mac-m1/)。Pearlite 是原生的 Mac App。
- **免费。** 不用买授权，源代码公开。

![用 Pearlite 打开一张 XRD 图，界面全是中文](docs/images/zh-CN/app.png)

## 图上哪里要改，就点哪里

标题、刻度、图例都能直接在图上改。上标、下标和希腊字母的输入方式和 Word 一样。

<p align="center"><img src="docs/images/zh-CN/click-to-edit.gif" width="620" alt="点轴标题、改字，图跟着更新"></p>

## 拼在一起，自动对齐

把图表和照片拼成一张，坐标轴会自动对齐，同倍率的照片会用一样的比例尺，标号也自动加好。改了其中一张，拼版会跟着更新。

![同样四张图，自己拼贴和用 Pearlite 拼的对照](docs/images/zh-CN/auto-align.png)

一篇论文的图可以放进同一个项目：自动编号、一次导出，投稿前还能检查字太小、线太细、照片分辨率不足和重复使用的照片。

## 为材料论文设计

14 种图，从 XRD、XPS 到线扫和带比例尺的电镜照片。

![14 种图，全部用内置的示例数据](docs/images/zh-CN/figure-types.png)

**线扫自动分区，自动对齐照片。**

- **自动分区**：按成分变化分出各个区域，名称和边界都能再改。
- **自动对齐照片**：拖动扫描线时，区域交界会吸附到照片上的分层。照片和每个元素共用同一个距离轴。
- **自动找扫描线**：照片上已经画好的扫描线会直接找到。EDAX 的线扫文件连照片和位置都一起带入。

<p align="center"><img src="docs/images/line-scan.png" width="480" alt="EDS 线扫：照片、四个元素和分区在同一个距离轴上"></p>

**比例尺直接读照片。** 读取 FEI／Thermo、Zeiss、Tescan、Hitachi、JEOL 照片里的比例，并去掉下方的信息栏。

**曲线拟合。** 线性、多项式、指数、幂函数和对数，方程和 R² 直接写在图上。

## 按期刊的规格

内置 ACS、Nature、Elsevier、RSC、Wiley 的栏宽和子图标号格式。换期刊时，整张图一起跟着变。

![同一张拼版，ACS 和 Nature 的版本](docs/images/zh-CN/journals.png)

字体、刻度和线宽一开始就是论文的样子，不用一项一项调。

![同一组 XRD 数据，matplotlib 默认画法和 Pearlite 的对照](docs/images/zh-CN/before-after.png)

## 三步上手

1. 选一种图。打开时带着示例数据，方便看格式。
2. 放入数据：框选屏幕上的表格、粘贴，或拖入文件。
3. 导出 PDF、SVG、TIFF（600 dpi）或 PNG。

## 安装

1. 从 [Releases](../../releases/latest) 下载 `Pearlite.zip`，解压后把 Pearlite 拖到“应用程序”。
2. 打开它。第一次会被 macOS 拦下，因为这个 App 没有经过苹果公证。到“系统设置 › 隐私与安全性”点按“仍要打开”。[苹果的说明在这里。](https://support.apple.com/zh-cn/102445)

不用另外安装任何东西，Python 和需要的软件包都在 App 里。

## 数据留在你的 Mac

Pearlite 可以离线使用。图都存在 `~/Library/Application Support/Pearlite`。

只有一个例外，而且默认是关闭的：识别截图里的表格时，可以不用 macOS 内置的文字识别，改用自己的 AI 模型。这时截图会发送到你选择的服务。

## 从源码构建

需要 Xcode Command Line Tools 和 [python.org 的 Python 3.14](https://www.python.org/downloads/macos/)。

```bash
python3.14 -m venv .venv && .venv/bin/pip install -r requirements.txt
zsh build.sh --install
```

界面用 SwiftUI，图由 matplotlib 绘制。

## 说明

- 这是第一个版本。遇到问题请[反馈](../../issues)。
- 这里的示例全部使用合成数据。
- 目前只有 Mac 版，希望之后能补上 Windows 版。
- 期刊名称只用来说明尺寸设置。投稿前请再核对最新的作者须知。
- 这里提到的软件、仪器、期刊和 AI 服务名称属于各自的公司，Pearlite 和它们都没有关系。

## 许可

[MIT](LICENSE)。App 内含 Python、matplotlib、NumPy、pandas 等开源软件，见 [THIRD_PARTY_LICENSES.md](THIRD_PARTY_LICENSES.md)。

配色：Okabe–Ito、Paul Tol，以及参考 [ggsci](https://github.com/nanxstats/ggsci) 的期刊风格配色。
