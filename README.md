<p align="center"><img src="docs/images/icon.png" width="128" alt="Pearlite icon"></p>

<h1 align="center">Pearlite</h1>

<p align="center"><b>Good paper figures, without learning Origin.</b><br>
Capture a table on your screen. Pearlite fills in the data and draws the figure.</p>

<p align="center">
  <a href="../../releases/latest"><b>Download for Mac</b></a> · macOS 26 or later · Apple silicon · Free
</p>

<p align="center">English · <a href="README.zh-TW.md">繁體中文</a> · <a href="README.zh-CN.md">简体中文</a></p>

## A screenshot is enough

<p align="center"><img src="docs/images/screenshot-to-figure.gif" width="720" alt="Selecting a table on the screen, the numbers filling in, and the finished figure"></p>

Select a table on your screen: in Excel, in a PDF, in a paper. Pearlite reads the numbers, shows them to you to check, and draws the figure. It uses the text recognition built into macOS, so it works offline.

You can also paste from Excel or Origin, or drop in CSV, Excel and `.xy` files.

## Nothing big to learn

- **Easy to use.** Origin and SigmaPlot do a lot, and take time to learn. Pearlite does one thing, figures for papers: choose a type, add your data, export.
- **Made for the Mac.** Origin is Windows software. On a Mac it needs [a virtual machine with Windows](https://docs.originlab.com/quick-help/install-origin-on-mac-m1/). Pearlite is a native app.
- **Free and open source.** There is no license to buy.
- **In three languages.** English, Traditional Chinese and Simplified Chinese.

![Pearlite with an XRD figure open](docs/images/app.png)

## Click to edit

Change any label, tick or legend right on the figure. Superscripts, subscripts and Greek letters work the way they do in Word.

<p align="center"><img src="docs/images/click-to-edit.gif" width="620" alt="Clicking an axis title, typing a new one, and the figure updating"></p>

## Combine figures, and they line up

Put charts and photos together, and Pearlite lines up the axes, gives photos at the same magnification the same scale bar, and adds the panel labels. When you change one figure, the combined one follows.

![Four figures pasted together by hand, and the same four combined in Pearlite with axes and scale bars matched](docs/images/auto-align.png)

Keep the figures of a paper in a project: they are numbered for you, exported together, and checked before submission for small text, thin lines, low-resolution photos and reused images.

## Made for materials papers

14 figure types, from XRD and XPS to line scans and micrographs with scale bars.

![All 14 figure types, drawn with the built-in sample data](docs/images/figure-types.png)

**Line scans that divide themselves and line up with the photo.**

- **Regions, found for you.** Pearlite divides the scan where the composition changes. You can still rename regions and move their boundaries.
- **Lined up with the photo.** Drag the scan line, and the region boundaries snap to the layers in the photo. The photo and every element share one distance axis.
- **Scan line, found for you.** If the photo already has a scan line drawn on it, Pearlite finds it. EDAX files bring their photo and scan position with them.

<p align="center"><img src="docs/images/line-scan.png" width="480" alt="An EDS line scan with the photo strip, four elements and the regions on the same axis"></p>

**Scale bars from the photo itself.** Pearlite reads the scale in FEI / Thermo, Zeiss, Tescan, Hitachi and JEOL files, and leaves out the info bar.

**Curve fitting.** Linear, polynomial, exponential, power and logarithmic, with the equation and R² on the figure.

## Set for the journal

Column widths and panel labels for ACS, Nature, Elsevier, RSC and Wiley. Switch journals and the whole figure follows.

![The same multi-panel figure set for ACS and for Nature](docs/images/journals.png)

Fonts, ticks and line widths are ready for a paper from the start.

![The same XRD data drawn with matplotlib defaults and with Pearlite](docs/images/before-after.png)

## Start in three steps

1. Choose a figure type. It opens with sample data, so you can see the format.
2. Add your data: capture a table on the screen, paste it, or drop in a file.
3. Export to PDF, SVG, TIFF (600 dpi) or PNG.

## Install

1. Download `Pearlite.zip` from [Releases](../../releases/latest), unzip it, and drag Pearlite to Applications.
2. Open it. macOS will stop it the first time, because the app is not notarized by Apple. Go to **System Settings › Privacy & Security** and click **Open Anyway**. [Apple explains this here.](https://support.apple.com/en-us/102445)

Nothing else to install: Python and everything Pearlite needs are inside the app.

## Your data stays on your Mac

Pearlite works offline. Your figures are kept in `~/Library/Application Support/Pearlite`.

There is one exception, and it is off by default: to read tables from screenshots, you can choose your own AI model instead of the text recognition built into macOS. The screenshot is then sent to the service you chose.

## Build from source

You need the Xcode Command Line Tools and [Python 3.14 from python.org](https://www.python.org/downloads/macos/).

```bash
python3.14 -m venv .venv && .venv/bin/pip install -r requirements.txt
zsh build.sh --install
```

The interface is SwiftUI and the figures are drawn by matplotlib. Comments in the source are in Traditional Chinese.

## Good to know

- This is the first release. If something looks wrong, please [open an issue](../../issues).
- Every example here uses synthetic data.
- Mac only for now. I hope to bring it to Windows later.
- Journal names describe the size presets only. Check the current author guidelines before you submit.
- Names of software, instruments, journals and AI services belong to their owners. Pearlite is not affiliated with any of them.

## License

[MIT](LICENSE). The app includes Python, matplotlib, NumPy, pandas and other open-source software; see [THIRD_PARTY_LICENSES.md](THIRD_PARTY_LICENSES.md).

Color palettes: Okabe–Ito, Paul Tol, and journal-inspired sets after [ggsci](https://github.com/nanxstats/ggsci).
