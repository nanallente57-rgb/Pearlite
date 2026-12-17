// Pearlite 2：App 進入點、主視窗、選單。
import AppKit
import SwiftUI
import UniformTypeIdentifiers

final class AppDelegate: NSObject, NSApplicationDelegate {
    static var keepInBackground: Bool { UserDefaults.standard.bool(forKey: "keepInBackground") }

    func applicationWillFinishLaunching(_ notification: Notification) {
        UserDefaults.standard.register(defaults: ["keepInBackground": true])
        // 捲軸一律用細的浮動樣式（觸控板那種：半透明、捲動時才出現），接滑鼠時也不會變成粗黑的傳統捲軸。
        // 只寫在 Pearlite 自己的設定裡，不動系統設定
        UserDefaults.standard.set("WhenScrolling", forKey: "AppleShowScrollBars")
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        #if UITEST
        UITest.start()
        #else
        AppIcon.restore()
        #endif
        // 主視窗關掉、又設定成常駐選單列 → 收起 Dock 圖示，只留選單列
        NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification, object: nil, queue: .main) { n in
            guard let w = n.object as? NSWindow, PearliteApp.isMain(w) else { return }
            DispatchQueue.main.async {
                guard AppDelegate.keepInBackground, !NSApp.windows.contains(where: { PearliteApp.isMain($0) && $0.isVisible }) else { return }
                NSApp.setActivationPolicy(.accessory)
            }
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { !AppDelegate.keepInBackground }

    /// 在背景時再從 Spotlight 或 Finder 打開 Pearlite：SwiftUI 會自己開主視窗，這裡只把 Dock 圖示叫回來
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag { NSApp.setActivationPolicy(.regular) }
        return true
    }

    func applicationWillTerminate(_ notification: Notification) {
        MainActor.assumeIsolated {
            PearliteApp.store.engine.stop()
        }
    }
}

@main
struct PearliteApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var delegate
    @MainActor static let store = Store()
    @StateObject private var store = PearliteApp.store
    @AppStorage("keepInBackground") private var keepInBackground = true

    /// 三套圖示（App 圖示＋選單列小圖示）
    static let icons: [(id: String, title: String)] = [
        ("spiral-blue", "Golden Spiral"), ("phyllo-paper", "Sunflower"), ("ellipse-pearl", "Golden Ellipse"),
    ]

    static func isMain(_ w: NSWindow) -> Bool { w.identifier?.rawValue.hasPrefix("main") == true }

    /// 叫回主視窗（還開著就拿到最前面，關掉了就重開一個）
    @MainActor static func showMain() {
        NSApp.setActivationPolicy(.regular)
        if let w = NSApp.windows.first(where: isMain) {
            w.makeKeyAndOrderFront(nil)
        } else {
            store.openMain?()
        }
        NSApp.activate(ignoringOtherApps: true)
    }

    /// 設定視窗拿到最前面。已經開著、但在後面或別的桌面時，系統的「打開設定」不會把它叫出來，看起來像沒反應
    @MainActor static func frontSettings() {
        DispatchQueue.main.async {
            NSApp.activate(ignoringOtherApps: true)
            guard let w = NSApp.windows.first(where: { $0.identifier?.rawValue == "com_apple_SwiftUI_Settings_window" }) else { return }
            w.collectionBehavior.insert(.moveToActiveSpace)
            w.makeKeyAndOrderFront(nil)
        }
    }

    /// 選單列圖示：跟著 App 圖示（黃金螺線／向日葵葉序）
    static func statusImage(_ preset: String) -> NSImage {
        let img = NSImage(named: "StatusIcon-\(preset)")
            ?? NSImage(systemSymbolName: "chart.xyaxis.line", accessibilityDescription: "Pearlite")!
        img.isTemplate = true
        img.accessibilityDescription = "Pearlite"
        return img
    }

    var body: some Scene {
        WindowGroup("Pearlite", id: "main") {
            ContentView()
                .environmentObject(store)
                .frame(minWidth: 980, minHeight: 620)
                .task { await store.boot() }
        }
        .commands {
            CommandGroup(replacing: .saveItem) {
                Button(T("儲存")) { if store.project == nil { store.save() } else { store.message = T("專案會自動儲存") } }.keyboardShortcut("s")
                Button(T("匯出 PDF 和 PNG")) {
                    Task {
                        if store.project != nil { await store.exportProject(formats: ["pdf", "png"]) }
                        else { await store.export(formats: ["pdf", "png"]) }
                    }
                }.keyboardShortcut("e")
                Divider()
                // 放數據：交給設定面板裡的表格（目前這一頁）
                Group {
                    Button(T("匯入數據…")) { store.send(.importFile) }.keyboardShortcut("i", modifiers: [.command, .shift])
                    Button(T("貼上表格")) { store.send(.paste) }.keyboardShortcut("v", modifiers: [.command, .shift])
                    Button(T("識圖…")) { store.send(.snap) }.keyboardShortcut("o", modifiers: [.command, .shift])
                }
                .disabled(!store.canUseTable)
                Divider()
                Button(T("執行範本程式…")) {
                    let panel = NSOpenPanel()
                    panel.directoryURL = Store.templatesFolder()
                    panel.allowedContentTypes = [.pythonScript]
                    panel.message = T("選擇範本程式")
                    if panel.runModal() == .OK, let url = panel.url { Task { await store.runScript(url) } }
                }.keyboardShortcut("r")
            }
            CommandGroup(after: .sidebar) {
                Button(store.showPanel ? T("隱藏設定面板") : T("顯示設定面板")) { store.showPanel.toggle() }
                    .keyboardShortcut("i", modifiers: [.command, .option])
            }
            CommandGroup(replacing: .help) {
                Button(T("使用手冊")) { NSWorkspace.shared.open(Engine.base.appendingPathComponent("manual-\(L10n.lang).html")) }
                Button(T("範本資料夾")) { NSWorkspace.shared.open(Store.templatesFolder()) }
                Button(T("資料夾")) { Store.openDataFolder() }
                Button(T("匯出資料夾")) {
                    try? FileManager.default.createDirectory(at: DataDir.exports, withIntermediateDirectories: true)
                    NSWorkspace.shared.open(DataDir.exports)
                }
            }
        }

        Settings {                                     // Pearlite › 設定…（⌘,）
            SettingsView().environmentObject(store)
        }

        MenuBarExtra(isInserted: $keepInBackground) {
            StatusMenu().environmentObject(store)
        } label: {
            Image(nsImage: PearliteApp.statusImage(store.iconPreset))
        }
        .menuBarExtraStyle(.window)                     // 面板（Pearlite 自己的樣子，跟著介面風格），不是系統的文字選單
    }
}

// ── 選單列圖示的選單：打開 Pearlite、直接用某個範本開新圖、最近的圖 ─────────────────
struct StatusMenu: View {
    @EnvironmentObject var store: Store
    @Environment(\.openWindow) private var openWindow
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openSettings) private var openSettings
    @AppStorage("uiTheme") private var theme = "native"      // 跟著介面風格換顏色、標題字

    /// 新圖的順序和側邊欄一樣：照片、線掃在前，拼版最後
    private var kinds: [Spec] {
        let k = store.figureKinds
        return k.photos.sorted { $0.id == "photo" && $1.id != "photo" } + k.charts + store.specs.filter { $0.id == "multi" }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            header
            section(T("新圖")) {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: L10n.lang == "en" ? 2 : 3),
                          spacing: 4) {
                    ForEach(kinds) { s in
                        row(s.name, icon: Image(nsImage: TemplateIcon.image(s.id))) { store.newDoc(from: s) }
                            .help(s.desc)
                    }
                }
            }
            if !store.myDocs.isEmpty {
                Divider()
                // 最近：縮圖小卡（和拼版選圖一樣），兩排六張
                section(T("最近")) {
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 6), GridItem(.flexible(), spacing: 6), GridItem(.flexible(), spacing: 6)],
                              spacing: 6) {
                        ForEach(store.myDocs.prefix(6), id: \.self) { url in
                            RecentCard(url: url) { store.open(url); show(); dismiss() }
                        }
                    }
                }
            }
            if !store.projects.isEmpty {
                Divider()
                section(T("專案")) {
                    VStack(spacing: 2) {
                        ForEach(store.projects.prefix(4), id: \.self) { url in
                            let on = store.activeProject == url
                            row(url.pearliteName,
                                icon: Image(systemName: (store.projectInfo[url]?.kind == "collection" ? "books.vertical" : "doc.text") + (on ? ".fill" : ""))) {
                                store.openedByClick = nil
                                store.openProject(url)
                            }
                        }
                    }
                }
            }
        }
        .padding(14)
        .frame(width: 320)
        .background { if let c = Theme.window { c } }
        .themeTint()
        .preferredColorScheme(Theme.windowScheme)
        .id(theme)
    }

    private var header: some View {
        HStack(spacing: 10) {
            Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 26, height: 26)
            VStack(alignment: .leading, spacing: 0) {
                Text("Pearlite").font(Theme.titleFont(15))
                if let n = store.activeProjectName {
                    Text(n).font(.caption).foregroundStyle(.tint).lineLimit(1)
                }
            }
            Spacer()
            iconButton("macwindow", help: T("打開 Pearlite")) { show() }
            iconButton("folder", help: T("打開資料夾（圖庫、專案、照片、匯出）")) { Store.openDataFolder(); dismiss() }
            iconButton("gearshape", help: T("設定")) { dismiss(); openSettings(); PearliteApp.frontSettings() }
            iconButton("power", help: T("結束 Pearlite")) { NSApp.terminate(nil) }
                .keyboardShortcut("q")
        }
    }

    private func section<C: View>(_ title: String, @ViewBuilder _ content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            content()
        }
    }

    /// 一列（或一格）：圖示＋名字，滑過有淡淡的底；點了就打開主視窗、收起選單
    private func row(_ title: String, icon: Image, action: @escaping () -> Void) -> some View {
        StatusRow(title: title, icon: icon) { action(); show(); dismiss() }
    }

    private func iconButton(_ name: String, help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: name).frame(width: 26, height: 26).contentShape(Rectangle()) }
            .buttonStyle(.plain).foregroundStyle(.secondary).help(help)
    }

    private func show() {
        if store.openMain == nil { store.openMain = { openWindow(id: "main") } }
        PearliteApp.showMain()
    }
}

/// 選單列面板「最近」的一張：縮圖＋名字，滑過時有底色
struct RecentCard: View {
    let url: URL
    let action: () -> Void
    @EnvironmentObject var store: Store
    @State private var hover = false

    var body: some View {
        let name = url.pearliteName
        Button(action: action) {
            VStack(spacing: 3) {
                SlotThumb(ref: store.ref(for: url), size: 46, height: 52)
                Text(name).font(.caption2).lineLimit(1).truncationMode(.middle).frame(maxWidth: .infinity)
            }
            .padding(4)
            .background(RoundedRectangle(cornerRadius: Theme.radiusCard).fill(hover ? Theme.hoverFill : Color.primary.opacity(0.04)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(name)
        .onHover { hover = $0 }
    }
}

/// 選單列面板的一列：圖示（強調色）＋名字，滑過時有底色
struct StatusRow: View {
    let title: String
    let icon: Image
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 7) {
                icon.foregroundStyle(.tint).frame(width: 18)
                Text(title).lineLimit(1).truncationMode(.middle)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 7).padding(.vertical, 5)
            .background(RoundedRectangle(cornerRadius: Theme.radiusSmall).fill(hover ? Theme.hoverFill : .clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
    }
}

struct ContentView: View {
    @EnvironmentObject var store: Store
    @Environment(\.openWindow) private var openWindow
    @State private var formats: Set<String> = ["pdf", "png"]
    @AppStorage("uiTheme") private var theme = "native"      // 介面風格（設定 › 外觀）

    var body: some View {
        split
            .windowSurface()
            .themeTint()
            .preferredColorScheme(Theme.windowScheme)
            .id(theme)                                       // 換風格：整個介面照新的樣子重畫（資料都在 store，不會掉）
    }

    private var split: some View {
        NavigationSplitView {
            SidebarView()
                .sidebarSurface()
                .navigationSplitViewColumnWidth(min: 190, ideal: 210, max: 280)
        } detail: {
            Group {
                if store.project != nil { ProjectView() } else { PearliteDetail() }
            }

                .navigationTitle(store.project?.name ?? store.doc?.name ?? "Pearlite")
                .toolbar(removing: .title)              // 名字已經在畫布上（可以直接改），工具列不重複
                .onAppear {
                    store.openMain = { openWindow(id: "main") }
                    NSApp.setActivationPolicy(.regular)
                    EditingResigner.install()           // 點到輸入框以外的地方就結束輸入
                }
                .toolbar {
                    ToolbarSpacer(.flexible)            // 按鈕靠右
                    if store.project == nil { ToolbarItemGroup {
                        Button { store.save() } label: { Label(T("儲存"), systemImage: "square.and.arrow.down") }
                        Menu {
                            ForEach([("pdf", "PDF"), ("png", "PNG"), ("tiff", "TIFF（600 dpi）"), ("svg", "SVG")], id: \.0) { f in
                                Toggle(f.1, isOn: Binding(get: { formats.contains(f.0) }, set: { if $0 { formats.insert(f.0) } else { formats.remove(f.0) } }))
                            }
                            Divider()
                            Button(T("匯出")) { Task { await store.export(formats: Array(formats).sorted()) } }
                        } label: { Label(T("匯出"), systemImage: "square.and.arrow.up") }
                    } }
                    ToolbarItem {
                        Button { store.showPanel.toggle() } label: { Label(T("設定面板"), systemImage: "sidebar.right") }
                            .help(T("顯示或隱藏設定面板 ⌥⌘I"))
                    }
                }
        }
    }
}

// ── 畫布＋浮在右邊的玻璃設定面板（可以收進右邊）──────────────────────────
struct PearliteDetail: View {
    @EnvironmentObject var store: Store
    private let width: CGFloat = 360

    var body: some View {
        FigureCanvas(insets: EdgeInsets(top: 0, leading: 0, bottom: 0, trailing: store.showPanel ? width + 16 : 40)) {
            Group {
                if store.showPanel {
                    panel.transition(.move(edge: .trailing).combined(with: .opacity))
                } else {
                    handle.transition(.move(edge: .trailing).combined(with: .opacity))
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .trailing)
        }
        .animation(.snappy(duration: 0.32), value: store.showPanel)
        .onDrop(of: [.fileURL, .plainText], isTargeted: nil) { providers in     // 從 Finder 拖檔案進來＝匯入（只收這種圖用得到的）
            for pr in providers where !pr.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) && pr.canLoadObject(ofClass: NSString.self) {
                _ = pr.loadObject(ofClass: NSString.self) { s, _ in       // 從左邊圖庫拖一張圖到拼版：加一格
                    guard let s = s as? String, s.hasPrefix("pearlite-ref:") else { return }
                    DispatchQueue.main.async {
                        guard store.doc?.template == "multi" else { store.message = T("圖庫的圖可以拖到拼版或專案裡"); return }
                        FigureList.edit(store, store.spec?.figures ?? "panels") { $0.append(String(s.dropFirst(10))) }
                    }
                }
            }
            var urls: [URL] = []
            let g = DispatchGroup()
            for pr in providers where pr.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
                g.enter()
                _ = pr.loadObject(ofClass: URL.self) { u, _ in if let u { DispatchQueue.main.async { urls.append(u) } }; g.leave() }
            }
            g.notify(queue: .main) { DispatchQueue.main.async { if !urls.isEmpty { store.handleCanvasDrop(urls) } } }
            return true
        }
    }

    private var panel: some View {
        // 標題列浮在內容上面：往下捲時內容從標題底下淡出（macOS 26 的捲動邊緣效果），不會和標題疊在一起
        // 右邊欄不收拖進來的檔案（只有中間畫布收；表格自己的匯入照舊）
        InspectorView(glass: true)
            .onDrop(of: [.fileURL, .plainText], isTargeted: nil) { _ in false }
            .frame(maxHeight: .infinity)          // 載入中也讓標題列留在最上面
            .scrollEdgeEffectStyle(.soft, for: .top)
            .safeAreaBar(edge: .top, spacing: 0) { panelHeader }
            .clipShape(.rect(cornerRadius: Theme.panelRadius))
            .frame(width: width)
            .frame(maxHeight: .infinity)
            .panelSurface()
            .padding(12)
    }

    private var panelHeader: some View {
        HStack {
            Text(T("設定")).font(.headline)
            Spacer()
            Button { store.showPanel = false } label: { Image(systemName: "chevron.right.2").fontWeight(.semibold) }
                .buttonStyle(.borderless).foregroundStyle(.secondary)
                .help(T("隱藏設定面板 ⌥⌘I"))
                .accessibilityLabel(T("隱藏設定面板"))
        }
        .padding(.horizontal, 20).padding(.top, 14).padding(.bottom, 6)
        .contentShape(Rectangle())
        .gesture(DragGesture(minimumDistance: 12).onEnded { v in
            if v.translation.width > 60 { store.showPanel = false }
        })
    }

    /// 收起來時貼在右邊的小把手：點一下或往左拖就展開
    private var handle: some View {
        Button { store.showPanel = true } label: {
            VStack(spacing: 6) {
                Image(systemName: "chevron.left.2").font(.caption.weight(.bold))
                Text(T("設")).font(.caption)
                Text(T("定")).font(.caption)
            }
            .foregroundStyle(.secondary)
            .frame(width: 28, height: 104)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .glassEffect(.regular.interactive(), in: .rect(cornerRadius: 14))
        .simultaneousGesture(DragGesture(minimumDistance: 8).onEnded { v in
            if v.translation.width < -30 { store.showPanel = true }
        })
        .help(T("顯示設定面板 ⌥⌘I"))
        .padding(.trailing, 8)
    }
}

// ── 左邊：新圖＋專案＋圖庫 ─────────────────────────────────────────────
struct SidebarView: View {
    @EnvironmentObject var store: Store
    @AppStorage("newFigureColumns") private var columns = 2     // 「新圖」一欄或兩欄（設定 › 外觀）
    @State private var query = ""

    /// 新圖的順序：和拼版選種類一樣，照片、線掃在前，拼版最後
    /// 從照片開始的（照片、線掃）和從數據開始的（圖表，最後是拼版）：中間一條細線隔開
    private var photoKinds: [Spec] { store.figureKinds.photos.sorted { $0.id == "photo" && $1.id != "photo" } }
    /// 圖庫現在列出來的圖（選中專案時只有它的）
    private var listed: [URL] { store.activeProject == nil ? store.myDocs : store.myDocs.filter { store.scopeRefs.contains(store.ref(for: $0)) } }
    /// 清單裡有可以收合的類別時，系統會把所有列往右讓出三角形的位置；圖庫是空的就沒有。「新圖」自己畫的列要跟著對齊
    private var rowInset: CGFloat { listed.isEmpty ? 6 : 15 }
    private var chartKinds: [Spec] { store.figureKinds.charts + store.specs.filter { $0.id == "multi" } }

    var body: some View {
        List(selection: Binding(get: { store.selection }, set: { pick($0) })) {
            if !query.isEmpty {
                searchResults
            } else {
                content
            }
        }
        .listStyle(.sidebar)
        .searchable(text: $query, placement: .sidebar, prompt: store.activeProjectName.map { T("搜尋「\($0)」的圖") } ?? T("搜尋圖庫"))
    }

    /// 搜尋：圖庫裡名字有這幾個字的圖（選中專案時只找它的）
    @ViewBuilder private var searchResults: some View {
        let lib = store.activeProject == nil ? store.myDocs : store.myDocs.filter { store.scopeRefs.contains(store.ref(for: $0)) }
        let hits = lib.filter { $0.pearliteName.localizedCaseInsensitiveContains(query) }
        Section(hits.isEmpty ? T("找不到「\(query)」") : T("找到 \(hits.count) 張")) {
            ForEach(hits, id: \.self) { url in docRow(url) }
        }
    }

    @ViewBuilder private var content: some View {
            Section(T("新圖")) {
                if columns >= 2 && L10n.lang != "en" {             // 英文名稱比較長：一律一欄，字才不會被截掉
                    VStack(spacing: 5) {
                        newGrid(photoKinds)
                        Divider().padding(.horizontal, 8)
                        newGrid(chartKinds)
                    }
                    .listRowInsets(EdgeInsets(top: 0, leading: 8, bottom: 0, trailing: 8))
                } else {
                    // 整塊是清單的一列：清單會把每一列撐到一樣高，分隔線單獨一列會空很大一塊
                    VStack(spacing: 0) {
                        ForEach(photoKinds) { s in newRow(s) }
                        Divider().padding(.leading, rowInset + 6).padding(.trailing, 14).padding(.vertical, 5)
                        ForEach(chartKinds) { s in newRow(s) }
                    }
                    .listRowInsets(EdgeInsets(top: 0, leading: -rowInset, bottom: 0, trailing: -6))
                }
            }
            Section {
                ForEach(store.projects, id: \.self) { url in
                    let on = store.activeProject == url
                    Label {
                        Text(url.pearliteName).fontWeight(on ? .semibold : .regular)
                    } icon: {
                        SideIcon { Image(systemName: (store.projectInfo[url]?.kind == "collection" ? "books.vertical" : "doc.text") + (on ? ".fill" : "")) }
                    }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())                 // 整列都算（點在空白處也能再點一次取消）
                        .tag("p:" + url.path)
                        .listRowBackground(on ? RoundedRectangle(cornerRadius: Theme.radiusSmall).fill(Theme.selectFill).padding(.horizontal, 10) : nil)
                        .simultaneousGesture(TapGesture().onEnded { store.tapProject(url) })
                        .help(on ? T("已選中：圖庫只顯示這個專案的圖。再點一次取消") : T("選中這個專案"))
                        .contextMenu {
                            Button(T("在 Finder 中顯示")) { NSWorkspace.shared.activateFileViewerSelecting([url]) }
                            Button(T("移到垃圾桶"), role: .destructive) { store.deleteProject(url) }
                        }
                }
                if store.projects.isEmpty, !store.specs.isEmpty {           // 開啟中還沒讀到專案時先不顯示
                    HStack(spacing: 6) {
                        Button(T("新論文")) { store.newProject(kind: "paper") }
                        Button(T("新彙整")) { store.newProject(kind: "collection") }
                    }
                    .controlSize(.small)
                    .help(T("論文：一篇論文的 Figure 1…、補充資料 S1…；彙整：畢業論文、申報書、綜述，可以把整篇論文放進來當一章"))
                }
            } header: {
                HStack {
                    Text(T("專案"))
                    Spacer()
                    Menu {
                        Button(T("新論文")) { store.newProject(kind: "paper") }
                        Button(T("新彙整")) { store.newProject(kind: "collection") }
                    } label: { Image(systemName: "plus") }
                        .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                        .help(T("新專案"))
                }
            }
            Section {
                if store.myDocs.isEmpty, !store.specs.isEmpty {
                    Text(T("還沒有存過圖")).font(.callout).foregroundStyle(.tertiary)
                }
                let lib = listed
                if lib.count > 3 {                              // 最近改過的幾張（和下面的分類重複列出，找起來快）
                    DisclosureGroup(isExpanded: expanded("recent")) {
                        ForEach(lib.prefix(5), id: \.self) { url in docRow(url, tag: "r:") }
                    } label: { Label { Text(T("最近")) } icon: { SideIcon { Image(systemName: "clock") } } }
                }
                if store.activeProject != nil && lib.isEmpty && !store.myDocs.isEmpty {
                    Text(T("這個專案還沒有圖")).font(.callout).foregroundStyle(.tertiary)
                }
                ForEach(SidebarView.kinds, id: \.0) { kind, title, icon in
                    let docs = lib.filter { Store.kind(ofTemplate: store.docTemplates[$0]) == kind }
                    if !docs.isEmpty {
                        DisclosureGroup(isExpanded: expanded(kind)) {
                            ForEach(docs, id: \.self) { url in docRow(url) }
                        } label: {
                            HStack(spacing: 6) {
                                Label { Text(title) } icon: { SideIcon { Image(systemName: icon) } }
                                Spacer(minLength: 4)
                                Text("\(docs.count)").font(.caption).foregroundStyle(.tertiary).monospacedDigit()
                            }
                        }
                    }
                }
            } header: {
                HStack(spacing: 6) {
                    Text(T("圖庫"))
                    Spacer(minLength: 2)
                    if let name = store.activeProjectName {     // 選中專案時：只列它的圖；按 ✕ 看整個圖庫
                        Button { store.deactivateProject() } label: {
                            HStack(spacing: 3) {
                                Text(name).lineLimit(1).truncationMode(.middle)
                                Image(systemName: "xmark").font(.system(size: 8, weight: .bold))
                            }
                            .font(.caption)
                            .padding(.horizontal, 7).padding(.vertical, 2)
                            .foregroundStyle(.tint)
                            .background(Capsule().fill(Theme.selectFill))
                        }
                        .buttonStyle(.plain)
                        .help(T("只看「\(name)」的圖；按一下看整個圖庫"))
                    }
                }
            }
    }

    /// 兩欄時的一格：看起來和側邊欄的一列一樣（圖示＋名字），目前這一種有選取底色
    /// 一欄時的一列：大小、位置和清單自己的列一樣
    private func newRow(_ s: Spec) -> some View {
        let on = store.selection == "t:" + s.id
        return Button { store.newDoc(from: s) } label: {
            Label { Text(s.name).fontWeight(on ? .medium : .regular) } icon: { SideIcon { Image(nsImage: TemplateIcon.image(s.id)) } }
                .padding(.leading, rowInset)
                .frame(maxWidth: .infinity, minHeight: 32, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 8).fill(on ? Color.primary.opacity(0.08) : .clear))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(s.desc)
    }

    private func newGrid(_ kinds: [Spec]) -> some View {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 2), GridItem(.flexible(), spacing: 2)], spacing: 2) {
            ForEach(kinds) { s in newCell(s) }
        }
    }

    private func newCell(_ s: Spec) -> some View {
        let on = store.selection == "t:" + s.id
        return Button { store.newDoc(from: s) } label: {
            HStack(spacing: 6) {
                Image(nsImage: TemplateIcon.image(s.id)).foregroundStyle(.tint)
                Text(s.name).lineLimit(1)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 8).padding(.vertical, 5)
            .background(RoundedRectangle(cornerRadius: 6).fill(on ? Color.primary.opacity(0.1) : .clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(s.desc)
    }

    /// 圖庫分四類（照片、線掃、圖表、拼版）；每類可以收起來
    static let kinds: [(String, String, String)] = [("photo", T("照片"), "photo"), ("linescan", T("線掃"), "waveform.path.ecg"),
                                                     ("chart", T("圖表"), "chart.xyaxis.line"), ("multi", T("拼版"), "square.grid.2x2")]
        .map { ($0.0, L10n.tr($0.1), $0.2) }
    @AppStorage("libOpen") private var opened = "recent"     // 打開的類別（逗號分隔）：預設只開「最近」，其他收起來看張數

    private func expanded(_ kind: String) -> Binding<Bool> {
        Binding(get: { opened.split(separator: ",").contains(Substring(kind)) }, set: { open in
            var set = Set(opened.split(separator: ",").map(String.init))
            if open { set.insert(kind) } else { set.remove(kind) }
            opened = set.sorted().joined(separator: ",")
        })
    }

    private func docRow(_ url: URL, tag: String = "d:") -> some View {
        Label { Text(url.pearliteName) } icon: {
            SideIcon { Image(nsImage: TemplateIcon.image(store.docTemplates[url] == "grouped" ? "bar" : (store.docTemplates[url] ?? "line"))) }
        }
        .tag(tag + url.path)
        .onDrag { NSItemProvider(object: ("pearlite-ref:" + store.ref(for: url)) as NSString) }   // 拖進專案、拼版
        .contextMenu {
            if !store.projects.isEmpty {
                Menu(T("加入專案")) {
                    ForEach(store.projects, id: \.self) { p in
                        Button(p.pearliteName) { store.addToProject(store.ref(for: url), p) }
                    }
                }
                Divider()
            }
            Button(T("在 Finder 中顯示")) { NSWorkspace.shared.activateFileViewerSelecting([url]) }
            Button(T("移到垃圾桶"), role: .destructive) { store.deleteDoc(url) }
        }
    }

    private func pick(_ tag: String?) {
        guard let tag else { return }
        if tag.hasPrefix("t:"), let s = store.specs.first(where: { "t:" + $0.id == tag }) { store.newDoc(from: s) }
        else if tag.hasPrefix("d:") || tag.hasPrefix("r:") { store.open(URL(fileURLWithPath: String(tag.dropFirst(2)))) }
        else if tag.hasPrefix("p:") {
            let u = URL(fileURLWithPath: String(tag.dropFirst(2)))
            store.openedByClick = (u, Date())
            store.openProject(u)
        }
    }
}
