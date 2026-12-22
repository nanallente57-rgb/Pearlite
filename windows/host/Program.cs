// Pearlite（Windows 版）的外殼：開一個視窗，啟動內附的 Python（引擎＋圖庫），把介面（ui/）放進視窗裡。
// 畫圖、存檔、專案都在 Python 和介面那邊；這裡只做網頁做不到的事：選檔案、剪貼簿、框選螢幕、Windows 的文字辨識、PDF 轉圖。
using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Drawing;
using System.IO;
using System.Linq;
using System.Runtime.InteropServices;
using System.Threading;
using System.Threading.Tasks;
using System.Web.Script.Serialization;
using System.Windows.Forms;
using Microsoft.Web.WebView2.Core;
using Microsoft.Web.WebView2.WinForms;

namespace Pearlite {

static class Program {
    public static readonly string Base = AppDomain.CurrentDomain.BaseDirectory;
    public static readonly string Local = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "Pearlite");
    public static readonly string Cache = Environment.GetEnvironmentVariable("PEARLITE_CACHE") ?? Path.Combine(Local, "Cache");
    public static bool Relaunch;
    static readonly int ShowMe = RegisterWindowMessage("PearliteShowWindow");
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern int RegisterWindowMessage(string s);
    [DllImport("user32.dll")] static extern bool PostMessage(IntPtr h, int m, IntPtr w, IntPtr l);
    public static bool IsShowMe(int m) => m == ShowMe;

    [STAThread]
    static int Main(string[] args) {
        Application.EnableVisualStyles();
        Application.SetCompatibleTextRenderingDefault(false);
        int t = Array.IndexOf(args, "--test");
        using (var one = new Mutex(true, "Local\\app.pearlite.Pearlite", out bool first)) {
            if (!first && t < 0) { PostMessage((IntPtr)0xffff, ShowMe, IntPtr.Zero, IntPtr.Zero); return 0; }     // 已經開著：把那個視窗叫到前面
            Directory.CreateDirectory(Cache);
            var w = new MainWindow(t >= 0 ? new SelfTest(args[t + 1], args[t + 2]) : null);
            Application.Run(w);
            if (first) one.ReleaseMutex();
            if (Relaunch) Process.Start(Application.ExecutablePath);
            return w.ExitCode;
        }
    }
}

class Fail : Exception { public Fail(string m) : base(m) { } }

class MainWindow : Form {
    public int ExitCode;
    readonly WebView2 web = new WebView2 { Dock = DockStyle.Fill };
    readonly SelfTest test;
    readonly JavaScriptSerializer json = new JavaScriptSerializer { MaxJsonLength = int.MaxValue, RecursionLimit = 200 };
    readonly Dictionary<string, string> folders = new Dictionary<string, string>();      // 每一種檔案記住上次的資料夾
    readonly string placement = Path.Combine(Program.Local, "window.txt");
    Process python;
    string origin;
    bool loaded, closing;

    public MainWindow(SelfTest t) {
        test = t;
        Text = "Pearlite";
        Icon = Icon.ExtractAssociatedIcon(Application.ExecutablePath);
        AutoScaleDimensions = new SizeF(96, 96);
        AutoScaleMode = AutoScaleMode.Dpi;
        ClientSize = new Size(1280, 800);
        MinimumSize = new Size(980, 640);
        StartPosition = FormStartPosition.CenterScreen;
        BackColor = Dark() ? Color.FromArgb(32, 32, 32) : Color.FromArgb(243, 243, 243);
        web.DefaultBackgroundColor = BackColor;
        Controls.Add(web);
        if (test == null) RestorePlace();
        Load += (s, e) => Fit();
        Load += async (s, e) => { try { await Begin(); } catch (Exception x) { Stop(x); } };
    }

    static bool Dark() {
        using (var k = Microsoft.Win32.Registry.CurrentUser.OpenSubKey(@"Software\Microsoft\Windows\CurrentVersion\Themes\Personalize"))
            return k?.GetValue("AppsUseLightTheme") is int v && v == 0;
    }
    [DllImport("dwmapi.dll")] static extern int DwmSetWindowAttribute(IntPtr h, int k, ref int v, int size);
    /// 標題列跟著系統的深淺色
    void Bar() { int v = Dark() ? 1 : 0; DwmSetWindowAttribute(Handle, 20, ref v, 4); }
    protected override void OnHandleCreated(EventArgs e) { base.OnHandleCreated(e); Bar(); }
    /// 螢幕比較小（或縮放比例大）時，視窗不要超出螢幕
    void Fit() {
        var a = Screen.FromControl(this).WorkingArea;
        MinimumSize = new Size(Math.Min(MinimumSize.Width, a.Width), Math.Min(MinimumSize.Height, a.Height));
        if (WindowState != FormWindowState.Normal || a.Contains(Bounds)) return;
        Size = new Size(Math.Min(Width, a.Width), Math.Min(Height, a.Height));
        Location = new Point(Math.Max(a.Left, Math.Min(Left, a.Right - Width)), Math.Max(a.Top, Math.Min(Top, a.Bottom - Height)));
    }
    static bool Chinese => System.Globalization.CultureInfo.CurrentUICulture.Name.StartsWith("zh");
    static string Say(string zh, string en) => Chinese ? zh : en;

    // ── 啟動 ──
    async Task Begin() {
        var url = Task.Run(() => StartPython());
        CoreWebView2Environment env;
        try {
            env = await CoreWebView2Environment.CreateAsync(null, Path.Combine(test != null ? Program.Cache : Program.Local, "WebView2"));
        } catch (WebView2RuntimeNotFoundException) when (test == null) {
            if (MessageBox.Show(this, Say("這台電腦缺少 Microsoft Edge WebView2（Windows 10、11 通常已經內建）。要打開微軟的下載頁嗎？安裝後再開啟 Pearlite。",
                    "Microsoft Edge WebView2 is missing (it normally comes with Windows 10 and 11). Open Microsoft's download page? Install it, then start Pearlite again."),
                    "Pearlite", MessageBoxButtons.YesNo, MessageBoxIcon.Information) == DialogResult.Yes)
                Process.Start("https://developer.microsoft.com/microsoft-edge/webview2/");
            closing = true; Close(); return;
        }
        await web.EnsureCoreWebView2Async(env);
        var c = web.CoreWebView2;
        var o = c.Settings;
        o.AreBrowserAcceleratorKeysEnabled = o.IsZoomControlEnabled = o.AreDevToolsEnabled = o.IsStatusBarEnabled = false;
        o.IsPasswordAutosaveEnabled = o.IsGeneralAutofillEnabled = o.IsPinchZoomEnabled = o.IsSwipeNavigationEnabled = false;
        origin = new Uri(await url).GetLeftPart(UriPartial.Authority);
        c.NavigationStarting += (s, e) => { if (!e.Uri.StartsWith(origin + "/")) e.Cancel = true; };       // 只顯示自己的介面
        c.NewWindowRequested += (s, e) => e.Handled = true;
        c.PermissionRequested += (s, e) => e.State = CoreWebView2PermissionState.Deny;
        c.DocumentTitleChanged += (s, e) => Text = c.DocumentTitle;
        c.ProcessFailed += (s, e) => { if (e.ProcessFailedKind == CoreWebView2ProcessFailedKind.RenderProcessExited) web.Reload(); };
        c.WebMessageReceived += (s, e) => {
            try {
                if (!e.Source.StartsWith(origin + "/")) return;
                var m = json.Deserialize<Dictionary<string, object>>(e.WebMessageAsJson);
                // 只有拖進來的檔案會附帶物件；其他訊息去讀它會出錯
                var files = (string)m["op"] == "paths" ? e.AdditionalObjects.OfType<CoreWebView2File>().Select(f => f.Path).ToArray() : new string[0];
                BeginInvoke(new Action(async () => await Answer(m, files)));              // 對話框不能在這個事件裡面打開
            } catch (Exception x) { Note(x); }                                             // 這裡的錯誤 WebView2 會直接吞掉，要自己記下來
        };
        loaded = true;
        if (test != null) c.NavigationCompleted += async (s, e) => { if (!test.Started) ExitCode = await test.Run(this, web, () => { closing = true; Close(); }); };
        c.Navigate(await url);
    }

    string StartPython() {
        var exe = Path.Combine(Program.Base, "python", "python.exe");
        python = Process.Start(new ProcessStartInfo(exe, "-X utf8 -u \"" + Path.Combine(Program.Base, "backend", "main.py") + "\" --parent " + Process.GetCurrentProcess().Id) {
            UseShellExecute = false, CreateNoWindow = true, WorkingDirectory = Program.Base,
            RedirectStandardOutput = true, RedirectStandardError = true });
        var err = new System.Text.StringBuilder();
        python.ErrorDataReceived += (s, e) => { if (e.Data != null) lock (err) err.AppendLine(e.Data); };
        python.BeginErrorReadLine();
        for (string line; (line = python.StandardOutput.ReadLine()) != null;)
            if (line.StartsWith("PEARLITE ")) return line.Substring(9).Trim();
        python.WaitForExit(2000);
        lock (err) throw new Fail(Say("Pearlite 無法啟動。請把整個壓縮檔解開後再開啟，不要只拿出 Pearlite.exe。", "Pearlite couldn't start. Extract the whole zip file first; don't move Pearlite.exe on its own.") + "\n\n" + err);
    }

    static void Note(Exception x) { try { File.AppendAllText(Path.Combine(Program.Cache, "host.txt"), $"{DateTime.Now:s} {x}\r\n"); } catch (IOException) { } }

    void Stop(Exception x) {
        if (test != null) { File.WriteAllText(Path.Combine(test.Out, "host-error.txt"), x.ToString()); ExitCode = 3; }
        else MessageBox.Show(this, x is Fail ? x.Message : x.ToString(), "Pearlite", MessageBoxButtons.OK, MessageBoxIcon.Error);
        closing = true;
        Close();
    }

    // ── 關閉：先讓介面把還沒存的改動寫好 ──
    protected override void OnFormClosing(FormClosingEventArgs e) {
        if (!closing && loaded && e.CloseReason == CloseReason.UserClosing) {
            e.Cancel = true;
            Post(new { @event = "closing" });
            var t = new System.Windows.Forms.Timer { Interval = 5000 };
            t.Tick += (s, a) => { t.Stop(); closing = true; Close(); };
            t.Start();
            return;
        }
        if (test == null) SavePlace();
        base.OnFormClosing(e);
    }
    protected override void OnFormClosed(FormClosedEventArgs e) {
        base.OnFormClosed(e);
        try { if (python != null && !python.HasExited) python.Kill(); } catch (InvalidOperationException) { } catch (System.ComponentModel.Win32Exception) { }     // 該存的介面都存好了；檔案都是先寫好再換上去，不會壞
    }
    protected override void WndProc(ref Message m) {
        if (Program.IsShowMe(m.Msg)) { if (WindowState == FormWindowState.Minimized) WindowState = FormWindowState.Normal; Activate(); }
        base.WndProc(ref m);
        if (m.Msg == 0x1A && IsHandleCreated) Bar();                 // WM_SETTINGCHANGE
    }

    void RestorePlace() {
        try {
            var v = File.ReadAllText(placement).Split(',').Select(int.Parse).ToArray();
            var r = new Rectangle(v[0], v[1], v[2], v[3]);
            if (Screen.AllScreens.Any(s => Rectangle.Intersect(s.WorkingArea, r).Width > 200 && Rectangle.Intersect(s.WorkingArea, r).Height > 200)) { StartPosition = FormStartPosition.Manual; Bounds = r; }
            if (v[4] == 1) WindowState = FormWindowState.Maximized;
        } catch (Exception x) when (x is IOException || x is UnauthorizedAccessException || x is FormatException || x is IndexOutOfRangeException || x is OverflowException) { }
    }
    void SavePlace() {
        var r = WindowState == FormWindowState.Normal ? Bounds : RestoreBounds;
        try { File.WriteAllText(placement, $"{r.X},{r.Y},{r.Width},{r.Height},{(WindowState == FormWindowState.Maximized ? 1 : 0)}"); } catch (IOException) { } catch (UnauthorizedAccessException) { }
    }

    // ── 介面要求的事 ──
    void Post(object o) { if (!IsDisposed && web.CoreWebView2 != null) web.CoreWebView2.PostWebMessageAsJson(json.Serialize(o)); }

    async Task Answer(Dictionary<string, object> m, string[] files) {
        var id = m["id"];
        try { Post(new { id, result = await Do((string)m["op"], m, files) }); }
        catch (Exception x) { if (!(x is Fail)) Note(x); Post(new { id, error = x is Fail ? x.Message : x.GetType().Name + ": " + x.Message }); }
    }

    async Task<object> Do(string op, Dictionary<string, object> m, string[] files) {
        string S(string k) => m.TryGetValue(k, out var v) ? v as string : null;
        string[] L(string k) => m.TryGetValue(k, out var v) && v is System.Collections.IEnumerable a ? a.Cast<object>().Select(x => x as string).Where(x => x != null).ToArray() : new string[0];
        switch (op) {
            case "ready": Activate(); return null;
            case "close": closing = true; Close(); return null;
            case "relaunch": Program.Relaunch = true; Close(); return null;
            case "accent": return await Task.Run(() => Accent());
            case "paths": return files.Where(f => !string.IsNullOrEmpty(f)).ToArray();
            case "openFile": return OpenFile(S("title"), S("kind"), L("exts"), S("key"), S("dir"), m.TryGetValue("multi", out var b) && b is bool y && y);
            case "openFolder": return FolderPicker.Show(Handle, S("title"), S("dir"));
            case "saveFile": return SaveFile(S("name"), S("dir"), L("formats"), S("title"), S("ask"));
            case "clipText": return Clip(() => Clipboard.ContainsText() ? Clipboard.GetText() : "");
            case "setClipText": Clip<object>(() => { var t = S("text"); if (string.IsNullOrEmpty(t)) Clipboard.Clear(); else Clipboard.SetText(t); return null; }); return null;
            case "clipboard": return Clip<object>(() => {
                var text = Clipboard.ContainsText() ? Clipboard.GetText() : "";
                string image = null;
                if (text == "" && Clipboard.ContainsImage()) using (var i = Clipboard.GetImage()) if (i != null) { image = Pictures.Temp("clip"); i.Save(image, System.Drawing.Imaging.ImageFormat.Png); }
                return new { text, image };
            });
            case "snip": return await Snip();
            case "ocr": return await Pictures.Read(S("path"), S("lang") == "en");
            case "pdfToPng": return await Pictures.Pdf(S("path"));
            default: throw new Fail("unknown op " + op);
        }
    }

    /// 剪貼簿偶爾被別的程式占住：多試幾次
    static T Clip<T>(Func<T> f) {
        for (int i = 0; ; i++) try { return f(); } catch (ExternalException) when (i < 5) { Thread.Sleep(80); }
    }

    static object Accent() {
        try {
            var u = new Windows.UI.ViewManagement.UISettings();
            string H(Windows.UI.ViewManagement.UIColorType t) { var c = u.GetColorValue(t); return $"#{c.R:x2}{c.G:x2}{c.B:x2}"; }
            return new[] { H(Windows.UI.ViewManagement.UIColorType.Accent), H(Windows.UI.ViewManagement.UIColorType.AccentLight2) };
        } catch (Exception x) { Note(x); return null; }            // 讀不到系統的強調色就用預設的藍
    }

    object OpenFile(string title, string kind, string[] exts, string key, string dir, bool multi) {
        using (var d = new OpenFileDialog { Title = title, Multiselect = multi, CheckFileExists = true }) {
            d.Filter = $"{kind}|{string.Join(";", exts.Select(x => "*." + x))}|{Say("所有檔案", "All files")}|*.*";
            if (dir == null && key != null) folders.TryGetValue(key, out dir);
            if (dir != null && Directory.Exists(dir)) d.InitialDirectory = dir;
            if (d.ShowDialog(this) != DialogResult.OK) return null;
            if (key != null) folders[key] = Path.GetDirectoryName(d.FileName);
            return multi ? (object)d.FileNames : d.FileName;
        }
    }

    /// 匯出：一次可以存好幾種格式，所以副檔名由格式決定；有同名的檔案先問
    object SaveFile(string name, string dir, string[] formats, string title, string ask) {
        using (var d = new SaveFileDialog { Title = title, FileName = name, AddExtension = false, OverwritePrompt = false, CheckPathExists = true }) {
            d.Filter = $"{string.Join(" + ", formats.Select(f => f.ToUpperInvariant()))}|{string.Join(";", formats.Select(f => "*." + f))}";
            if (Directory.Exists(dir)) d.InitialDirectory = dir;
            while (d.ShowDialog(this) == DialogResult.OK) {
                string folder = Path.GetDirectoryName(d.FileName), n = Path.GetFileName(d.FileName), e = Path.GetExtension(n).TrimStart('.').ToLowerInvariant();
                if (formats.Contains(e) || e == "tif") n = Path.GetFileNameWithoutExtension(n);
                var old = formats.Select(f => n + "." + f).Where(f => File.Exists(Path.Combine(folder, f))).ToArray();
                if (old.Length == 0 || MessageBox.Show(this, ask + "\n" + string.Join("\n", old), "Pearlite", MessageBoxButtons.OKCancel, MessageBoxIcon.Warning) == DialogResult.OK)
                    return new { dir = folder, name = n };
                d.InitialDirectory = folder; d.FileName = n;
            }
            return null;
        }
    }

    /// 框選螢幕上的一塊；Pearlite 先縮到工作列，才不會擋住
    async Task<object> Snip() {
        var was = WindowState;
        WindowState = FormWindowState.Minimized;
        await Task.Delay(350);
        try { using (var s = new SnipWindow()) return s.ShowDialog() == DialogResult.OK ? s.Saved : null; }
        finally { WindowState = was; Activate(); }
    }
}

/// 框選畫面：把螢幕拍下來蓋在最上面，拖出一塊就存成圖；Esc 或右鍵取消
class SnipWindow : Form {
    readonly Bitmap screen;
    readonly Rectangle all = SystemInformation.VirtualScreen;
    Point a; Rectangle r; bool on;
    public string Saved;
    public SnipWindow() {
        screen = new Bitmap(all.Width, all.Height);
        using (var g = Graphics.FromImage(screen)) g.CopyFromScreen(all.Location, Point.Empty, all.Size);
        FormBorderStyle = FormBorderStyle.None; StartPosition = FormStartPosition.Manual; ShowInTaskbar = false; TopMost = true; DoubleBuffered = true; KeyPreview = true;
        AutoScaleMode = AutoScaleMode.None; Bounds = all; Cursor = Cursors.Cross;
        KeyDown += (s, e) => { if (e.KeyCode == Keys.Escape) DialogResult = DialogResult.Cancel; };
        MouseDown += (s, e) => { if (e.Button == MouseButtons.Left) { a = e.Location; on = true; } else DialogResult = DialogResult.Cancel; };
        MouseMove += (s, e) => { if (!on) return; var old = r; r = Rectangle.FromLTRB(Math.Min(a.X, e.X), Math.Min(a.Y, e.Y), Math.Max(a.X, e.X), Math.Max(a.Y, e.Y)); Invalidate(Rectangle.Inflate(Rectangle.Union(old, r), 3, 3)); };
        MouseUp += (s, e) => {
            if (!on) return;
            on = false;
            var c = Rectangle.Intersect(r, new Rectangle(Point.Empty, screen.Size));
            if (c.Width < 8 || c.Height < 8) { r = Rectangle.Empty; Invalidate(); return; }
            Saved = Pictures.Temp("snip");
            using (var b = screen.Clone(c, screen.PixelFormat)) b.Save(Saved, System.Drawing.Imaging.ImageFormat.Png);
            DialogResult = DialogResult.OK;
        };
    }
    protected override void OnShown(EventArgs e) { base.OnShown(e); Bounds = all; Activate(); }
    protected override void OnPaintBackground(PaintEventArgs e) { }
    protected override void OnPaint(PaintEventArgs e) {
        var g = e.Graphics;
        g.DrawImage(screen, e.ClipRectangle, e.ClipRectangle, GraphicsUnit.Pixel);
        using (var d = new SolidBrush(Color.FromArgb(90, 0, 0, 0))) using (var k = new Region(e.ClipRectangle)) { if (!r.IsEmpty) k.Exclude(r); g.FillRegion(d, k); }
        if (!r.IsEmpty) using (var p = new Pen(Color.White, 1.5f)) g.DrawRectangle(p, r);
    }
    protected override void Dispose(bool b) { if (b) screen.Dispose(); base.Dispose(b); }
}

/// 選資料夾：用和選檔案一樣的新式對話框（.NET Framework 內建的還是舊的樹狀清單）
static class FolderPicker {
    [ComImport, Guid("DC1C5A9C-E88A-4dde-A5A1-60F82A20AEF7")] class Dialog { }
    [ComImport, Guid("42f85136-db7e-439c-85f1-e4075d135fc8"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    interface IFileDialog {
        [PreserveSig] int Show(IntPtr owner);
        void SetFileTypes(); void SetFileTypeIndex(); void GetFileTypeIndex(); void Advise(); void Unadvise();
        void SetOptions(uint o); void GetOptions(out uint o);
        void SetDefaultFolder(IShellItem i); void SetFolder(IShellItem i); void GetFolder(out IShellItem i); void GetCurrentSelection(out IShellItem i);
        void SetFileName([MarshalAs(UnmanagedType.LPWStr)] string s); void GetFileName([MarshalAs(UnmanagedType.LPWStr)] out string s);
        void SetTitle([MarshalAs(UnmanagedType.LPWStr)] string s); void SetOkButtonLabel([MarshalAs(UnmanagedType.LPWStr)] string s); void SetFileNameLabel([MarshalAs(UnmanagedType.LPWStr)] string s);
        void GetResult(out IShellItem i);
    }
    [ComImport, Guid("43826d1e-e718-42ee-bc55-a1e261c37bfe"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    interface IShellItem { void BindToHandler(); void GetParent(); void GetDisplayName(uint kind, [MarshalAs(UnmanagedType.LPWStr)] out string s); }
    [DllImport("shell32.dll", CharSet = CharSet.Unicode, PreserveSig = false)]
    static extern void SHCreateItemFromParsingName(string path, IntPtr bc, [MarshalAs(UnmanagedType.LPStruct)] Guid id, out IShellItem i);

    public static string Show(IntPtr owner, string title, string dir) {
        var d = (IFileDialog)new Dialog();
        try {
            d.GetOptions(out var o);
            d.SetOptions(o | 0x20 | 0x40);                         // 只選資料夾、要是真的檔案位置
            if (title != null) d.SetTitle(title);
            if (dir != null && Directory.Exists(dir)) { SHCreateItemFromParsingName(dir, IntPtr.Zero, typeof(IShellItem).GUID, out var i); d.SetFolder(i); }
            if (d.Show(owner) != 0) return null;
            d.GetResult(out var r);
            r.GetDisplayName(0x80058000, out var p);
            return p;
        } finally { Marshal.ReleaseComObject(d); }
    }
}
}
