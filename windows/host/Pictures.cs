// 圖片：Windows 內建的文字辨識、PDF 轉成圖
using System;
using System.Collections.Generic;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Drawing.Imaging;
using System.IO;
using System.Linq;
using System.Threading.Tasks;
using Windows.Data.Pdf;
using Windows.Graphics.Imaging;
using Windows.Media.Ocr;
using Windows.Storage;
using Windows.Storage.Streams;

namespace Pearlite {

static class Pictures {
    /// 暫存圖（後端啟動時會清掉超過一天的）
    public static string Temp(string name) {
        var d = Path.Combine(Program.Cache, "uploads");
        Directory.CreateDirectory(d);
        return Path.Combine(d, $"{name}-{Guid.NewGuid():N}.png");
    }

    /// 使用者 Windows 設定的語言；PEARLITE_OCR_LANG 只在測試時用來指定
    static OcrEngine Engine() =>
        (Environment.GetEnvironmentVariable("PEARLITE_OCR_LANG") is string t && t != "" ? OcrEngine.TryCreateFromLanguage(new Windows.Globalization.Language(t)) : null) ?? OcrEngine.TryCreateFromUserProfileLanguages() ?? OcrEngine.AvailableRecognizerLanguages.Select(OcrEngine.TryCreateFromLanguage).FirstOrDefault(e => e != null);

    /// 英文的文字辨識（數字、單位用它讀最準）；這台電腦沒有就是 null
    static OcrEngine English() => Environment.GetEnvironmentVariable("PEARLITE_OCR_NO_ENGLISH") == "1" ? null
        : OcrEngine.AvailableRecognizerLanguages.Where(l => l.LanguageTag.StartsWith("en", StringComparison.OrdinalIgnoreCase)).Select(OcrEngine.TryCreateFromLanguage).FirstOrDefault(e => e != null);

    /// 讀圖上的字：每個字和它的位置（原圖的像素）。english：用英文辨識讀，沒有就回傳空的
    public static async Task<object> Read(string path, bool english) {
        var en = English();
        var engine = english ? en : Engine();
        if (english && en == null) return new { words = new object[0], lines = new object[0], language = "", english = false };
        if (engine == null) throw new Fail(System.Globalization.CultureInfo.CurrentUICulture.Name.StartsWith("zh")
            ? "這台電腦沒有安裝文字辨識。請到「設定 › 時間與語言 › 語言與地區」，在常用的語言裡加上「光學字元辨識」；或在 Pearlite 的設定改用自己的模型。"
            : "Text recognition isn't installed on this PC. In Settings › Time & language › Language & region, add “Optical character recognition” to your language, or use your own model in Pearlite's settings.");
        // 螢幕上的小字放大一點比較準；太大的縮到辨識程式收得下
        string small = null;
        float k;
        using (var im = Image.FromFile(path)) {
            int max = Math.Max(im.Width, im.Height);
            k = Math.Min(max < 1300 ? 2f : max < 2000 ? 1.5f : 1f, (float)OcrEngine.MaxImageDimension / max);
            int pad = 24;                                         // 貼著邊的字常常讀不到：四周補白邊
            small = Temp("ocr");
            int w = Math.Min((int)(im.Width * k) + 2 * pad, (int)OcrEngine.MaxImageDimension), h = Math.Min((int)(im.Height * k) + 2 * pad, (int)OcrEngine.MaxImageDimension);
            using (var b = new Bitmap(w, h, PixelFormat.Format32bppArgb)) using (var g = Graphics.FromImage(b)) {
                using (var p = new Bitmap(im)) g.Clear(p.GetPixel(0, 0).A == 0 ? Color.White : p.GetPixel(0, 0));
                g.InterpolationMode = InterpolationMode.HighQualityBicubic;
                g.DrawImage(im, pad, pad, im.Width * k, im.Height * k);
                b.Save(small, ImageFormat.Png);
            }
        }
        OcrResult r;
        try {
            var f = await StorageFile.GetFileFromPathAsync(Path.GetFullPath(small));
            using (var s = await f.OpenAsync(FileAccessMode.Read)) {
                var d = await BitmapDecoder.CreateAsync(s);
                using (var b = await d.GetSoftwareBitmapAsync(BitmapPixelFormat.Bgra8, BitmapAlphaMode.Premultiplied)) r = await engine.RecognizeAsync(b);
            }
        } finally { try { File.Delete(small); } catch (IOException) { } }
        object[] Box(string t, double x0, double y0, double x1, double y1) => new object[] { t, (x0 - 24) / k, (y0 - 24) / k, (x1 - x0) / k, (y1 - y0) / k };
        var words = r.Lines.SelectMany(l => l.Words).Select(w => Box(w.Text, w.BoundingRect.X, w.BoundingRect.Y, w.BoundingRect.Right, w.BoundingRect.Bottom)).ToArray();
        var lines = r.Lines.Where(l => l.Words.Count > 0).Select(l => Box(l.Text, l.Words.Min(w => w.BoundingRect.X), l.Words.Min(w => w.BoundingRect.Y), l.Words.Max(w => w.BoundingRect.Right), l.Words.Max(w => w.BoundingRect.Bottom))).ToArray();
        return new { words, lines, language = engine.RecognizerLanguage.LanguageTag, english = en != null };
    }

    /// PDF 第一頁 → PNG：約 1200 dpi，長邊最多 6000 像素，白底
    public static async Task<object> Pdf(string path) {
        PdfDocument d;
        try { d = await PdfDocument.LoadFromFileAsync(await StorageFile.GetFileFromPathAsync(Path.GetFullPath(path))); }
        catch (Exception) { return null; }                         // 加密或壞掉的檔案
        if (d.PageCount == 0) return null;
        using (var p = d.GetPage(0)) using (var s = new InMemoryRandomAccessStream()) {
            double max = Math.Max(p.Size.Width, p.Size.Height), k = Math.Min(1200.0 / 96, 6000 / max);
            await p.RenderToStreamAsync(s, new PdfPageRenderOptions {
                DestinationWidth = (uint)Math.Max(1, Math.Round(p.Size.Width * k)), DestinationHeight = (uint)Math.Max(1, Math.Round(p.Size.Height * k)),
                BackgroundColor = new Windows.UI.Color { A = 255, R = 255, G = 255, B = 255 } });
            var o = Temp("pdf");
            using (var f = File.Create(o)) await s.GetInputStreamAt(0).AsStreamForRead().CopyToAsync(f);
            return o;
        }
    }
}
}
