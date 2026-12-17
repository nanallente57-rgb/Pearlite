// Pearlite 2：App 圖示的選擇。內建的那套就是 App 檔案本身的圖示；選別套時用 Finder「顯示簡介」貼自訂圖示的同一個機制，
// Finder、Dock、Spotlight 都會跟著變，App 本身的內容不動。放在不能改的位置（例如別的帳號裝的）時，只換執行中的 Dock 圖示
import AppKit

@MainActor enum AppIcon {
    nonisolated static let standard = "ellipse-pearl"                 // 和 build.sh 裡放進去的那一套一致
    nonisolated static var current: String { UserDefaults.standard.string(forKey: "iconPreset") ?? standard }

    private static func image(_ key: String) -> NSImage? {
        Bundle.main.url(forResource: "AppIcon-\(key)", withExtension: "icns").flatMap { NSImage(contentsOf: $0) }
    }
    private static var customFile: String { Bundle.main.bundlePath + "/Icon\r" }

    static func choose(_ key: String) {
        guard key != current else { return }
        UserDefaults.standard.set(key, forKey: "iconPreset")
        let img = image(key)
        NSWorkspace.shared.setIcon(key == standard ? nil : img, forFile: Bundle.main.bundlePath)
        NSApp.applicationIconImage = img
    }

    /// 開啟時：更新 App 之後自訂圖示會不見，補回來
    static func restore() {
        guard current != standard, let img = image(current) else { return }
        if !FileManager.default.fileExists(atPath: customFile) { NSWorkspace.shared.setIcon(img, forFile: Bundle.main.bundlePath) }
        NSApp.applicationIconImage = img
    }
}
