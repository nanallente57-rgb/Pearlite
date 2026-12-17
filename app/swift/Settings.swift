import SwiftUI
import AppKit

/// 設定（Pearlite › 設定…，⌘,）：以前散在 Pearlite 選單裡的開關收在這裡，分「一般」「外觀」「識圖」三頁（系統設定的樣子）
struct SettingsView: View {
    @EnvironmentObject var store: Store

    var body: some View {
        TabView {
            GeneralSettings().tabItem { Label(T("一般"), systemImage: "gearshape") }
            AppearanceSettings().tabItem { Label(T("外觀"), systemImage: "paintbrush") }
            OCRSettings().tabItem { Label(T("識圖"), systemImage: "text.viewfinder") }
        }
        .frame(width: 480)
        .environmentObject(store)
    }
}

private struct GeneralSettings: View {
    @EnvironmentObject var store: Store
    @AppStorage("keepInBackground") private var keepInBackground = true

    var body: some View {
        Form {
            Section {
                Toggle(T("關掉視窗後留在選單列"), isOn: $keepInBackground)
            } footer: {
                Text(T("關掉視窗後，仍可以從選單列開新圖或打開最近的圖。"))
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section {
                Picker(T("App 圖示"), selection: $store.iconPreset) {
                    ForEach(PearliteApp.icons, id: \.id) { Text($0.title).tag($0.id) }
                }
            }
            Section {
                Picker(T("語言"), selection: Binding(get: { language }, set: { setLanguage($0) })) {
                    Text(T("跟隨系統")).tag("system")
                    Text(verbatim: "繁體中文").tag("zh-Hant")
                    Text(verbatim: "简体中文").tag("zh-Hans")
                    Text(verbatim: "English").tag("en")
                }
                if language != startLanguage {
                    LabeledContent(T("重新開啟 Pearlite 後套用")) {
                        Button(T("立即重新開啟")) { relaunch() }
                    }
                }
            }
            Section {
                LabeledContent(T("資料夾")) {
                    Button(T("在 Finder 中打開")) { Store.openDataFolder() }
                }
                LabeledContent(T("快取")) {
                    HStack(spacing: 10) {
                        Text(cacheText).foregroundStyle(.secondary).monospacedDigit()
                        Button(T("清除")) { Cache.clear(); refresh() }.disabled(cacheBytes == 0)
                    }
                }
            } footer: {
                Text(T("圖庫、專案、匯入的照片和匯出的圖都放在資料夾（~/Library/Application Support/Pearlite），可以自己整理。快取是預覽和縮圖，清除後會在需要時重畫。"))
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
        .formStyle(.grouped)
        .fixedSize(horizontal: false, vertical: true)
        .onAppear { refresh() }
    }

    // 介面語言：寫進 Pearlite 自己的 AppleLanguages（跟隨系統＝拿掉），重新開啟後生效
    @State private var language = GeneralSettings.currentLanguage()
    @State private var startLanguage = GeneralSettings.currentLanguage()
    static func currentLanguage() -> String {
        guard let l = (UserDefaults.standard.persistentDomain(forName: Bundle.main.bundleIdentifier ?? "app.pearlite.Pearlite")?["AppleLanguages"] as? [String])?.first
        else { return "system" }
        return l.hasPrefix("en") ? "en" : (l.hasPrefix("zh-Hans") ? "zh-Hans" : "zh-Hant")
    }
    private func setLanguage(_ l: String) {
        language = l
        if l == "system" { UserDefaults.standard.removeObject(forKey: "AppleLanguages") }
        else { UserDefaults.standard.set([l], forKey: "AppleLanguages") }
    }
    private func relaunch() {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/sh")
        p.arguments = ["-c", "sleep 1; exec /usr/bin/open \"$0\"", Bundle.main.bundlePath]      // 路徑當參數傳，不拼進指令
        try? p.run()
        NSApp.terminate(nil)
    }

    @State private var cacheBytes: Int64 = 0
    private var cacheText: String { cacheBytes == 0 ? T("沒有快取") : ByteCountFormatter.string(fromByteCount: cacheBytes, countStyle: .file) }
    private func refresh() { cacheBytes = Cache.size() }
}

/// 快取（~/Library/Caches/app.pearlite.Pearlite/engine）：引擎畫的預覽圖、縮圖。清除只刪裡面的檔案、留下資料夾（引擎還在用）；
/// 同一層系統自己的快取（文字辨識的模型）不動
enum Cache {
    static let root = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Caches/app.pearlite.Pearlite/engine", isDirectory: true)

    private static func files() -> [URL] {
        guard let e = FileManager.default.enumerator(at: root, includingPropertiesForKeys: [.isRegularFileKey, .fileSizeKey]) else { return [] }
        return e.compactMap { $0 as? URL }.filter { (try? $0.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true }
    }
    static func size() -> Int64 {
        files().reduce(0) { $0 + Int64((try? $1.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0) }
    }
    static func clear() {
        for u in files() { try? FileManager.default.removeItem(at: u) }
    }
}

private struct AppearanceSettings: View {
    @AppStorage("newFigureColumns") private var columns = 2
    @AppStorage("titleBoxStyle") private var titleBoxStyle = "white"
    @AppStorage("figurePickerMode") private var pickerMode = "grid"
    @AppStorage("uiTheme") private var theme = "native"

    var body: some View {
        Form {
            Section {
                Picker(T("介面風格"), selection: $theme) {
                    ForEach(UITheme.allCases) { Text($0.title).tag($0.rawValue) }
                }
                .pickerStyle(.segmented)
            } footer: {
                Text(T("只改變 App 的外觀，圖和匯出的檔案不受影響。")).font(.caption).foregroundStyle(.secondary)
            }
            if L10n.lang != "en" {                                  // 英文名稱比較長，側邊欄一律一欄
                Section(T("側邊欄")) {
                    Picker(T("「新圖」"), selection: $columns) {
                        Text(T("一欄")).tag(1)
                        Text(T("兩欄")).tag(2)
                    }
                    .pickerStyle(.segmented)
                }
            }
            Section(T("設定面板")) {
                Picker(T("標題輸入框"), selection: $titleBoxStyle) {
                    Text(T("白底")).tag("white")
                    Text(T("灰底")).tag("gray")
                }
                .pickerStyle(.segmented)
                Picker(T("拼版選圖預設顯示"), selection: $pickerMode) {
                    Text(T("縮圖")).tag("grid")
                    Text(T("名稱")).tag("list")
                }
                .pickerStyle(.segmented)
            }
        }
        .formStyle(.grouped)
        .fixedSize(horizontal: false, vertical: true)
    }
}

/// 識圖：內建、Gleaner、自己的模型
private struct OCRSettings: View {
    @EnvironmentObject var store: Store
    @AppStorage("ocrSource") private var source = OCRSource.builtin.rawValue
    @AppStorage("ocrService") private var service = OCRService.claude.rawValue
    @AppStorage("ocrURL") private var url = ""
    @State private var key = ""
    @State private var model = ""
    @State private var models: [String] = []
    @State private var status = ""
    @State private var working = false

    private var svc: OCRService { OCRService(rawValue: service) ?? .claude }
    private var picked: OCRSource { OCRSource.available.contains { $0.rawValue == source } ? OCRSource(rawValue: source)! : .builtin }

    var body: some View {
        Form {
            Section {
                Picker(T("辨識方式"), selection: Binding(get: { picked.rawValue }, set: { source = $0; status = "" })) {
                    ForEach(OCRSource.available) { Text($0.title).tag($0.rawValue) }
                }
                .pickerStyle(.segmented)
            } footer: {
                Text(picked.note).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            if picked == .api {
                Section {
                    Picker(T("服務"), selection: $service) { ForEach(OCRService.allCases) { Text($0.title).tag($0.rawValue) } }
                    if svc == .other { TextField(T("網址"), text: $url, prompt: Text(verbatim: "http://localhost:11434/v1")) }
                    SecureField(T("API 金鑰"), text: $key, prompt: Text(svc == .other ? T("不需要時留空") : ""))
                        .onSubmit { saveKey() }
                    HStack {
                        TextField(T("模型"), text: $model).onSubmit { svc.model = model }
                        Menu {
                            ForEach(models, id: \.self) { m in Button(m) { model = m; svc.model = m } }
                            if !models.isEmpty { Divider() }
                            Button(T("讀取可用的模型")) { run { models = try await ModelOCR.models(svc); status = models.isEmpty ? T("沒有可用的模型") : T("找到 \(models.count) 個模型") } }
                        } label: { Image(systemName: "chevron.up.chevron.down") }
                            .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                    }
                    LabeledContent {
                        Button(T("測試")) {
                            run {
                                guard let u = ModelOCR.sample() else { return }
                                let t = try await store.readTablePicture(u, .api)
                                status = t.rows.contains { $0.contains("12.13") } ? T("可以使用") : T("有回應，但讀出來的內容不對，換一個模型試試")
                            }
                        }
                        .disabled(working)
                    } label: {
                        HStack(spacing: 6) {
                            if working { ProgressView().controlSize(.small) }
                            Text(status.isEmpty ? T("測試會傳送一張小表格") : status).foregroundStyle(.secondary).font(.callout).fixedSize(horizontal: false, vertical: true)
                        }
                    }
                } footer: {
                    Text(T("金鑰只存在這台 Mac 的鑰匙圈。")).font(.caption).foregroundStyle(.secondary)
                }
            }
        }
        .formStyle(.grouped)
        .fixedSize(horizontal: false, vertical: true)
        .onAppear { load() }
        .onChange(of: service) { load() }
        .onDisappear { saveKey(); svc.model = model }
    }

    private func load() { key = svc.key; model = svc.model; models = []; status = "" }
    private func saveKey() { if key != svc.key { svc.key = key } }
    private func run(_ f: @escaping () async throws -> Void) {
        saveKey(); svc.model = model; working = true; status = ""
        Task { do { try await f() } catch { status = error.localizedDescription }; working = false }
    }
}
