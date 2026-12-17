// 識圖：選哪一種辨識方式，把圖片變成表格
// ・內建：macOS 的文件辨識（TableOCR.swift），離線
// ・Gleaner：它裝好的 PaddleOCR-VL（引擎的 "ocr" 指令），離線；有裝才出現
// ・自己的模型：Claude、OpenAI、Gemini，或任何相容 OpenAI 格式的服務（包括這台電腦上的 Ollama、LM Studio）。
//   只有選了這一種才會把截圖送出去；金鑰只放在鑰匙圈
import AppKit
import Foundation
import Security

enum OCRSource: String, CaseIterable, Identifiable {
    case builtin, gleaner, api
    var id: String { rawValue }
    var title: String {
        switch self { case .builtin: T("內建"); case .gleaner: "Gleaner"; case .api: T("自己的模型") }
    }
    var note: String {
        switch self {
        case .builtin: T("使用 macOS 的文字辨識，全部在這台 Mac 上處理。")
        case .gleaner: T("使用 Gleaner 安裝的 PaddleOCR-VL，全部在這台 Mac 上處理。")
        case .api: T("截圖會傳送到你選擇的服務，費用和隱私依該服務的規定。")
        }
    }

    static var gleanerInstalled: Bool {
        let dir = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/Gleaner")
        let models = (try? FileManager.default.contentsOfDirectory(atPath: dir.appendingPathComponent("models").path)) ?? []
        return FileManager.default.fileExists(atPath: dir.appendingPathComponent("venv/bin/python").path) && models.contains { $0.hasPrefix("PaddleOCR-VL") }
    }
    static var available: [OCRSource] { allCases.filter { $0 != .gleaner || gleanerInstalled } }
    /// 目前用的：選了 Gleaner 但已經移除時退回內建
    static var current: OCRSource {
        let s = OCRSource(rawValue: UserDefaults.standard.string(forKey: "ocrSource") ?? "") ?? .builtin
        return s == .gleaner && !gleanerInstalled ? .builtin : s
    }
}

/// 自己的模型：哪一家、網址、模型、金鑰
enum OCRService: String, CaseIterable, Identifiable {
    case claude, openai, gemini, other
    var id: String { rawValue }
    var title: String { switch self { case .claude: "Claude"; case .openai: "OpenAI"; case .gemini: "Gemini"; case .other: T("其他（OpenAI 格式）") } }
    var base: String {
        #if UITEST
        return (ProcessInfo.processInfo.environment["PEARLITE_TEST_API"] ?? "") + "/" + rawValue
        #else
        return address
        #endif
    }
    private var address: String {
        switch self {
        case .claude: "https://api.anthropic.com/v1"
        case .openai: "https://api.openai.com/v1"
        case .gemini: "https://generativelanguage.googleapis.com/v1beta/openai"
        case .other: UserDefaults.standard.string(forKey: "ocrURL") ?? ""
        }
    }
    static var current: OCRService { OCRService(rawValue: UserDefaults.standard.string(forKey: "ocrService") ?? "") ?? .claude }
    var model: String {
        get { UserDefaults.standard.string(forKey: "ocrModel.\(rawValue)") ?? (self == .claude ? "claude-opus-5-5" : "") }
        nonmutating set { UserDefaults.standard.set(newValue.trimmingCharacters(in: .whitespaces), forKey: "ocrModel.\(rawValue)") }
    }

    // 金鑰：鑰匙圈，一家一把
    private var query: [String: Any] { [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: "Pearlite OCR", kSecAttrAccount as String: rawValue] }
    var key: String {
        get {
            #if UITEST
            return "test-key"
            #endif
            var out: CFTypeRef?
            guard SecItemCopyMatching(query.merging([kSecReturnData as String: true]) { $1 } as CFDictionary, &out) == errSecSuccess, let d = out as? Data else { return "" }
            return String(decoding: d, as: UTF8.self)
        }
        nonmutating set {
            #if UITEST
            return
            #endif
            let v = newValue.trimmingCharacters(in: .whitespacesAndNewlines)
            SecItemDelete(query as CFDictionary)
            if !v.isEmpty { SecItemAdd(query.merging([kSecValueData as String: Data(v.utf8), kSecAttrLabel as String: "Pearlite (\(title))"]) { $1 } as CFDictionary, nil) }
        }
    }
}

struct OCRError: LocalizedError { let text: String; var errorDescription: String? { text } }

/// 送到自己的模型
enum ModelOCR {
    private static let ask = """
    Read the table in this image. Copy every cell exactly as printed: keep signs, decimal points, units, superscripts and ± values. \
    Use an empty string for an empty cell. Do not add, guess, round or convert anything. If there is no table, return an empty list of rows.
    """

    private static func request(_ path: String, _ s: OCRService, body: [String: Any]? = nil) throws -> URLRequest {
        let base = s.base.trimmingCharacters(in: CharacterSet(charactersIn: "/ "))
        guard let url = URL(string: base + path), let host = url.host else { throw OCRError(text: T("網址不正確")) }
        let local = ["localhost", "127.0.0.1", "::1"].contains(host) || host.hasSuffix(".local")
        guard url.scheme == "https" || (url.scheme == "http" && local) else { throw OCRError(text: T("網址要用 https 開頭（這台電腦上的服務除外）")) }
        let key = s.key
        if key.isEmpty, s != .other { throw OCRError(text: T("還沒有設定 API 金鑰（設定 › 識圖）")) }
        var r = URLRequest(url: url, timeoutInterval: body == nil ? 20 : 120)
        if s == .claude {
            r.setValue(key, forHTTPHeaderField: "x-api-key")
            r.setValue("2026-10-21", forHTTPHeaderField: "anthropic-version")
        } else if !key.isEmpty { r.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization") }
        if let body {
            r.httpMethod = "POST"
            r.setValue("application/json", forHTTPHeaderField: "Content-Type")
            r.httpBody = try JSONSerialization.data(withJSONObject: body)
        }
        return r
    }

    private static func send(_ r: URLRequest) async throws -> [String: Any] {
        let data: Data, resp: URLResponse
        do { (data, resp) = try await URLSession(configuration: .ephemeral).data(for: r) } catch { throw OCRError(text: T("連不到服務：\(error.localizedDescription)")) }
        let j = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(code) else {
            let said = (j["error"] as? [String: Any])?["message"] as? String ?? (j["error"] as? String) ?? "HTTP \(code)"
            switch code {
            case 401, 403: throw OCRError(text: T("金鑰不能用：\(said)"))
            case 404: throw OCRError(text: T("找不到這個模型或網址：\(said)"))
            case 429: throw OCRError(text: T("用量已達上限，請稍後再試：\(said)"))
            default: throw OCRError(text: T("服務回應錯誤：\(said)"))
            }
        }
        return j
    }

    /// 這把金鑰可以用的模型
    static func models(_ s: OCRService) async throws -> [String] {
        let j = try await send(request(s == .claude ? "/models?limit=100" : "/models", s))
        return ((j["data"] as? [[String: Any]]) ?? []).compactMap { $0["id"] as? String }.map { $0.hasPrefix("models/") ? String($0.dropFirst(7)) : $0 }.sorted()
    }

    /// 回傳模型寫的文字（JSON 或表格），由引擎整理成列、欄
    static func text(_ url: URL, _ s: OCRService = .current) async throws -> String {
        guard !s.model.isEmpty else { throw OCRError(text: T("還沒有選模型（設定 › 識圖）")) }
        guard let png = smaller(url) else { throw OCRError(text: T("讀不出這張圖片")) }
        let b64 = png.base64EncodedString()
        if s == .claude {
            let schema: [String: Any] = ["type": "object", "additionalProperties": false, "required": ["rows"],
                                         "properties": ["rows": ["type": "array", "items": ["type": "array", "items": ["type": "string"]]]]]
            let j = try await send(request("/messages", s, body: [
                "model": s.model, "max_tokens": 16000,
                "output_config": ["format": ["type": "json_schema", "schema": schema]],
                "messages": [["role": "user", "content": [
                    ["type": "image", "source": ["type": "base64", "media_type": "image/png", "data": b64]],
                    ["type": "text", "text": ask]]]]]))
            if j["stop_reason"] as? String == "refusal" { throw OCRError(text: T("模型沒有處理這張圖片")) }
            if j["stop_reason"] as? String == "max_tokens" { throw OCRError(text: T("表格太大，請分成幾塊再框選")) }
            return ((j["content"] as? [[String: Any]]) ?? []).filter { $0["type"] as? String == "text" }.compactMap { $0["text"] as? String }.joined()
        }
        let j = try await send(request("/chat/completions", s, body: [
            "model": s.model,
            "messages": [["role": "user", "content": [
                ["type": "text", "text": ask + " Reply with JSON only, in the form {\"rows\": [[\"…\", \"…\"], …]}."],
                ["type": "image_url", "image_url": ["url": "data:image/png;base64," + b64]]]]]]))
        let choice = (j["choices"] as? [[String: Any]])?.first
        if choice?["finish_reason"] as? String == "length" { throw OCRError(text: T("表格太大，請分成幾塊再框選")) }
        return (choice?["message"] as? [String: Any])?["content"] as? String ?? ""
    }

    /// 長邊超過 2400 像素的縮小，省流量也省費用
    private static func smaller(_ url: URL) -> Data? {
        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil),
              let im = CGImageSourceCreateThumbnailAtIndex(src, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: 2400,
                                                                    kCGImageSourceCreateThumbnailWithTransform: true] as CFDictionary) else { return nil }
        return NSBitmapImageRep(cgImage: im).representation(using: .png, properties: [:])
    }

    /// 測試用的小表格（設定裡的「測試」）
    @MainActor static func sample() -> URL? {
        let rows = [["T (K)", "Value"], ["300", "8.95"], ["400", "12.13"]]
        let img = NSImage(size: NSSize(width: 260, height: 120), flipped: true) { r in
            NSColor.white.setFill(); r.fill()
            let a: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 18), .foregroundColor: NSColor.black]
            for (i, row) in rows.enumerated() { for (k, t) in row.enumerated() { (t as NSString).draw(at: NSPoint(x: 24 + k * 120, y: 12 + i * 34), withAttributes: a) } }
            return true
        }
        guard let t = img.tiffRepresentation, let png = NSBitmapImageRep(data: t)?.representation(using: .png, properties: [:]) else { return nil }
        let u = FileManager.default.temporaryDirectory.appendingPathComponent("pearlite-ocr-test.png")
        return (try? png.write(to: u)) != nil ? u : nil
    }
}

extension Store {
    /// 把圖片裡的表格讀成數據；整理（去掉 Excel 的欄名列號、拆開 ±…）都由引擎做
    func readTablePicture(_ url: URL, _ source: OCRSource = .current) async throws -> TableData {
        let reply: [String: Any]
        switch source {
        case .builtin: reply = try await engine.request(["cmd": "ocr_rows", "rows": try await TableOCR.rows(of: url)])
        case .gleaner: reply = try await engine.request(["cmd": "ocr", "path": url.path])
        case .api: reply = try await engine.request(["cmd": "ocr_text", "text": try await ModelOCR.text(url)])
        }
        return TableData(columns: reply["columns"] as? [String] ?? [], rows: reply["rows"] as? [[String]] ?? [])
    }
}
