<p align="center"><img src="docs/images/icon.png" width="128" alt="Pearlite 图标"></p>

<h1 align="center">Pearlite</h1>

<p align="center"><b>从电镜照片、EDS 线扫，到一张完整的论文组图。</b><br>
线扫对齐照片，比例尺自动读取，拼图自动对齐。免费，全中文，不用学 Origin。</p>

<p align="center">
  <a href="../../releases/latest"><b>下载 Mac 版</b></a> · macOS 26 以上 · Apple 芯片<br>
  <a href="../../releases/latest"><b>下载 Windows 测试版</b></a> · Windows 10、11 · 64 位<br>
  中文界面 · 免费
</p>

<p align="center"><a href="README.md">English</a> · <a href="README.zh-TW.md">繁體中文</a> · 简体中文</p>

<p align="center"><img src="docs/images/zh-CN/scan-to-figure.gif" width="820" alt="一张电镜照片和一个 EDS 线扫文件，变成一张组图：自动分区、扫描线吸附到分层、拼图对齐"></p>

<p align="center"><i>真实数据：Nb₃Sn 超导线材的截面，来自 <a href="https://doi.org/10.5281/zenodo.3362837">Pantsyrny、Moros、Eisterer</a>，CC BY 4.0。</i></p>

## 从电镜到论文图

- **直接用你手上的文件。** FEI／Thermo、Zeiss、Tescan、Hitachi、JEOL 的照片，自动读出比例，并去掉下方的信息栏。线扫支持 EDAX 的 `.csv` 和 `.xls`；其他软件的，粘贴或导入表格就行。
- **自动分区。** 按成分变化分出各个区域，名称和边界都能再改。
- **扫描线会自己吸附。** 长度按照片的比例自动设好，拖到附近，区域交界就会吸附到照片上的分层。照片上已经画好的扫描线，也会直接找到。
- **同一个距离轴。** 照片和每个元素共用同一个距离轴，放进组图也一样。

## 拼在一起，自动对齐

把图表和照片拼成一张，坐标轴会自动对齐，同倍率的照片会用一样的比例尺，标号也自动加好。改了其中一张，拼版会跟着更新。

![同样四张图，自己拼贴和用 Pearlite 拼的对照](docs/images/zh-CN/auto-align.png)

一篇论文的图可以放进同一个项目：自动编号、一次导出，投稿前还能检查字太小、线太细、照片分辨率不足和重复使用的照片。

## 截图就能导入

<p align="center"><img src="docs/images/zh-CN/screenshot-to-figure.gif" width="720" alt="框选屏幕上的表格，数据自动填好，图就出来了"></p>

框选屏幕上的表格就好，Excel、PDF、论文里的都可以。Pearlite 读出数字，让你核对后导入，图就画好了。用的是系统内置的文字识别，不用联网。

也可以从 Excel 或 Origin 直接粘贴，或拖入 CSV、Excel、`.xy` 文件。

## 简单好上手

- **不用学庞大的软件。** Origin、SigmaPlot 功能很多，也要花时间学。Pearlite 只专心做论文图：选一种图，放入数据，导出。
- **不用看懂英文。** 界面和使用手册都是简体中文。
- **Mac 和 Windows 都能用。** Origin 是 Windows 软件，在 Mac 上要[先装虚拟机和 Windows](https://docs.originlab.com/quick-help/install-origin-on-mac-m1/)。Pearlite 有原生的 Mac App，也有 Windows 测试版。
- **免费。** 不用买授权，源代码公开。

![用 Pearlite 打开一张 XRD 图，界面全是中文](docs/images/zh-CN/app.png)

## 图上哪里要改，就点哪里

标题、刻度、图例都能直接在图上改。上标、下标和希腊字母的输入方式和 Word 一样。

<p align="center"><img src="docs/images/zh-CN/click-to-edit.gif" width="620" alt="点轴标题、改字，图跟着更新"></p>

## 14 种图

XRD、XPS、差热、折线、柱状、雷达、文献对比等等。

![14 种图，全部用内置的示例数据](docs/images/zh-CN/figure-types.png)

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

### Mac

1. 从 [Releases](../../releases/latest) 下载 `Pearlite.zip`，解压后把 Pearlite 拖到“应用程序”。
2. 打开它。第一次会被 macOS 拦下，因为这个 App 没有经过苹果公证。到“系统设置 › 隐私与安全性”点按“仍要打开”。[苹果的说明在这里。](https://support.apple.com/zh-cn/102445)

### Windows（测试版）

> Windows 版只在 GitHub 的 Windows 电脑上自动测试过，还没有人在自己的电脑上实际用过。遇到问题请[反馈](../../issues)。

1. 从 [Releases](../../releases/latest) 下载名称里有 `windows` 的压缩包，**整个解压**到想放的位置。
2. 打开文件夹里的 `Pearlite.exe`。第一次会出现“Windows 已保护你的电脑”，因为这个程序没有购买签名。点“更多信息”，再点“仍要运行”。

和 Mac 版的区别：没有菜单栏小工具，也不能换 App 图标。截图导入用的是 Windows 内置的文字识别，准确度比 Mac 版低，导入前请核对数字。Windows 的语言要有 English，数字才读得准。其他功能相同，图库文件两边通用。

两个版本都不用另外安装东西，Python 和需要的软件包都在里面。

## 数据留在你的电脑

Pearlite 可以离线使用。图都存在自己的电脑：Mac 在 `~/Library/Application Support/Pearlite`，Windows 在 `%APPDATA%\Pearlite`。

只有一个例外，而且默认是关闭的：识别截图里的表格时，可以不用系统内置的文字识别，改用自己的 AI 模型。这时截图会发送到你选择的服务。

## 从源码构建

需要 Xcode Command Line Tools 和 [python.org 的 Python 3.14](https://www.python.org/downloads/macos/)。

```bash
python3.14 -m venv .venv && .venv/bin/pip install -r requirements.txt
zsh build.sh --install
```

Windows 版在 Windows 上运行 `windows\build.ps1`，需要 .NET SDK 和 Python 3。

Mac 的界面用 SwiftUI，Windows 的界面用 WebView2，图都由 matplotlib 绘制。

## 说明

- 这是第一个版本。遇到问题请[反馈](../../issues)。
- 第一张动图使用[公开数据](https://doi.org/10.5281/zenodo.3362837)（CC BY 4.0，经裁切和重画），其他示例都是合成数据。
- Windows 版还在测试阶段。
- 期刊名称只用来说明尺寸设置。投稿前请再核对最新的作者须知。
- 这里提到的软件、仪器、期刊和 AI 服务名称属于各自的公司，Pearlite 和它们都没有关系。

## 许可

[MIT](LICENSE)。App 内含 Python、matplotlib、NumPy、pandas 等开源软件，见 [THIRD_PARTY_LICENSES.md](THIRD_PARTY_LICENSES.md)。

配色：Okabe–Ito、Paul Tol，以及参考 [ggsci](https://github.com/nanxstats/ggsci) 的期刊风格配色。
