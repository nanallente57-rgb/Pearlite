// 打包用的小工具：標準輸入一個 JSON 字串陣列，輸出 {原文: 系統繁→簡轉換}
import Foundation
let keys = try! JSONDecoder().decode([String].self, from: FileHandle.standardInput.readDataToEndOfFile())
var out: [String: String] = [:]
for k in keys { out[k] = k.applyingTransform(StringTransform("Hant-Hans"), reverse: false) ?? k }
FileHandle.standardOutput.write(try! JSONSerialization.data(withJSONObject: out))
