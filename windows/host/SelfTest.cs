// 自動測試：Pearlite.exe --test <ui_test.js> <輸出資料夾>
// 在真的視窗裡跑 windows/tests/ui_test.js，存截圖和結果；使用者平常用不到
using System;
using System.Collections.Generic;
using System.Drawing;
using System.Drawing.Imaging;
using System.IO;
using System.Threading.Tasks;
using System.Web.Script.Serialization;
using System.Windows.Forms;
using Microsoft.Web.WebView2.Core;
using Microsoft.Web.WebView2.WinForms;

namespace Pearlite {
class SelfTest {
    readonly string script;
    public readonly string Out;
    public bool Started;
    public SelfTest(string s, string o) { script = Path.GetFullPath(s); Out = Path.GetFullPath(o); Directory.CreateDirectory(Out); }

    public async Task<int> Run(Form w, WebView2 web, Action close) {
        Started = true;
        var json = new JavaScriptSerializer { MaxJsonLength = int.MaxValue };
        int bad = 1;
        try {
            var c = web.CoreWebView2;
            await c.ExecuteScriptAsync("window.uiTestShots = true; window.uiTestPart = '" + Environment.GetEnvironmentVariable("PEARLITE_TEST_PART") + "'; window.uiTestData = " + (File.Exists(Environment.GetEnvironmentVariable("PEARLITE_TEST_DATA") ?? "") ? File.ReadAllText(Environment.GetEnvironmentVariable("PEARLITE_TEST_DATA")) : "null") + ";" + File.ReadAllText(script));
            for (var t = DateTime.Now; (DateTime.Now - t).TotalMinutes < 6; await Task.Delay(150)) {
                var q = json.Deserialize<Dictionary<string, object>>(await c.ExecuteScriptAsync("({shot: window.uiTest ? window.uiTest.shot : null, done: !!(window.uiTest && window.uiTest.done)})"));
                if (q["shot"] is string n) {
                    using (var f = File.Create(Path.Combine(Out, n + ".png"))) await c.CapturePreviewAsync(CoreWebView2CapturePreviewImageFormat.Png, f);
                    if (n == "project") Window(w);
                    await c.ExecuteScriptAsync("window.uiTest.shot = null");
                }
                if (q["done"] is bool d && d) break;
                if (DateTime.Now.Second % 10 == 0) File.WriteAllText(Path.Combine(Out, "progress.txt"), await c.ExecuteScriptAsync("window.uiTest ? [window.uiTest.results.length, window.uiTest.results.slice(-1), window.uiTest.errors.slice(0, 3)] : document.body.innerText.slice(0, 500)"));
            }
            var r = await c.ExecuteScriptAsync("JSON.stringify({done: window.uiTest.done, errors: window.uiTest.errors, results: window.uiTest.results}, null, 1)");
            r = json.Deserialize<string>(r);
            File.WriteAllText(Path.Combine(Out, "ui-results.json"), r);
            var extra = json.Deserialize<string>(await c.ExecuteScriptAsync("JSON.stringify(window.uiTest.data || null)"));
            if (extra != "null") File.WriteAllText(Path.Combine(Out, "data.json"), extra);
            bad = json.ConvertToType<int>(json.DeserializeObject(await c.ExecuteScriptAsync("window.uiTest.done && !window.uiTest.errors.length && window.uiTest.results.every(r => r[1]) ? 0 : 1")));
        } catch (Exception x) { File.WriteAllText(Path.Combine(Out, "host-error.txt"), x.ToString()); }
        w.BeginInvoke(close);
        return bad;
    }
    /// 整個視窗（含標題列）
    void Window(Form w) {
        w.Activate();
        using (var b = new Bitmap(w.Width, w.Height)) {
            using (var g = Graphics.FromImage(b)) g.CopyFromScreen(w.Location, Point.Empty, w.Size);
            b.Save(Path.Combine(Out, "window.png"), ImageFormat.Png);
        }
    }
}
}
