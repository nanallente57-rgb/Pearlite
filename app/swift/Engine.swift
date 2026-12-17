// Pearlite 2：和 Python 繪圖服務（engine/server.py）溝通。一行 JSON 請求、一行 JSON 回應。
import Foundation

enum EngineError: LocalizedError {
    case notRunning, badReply(String), failed(String, String?)
    var errorDescription: String? {
        switch self {
        case .notRunning: return T("繪圖還沒準備好，請稍候再試一次；一直這樣的話請重新開啟 Pearlite。")
        case .badReply: return T("畫圖時發生問題，請再試一次。")
        case .failed(let e, _): return e
        }
    }
    var detail: String? { if case .failed(_, let d) = self { return d }; return nil }
}

/// 使用者的資料（圖庫、專案、匯入的照片、匯出的圖）：和 App、引擎分開放，可以自己打開來整理
/// ~/Library/Application Support/Pearlite（macOS 放 App 資料的地方，在本機、不會同步到 iCloud）
enum DataDir {
    #if UITEST
    static let root = URL(fileURLWithPath: ProcessInfo.processInfo.environment["PEARLITE_TEST_ROOT"]!, isDirectory: true)
    #else
    static let root = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Application Support/Pearlite", isDirectory: true)
    #endif
    // 資料夾名稱一律英文（Pearlite 裡照介面語言顯示）
    static let library = root.appendingPathComponent("Library", isDirectory: true)
    static let projects = root.appendingPathComponent("Projects", isDirectory: true)
    static let images = root.appendingPathComponent("images", isDirectory: true)
    static let exports = root.appendingPathComponent("Exports", isDirectory: true)
    /// 圖裡存的相對路徑（images/…）：先找資料夾，找不到再找 App 附的範例（data/…）
    static func resolve(_ rel: String) -> URL {
        if rel.hasPrefix("/") { return URL(fileURLWithPath: rel) }
        let u = root.appendingPathComponent(rel)
        if FileManager.default.fileExists(atPath: u.path) { return u }
        return Engine.base.appendingPathComponent(rel)
    }
}

final class Engine: @unchecked Sendable {
    /// App 裡附的東西（引擎、Python、範例數據、範本程式）：只讀，什麼都不寫進去（寫了簽名就壞了）
    static let base = Bundle.main.resourceURL!
    /// App 自己帶的 Python，不用另外安裝，也不碰電腦上其他的 Python
    static let python = base.appendingPathComponent("python/bin/PearliteEngine")
    /// 執行 App 自己的 Python 用的環境：不受使用者自己設的 PYTHON… 影響
    static func environment() -> [String: String] {
        var env = ProcessInfo.processInfo.environment.filter { !$0.key.hasPrefix("PYTHON") }
        env["PYTHONHOME"] = base.appendingPathComponent("python").path
        env["PYTHONNOUSERSITE"] = "1"; env["PYTHONDONTWRITEBYTECODE"] = "1"; env["PYTHONIOENCODING"] = "utf-8"
        env["LANG"] = "en_US.UTF-8"; env["LC_ALL"] = "en_US.UTF-8"
        env["MPLBACKEND"] = "Agg"
        env["MPLCONFIGDIR"] = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Caches/app.pearlite.Pearlite/fonts").path
        env["PEARLITE_LANG"] = L10n.lang; env["PEARLITE_L10N"] = base.path
        env["PEARLITE_DATA"] = DataDir.root.path          // 圖庫、照片、匯出在哪裡
        return env
    }
    private var process: Process?
    private var input: FileHandle?
    private var output: FileHandle?
    private var buffer = Data()
    private let queue = DispatchQueue(label: "pearlite.engine")   // 一次只處理一個請求

    func start() throws {
        signal(SIGPIPE, SIG_IGN)          // 引擎意外結束時寫進斷掉的管線：只回報錯誤，不讓整個 App 跟著被系統關掉
        buffer = Data()
        let p = Process()
        p.executableURL = Engine.python
        p.arguments = ["-u", Engine.base.appendingPathComponent("engine/server.py").path]
        p.currentDirectoryURL = Engine.base
        p.environment = Engine.environment()
        let inPipe = Pipe(), outPipe = Pipe()
        p.standardInput = inPipe; p.standardOutput = outPipe
        p.standardError = FileHandle.nullDevice
        try p.run()
        process = p; input = inPipe.fileHandleForWriting; output = outPipe.fileHandleForReading
    }

    func stop() { process?.terminate() }

    /// 送一個請求，等一行回應（在背景佇列上，不會卡住畫面）
    func request(_ obj: [String: Any]) async throws -> [String: Any] {
        try await withCheckedThrowingContinuation { cont in
            queue.async {
                do { cont.resume(returning: try self.requestSync(obj)) }
                catch { cont.resume(throwing: error) }
            }
        }
    }

    private func requestSync(_ obj: [String: Any]) throws -> [String: Any] {
        if process?.isRunning != true { try? start() }            // 引擎意外結束了：下一個請求自動重新開，不用重開 App
        guard let input, let output, process?.isRunning == true else { throw EngineError.notRunning }
        var data = try JSONSerialization.data(withJSONObject: obj)
        data.append(0x0A)
        do { try input.write(contentsOf: data) } catch { process?.terminate(); throw EngineError.notRunning }
        while true {
            if let nl = buffer.firstIndex(of: 0x0A) {
                let line = buffer[buffer.startIndex..<nl]
                buffer = Data(buffer[(nl + 1)...])
                // 不是 JSON 的行（引擎意外印出的文字）直接跳過，不讓回應錯位
                guard line.first == UInt8(ascii: "{"),
                      let reply = (try? JSONSerialization.jsonObject(with: line)) as? [String: Any] else { continue }
                if reply["ok"] as? Bool == true { return reply }
                throw EngineError.failed(reply["error"] as? String ?? T("繪圖失敗"), reply["detail"] as? String)
            }
            let chunk = output.availableData
            if chunk.isEmpty { process?.terminate(); throw EngineError.notRunning }   // 這次失敗；下一次會重新開
            buffer.append(chunk)
        }
    }

    /// 把 Codable 的東西轉成 JSONSerialization 用的字典
    static func plain<T: Encodable>(_ v: T) throws -> Any {
        try JSONSerialization.jsonObject(with: JSONEncoder().encode(v))
    }
}
