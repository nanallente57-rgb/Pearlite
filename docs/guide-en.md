# Pearlite User Manual

Pearlite makes figures for papers. Choose a figure type, add your data, and get a vector figure with the size and typeface journals expect. Everything runs on this Mac. A screenshot is sent out only if you choose your own model for OCR.

## Getting started

1. Choose a type under New on the left. A new figure starts with sample data so you can see the format.
2. Replace it with your own data in the inspector on the right: type, paste or import a file.
3. Click what you want to change in the figure: axis titles, ticks, the legend, text or the empty area.
4. Press ⌘S to save the figure to the library. After that, changes save automatically.
5. Press ⌘E to export PDF and PNG, or choose other formats from Export in the toolbar.

To go back to the sample or start empty, use the Example menu next to the Data heading.

## Figure types

| Name | Use |
|---|---|
| Photo | SEM, TEM and optical photos: scale, cropping, scale bar and annotations |
| Line scan | EDS line scans: element curves and composition regions, with the photo if you like |
| Line | A property against a parameter |
| Scatter | Data points with fitted curves |
| Bar | Single or grouped comparison |
| Double-Y | Bars on the left axis, points and lines on the right |
| Radar | Comparison of several properties |
| Comparison | This work against the literature (Ragone, Ashby plots) |
| Series | A set of curves for one material under different parameters |
| Diffraction | Stacked XRD, Raman or FTIR patterns with a reference card |
| Peak fitting | XPS fitting results and component ratios |
| Thermal | DTA and DSC curves with transition temperatures |
| Surface | A 3D surface: one result over two variables |
| Multi-panel | Several figures in one, labeled (a)(b)(c) |

## Editing in the figure

- **Click**: parts you can edit are outlined as you point at them. Click one to open a small card next to it. Press Esc or click an empty area to close it.
- **Drag**: move “This work” in a comparison, the scale bar on a photo, or the boundary between regions. Drag a 3D figure to rotate it.
- **Arrow keys**: nudge the selected photo strip, scan line or annotation.
- **Figure name**: click the title above the canvas to change it.

### Titles and symbols

- Superscript: select text and click x², or press ⌃⌘=
- Subscript: select text and click x₂, or press ⌃⌘-
- Italic: ⌘I, for physical quantities
- New line: ⇧↩
- Greek letters and unit symbols are in the Ω menu

## Data

- **Import** (⇧⌘I): CSV, Excel, .xy or .txt. You can also drag a file onto the table. Your data is replaced only after you confirm the columns.
- **Paste** (⇧⌘V): copy cells in Excel or Origin, then paste.
- **OCR** (⇧⌘O): select a table on the screen to turn it into data. The first time, allow Pearlite in System Settings › Privacy & Security › Screen & System Audio Recording. The result is shown before it is imported; check the numbers against the original.
- **Several groups**: each group has its own tab. Click ＋ to add one, click a tab again to rename it, and right-click to delete it.

Moving around a table works as in Excel:

| Key | Action |
|---|---|
| ↑ ↓ | Row above or below |
| ← → | Go to the start or end of the number, then to the next cell |
| Tab, ⇧Tab | Next or previous cell |
| ↩, ⇧↩ | Down or up; ↩ in the last row adds a row |
| Esc | Restore the original value |

### Choosing how OCR works

In Settings › OCR:

| Option | Description |
|---|---|
| Built-in | Text recognition in macOS. Nothing to install, works offline. The first use takes about half a minute to prepare |
| Your own model | Uses your own API key: Claude, OpenAI, Gemini, or any service with an OpenAI-compatible API, including Ollama and LM Studio on this computer. Screenshots are sent to that service |

### Error bars

Turn on Error bars, then choose how to enter them. Mean ± error takes values you have already calculated. Replicates takes every measurement, and Pearlite calculates the mean and error (SD or SEM).

### Fitted curves

Scatter figures can fit linear, polynomial, exponential, exponential decay, power and logarithmic curves. The equation and R² appear in the figure and below it, where you can copy them.

## Photos and scale bars

Pearlite reads the scale from FEI / Thermo, Zeiss, Tescan, Hitachi and JEOL photos and leaves out the info bar. If a photo has no such information, set the scale in one of these ways:

- **Magnification**: enter the magnification and choose the instrument. You can calibrate an instrument once and save it.
- **Field width**: enter the HFW shown on the info bar.
- **Measured**: drag the line over the original scale bar and enter its length.

Crop… can keep a fixed ratio or magnification. Annotate… adds points, scan lines, boxes, ellipses, arrows, text, boundaries and lengths. Boundaries are traced along the contrast in the photo; click where the line is off to correct it.

### Line scans

Import an EDAX line scan (`.csv` or `.xls`); if the file records the scan position, its photo and scan line come with it. For other software, import or paste the data. Click + Photo to add a photo: if its scale is known, the scan line gets the right length, and you only drag it into place. In a combined figure, the photo strip stays above the curves. Auto-detect in Regions divides the scan by composition, and you can drag the boundaries in the figure.

## Multi-panel figures

1. Choose a layout, or Automatic.
2. Click each panel to choose its figure: from the project, the library, a photo, or an image, PDF or SVG made in another app.
3. For an enlarged photo, choose the panel it comes from. Pearlite finds the location and adds the box and connecting lines.

Align lines up the axes and gives photos at the same magnification the same scale bar. When you change an original figure, the multi-panel figure updates.

## Projects

A project keeps the figures of one paper together. A Paper has main text and supporting information. A Collection suits a thesis or proposal and can include whole papers as chapters.

- Drag to reorder; the numbers update.
- Unified style exports every figure with the same journal and typeface. The originals don’t change.
- With a project selected, the library shows only its figures. Click it again to clear the selection.
- Link Folder lists the photos and data in an experiment folder; click one to make a figure. Pearlite only reads these files.

### Pre-submission check

Checks the numbered figures for font size, line width, photo resolution, dimensions, sample data and reused photos. Skip an item you have confirmed and it won’t be listed again.

### Exporting a project

Export all saves the figures by number: Figure 1, Figure 2… Select Choose folder to save them somewhere else. With Update on save turned on, figures inserted in Word with Link to File stay up to date.

## Export formats

| Format | Use |
|---|---|
| PDF | Submission and typesetting; text stays editable |
| SVG | Further editing in Illustrator, Inkscape and similar apps |
| TIFF | When a journal asks for a bitmap; 600 dpi |
| PNG | Previews and slides |

Figures are drawn at print size. Keep them at 100% in Word so the font sizes stay correct.

## Settings and files

- **Settings** (⌘,): interface language, app icon, interface style, menu bar and OCR.
- **Data folder**: the library, projects, photos and exports are in `~/Library/Application Support/Pearlite`. Open it from Help › Data Folder. Backing up this folder backs up all your figures.
- **Updating Pearlite**: replace the old Pearlite in Applications with the new one. Your data isn’t affected.
- **Removing Pearlite**: move Pearlite to the Trash. If you no longer need your figures, delete the folder above as well.

## Keyboard shortcuts

| Key | Action |
|---|---|
| ⌘S | Save |
| ⌘E | Export PDF and PNG |
| ⇧⌘I | Import data |
| ⇧⌘V | Paste table |
| ⇧⌘O | Recognize table |
| ⌥⌘I | Show or hide the inspector |
| ⌘, | Settings |

## Questions

**The axis range is wrong.** Click the ticks to open the card, then clear both the minimum and maximum to return to automatic.

**A photo is missing.** Imported photos are copied to `images` in the data folder. If the file was moved, choose the photo again.

**A typeface isn’t in the menu.** Pearlite uses the typefaces installed on this Mac. Calibri and Cambria come with Microsoft Word.

**The first launch is slow.** Pearlite builds a list of typefaces the first time. Later launches are normal.
