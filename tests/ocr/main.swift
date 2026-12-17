// 識圖考試：ocr-test <放考題的資料夾> → 標準輸出 JSON
import Foundation
let dir = CommandLine.arguments[1]
let cases = try! JSONSerialization.jsonObject(with: Data(contentsOf: URL(fileURLWithPath: dir + "/cases.json"))) as! [[String: Any]]
var out: [[String: Any]] = []
for c in cases {
    let f = c["file"] as! String, t = Date()
    let rows = (try? await TableOCR.rows(of: URL(fileURLWithPath: dir + "/" + f))) ?? []
    out.append(["file": f, "rows": rows, "t": Date().timeIntervalSince(t)])
}
print(String(data: try! JSONSerialization.data(withJSONObject: out), encoding: .utf8)!)
