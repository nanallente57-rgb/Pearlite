import SwiftUI
import AppKit

/// 介面風格（設定 › 外觀）：只換 App 的外殼——側邊欄、背景、設定面板、強調色、標題字。
/// 中間的圖和匯出的檔案永遠一樣（白底），不受影響。
/// - 原生：macOS 的玻璃和系統強調色
/// - Zeiss：冷白實驗台、極細的線、小圓角；設定面板是一支黑色鏡筒；藍色只用在選取和指示（參考 stringers 的 Zeiss 研究）
/// - Claude：米白紙面、暖色卡片、珊瑚色；標題用襯線（宋體）（參考 awesome-design-md 的 Claude 研究）
enum UITheme: String, CaseIterable, Identifiable {
    case native, zeiss, claude
    var id: String { rawValue }
    var title: String {
        switch self {
        case .native: T("原生")
        case .zeiss: "Zeiss"
        case .claude: "Claude"
        }
    }
}

enum Theme {
    // ── 共用的樣子（整個 App 一致）──────────────────────────────────────
    /// 小圓角：輸入框、色票、縮圖、清單列、小按鈕
    static let radiusSmall: CGFloat = 6
    /// 卡片圓角：選圖小卡、最近的圖、選圖框
    static let radiusCard: CGFloat = 8
    /// 選中：強調色淡底＋強調色框
    static var selectFill: Color { accent.opacity(0.16) }
    static let selectLine: CGFloat = 1.5
    /// 滑過：淡淡的灰底
    static let hoverFill = Color.primary.opacity(0.08)
    /// 正在輸入的框
    static var focusLine: Color { accent.opacity(0.85) }

    static var current: UITheme { UITheme(rawValue: UserDefaults.standard.string(forKey: "uiTheme") ?? "") ?? .native }

    /// 強調色：原生＝系統的；Zeiss 在深色面板上自動換亮一點的藍（不然看不清楚）
    static var accent: Color {
        switch current {
        case .native: Color.accentColor
        case .zeiss: dynamic(light: 0x0A4AB4, dark: 0x4D8DF2)
        case .claude: dynamic(light: 0xCC785C, dark: 0xD99577)
        }
    }

    /// 主視窗背景（畫布四周）；nil＝系統的
    static var window: Color? {
        switch current {
        case .native: nil
        case .zeiss: hex(0xF4F6F9)
        case .claude: hex(0xFAF9F5)
        }
    }

    /// 側邊欄背景；nil＝系統的（半透明）
    static var sidebar: Color? {
        switch current {
        case .native: nil
        case .zeiss: hex(0xE9EDF2)
        case .claude: hex(0xF5F0E8)
        }
    }

    /// 設定面板（右邊）：nil＝玻璃
    static var panel: Color? {
        switch current {
        case .native: nil
        case .zeiss: hex(0x141A22)
        case .claude: hex(0xEFE9DE)
        }
    }

    static var panelLine: Color {
        switch current {
        case .native: .clear
        case .zeiss: hex(0x2A3240)
        case .claude: hex(0xE6DFD8)
        }
    }

    /// 設定面板裡用深色還是淺色（Zeiss 的鏡筒是深色）
    static var panelScheme: ColorScheme? {
        switch current {
        case .native: nil
        case .zeiss: .dark
        case .claude: .light
        }
    }

    /// 主視窗固定淺色（兩套外部風格都是照淺色設計的）
    static var windowScheme: ColorScheme? { current == .native ? nil : .light }

    static var panelRadius: CGFloat {
        switch current {
        case .native: 24
        case .zeiss: 8
        case .claude: 18
        }
    }

    /// 大標題（圖名、專案名）
    static func titleFont(_ size: CGFloat) -> Font {
        switch current {
        case .claude: .custom("Songti TC", size: size + 1).weight(.bold)
        case .zeiss: .system(size: size, weight: .medium)
        case .native: .system(size: size, weight: .semibold)
        }
    }

    // ── 工具 ──
    static func hex(_ v: UInt32) -> Color {
        Color(red: Double((v >> 16) & 0xFF) / 255, green: Double((v >> 8) & 0xFF) / 255, blue: Double(v & 0xFF) / 255)
    }

    static func nsHex(_ v: UInt32) -> NSColor {
        NSColor(srgbRed: CGFloat((v >> 16) & 0xFF) / 255, green: CGFloat((v >> 8) & 0xFF) / 255, blue: CGFloat(v & 0xFF) / 255, alpha: 1)
    }

    static func dynamic(light: UInt32, dark: UInt32) -> Color {
        Color(nsColor: NSColor(name: nil) { ap in
            ap.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? nsHex(dark) : nsHex(light)
        })
    }
}

extension View {
    /// 右邊設定面板的底：原生＝玻璃；外部風格＝實色＋細框（Zeiss 是深色鏡筒）
    @ViewBuilder func panelSurface() -> some View {
        let r = Theme.panelRadius
        if let c = Theme.panel {
            self
                .environment(\.colorScheme, Theme.panelScheme ?? .light)
                .background(RoundedRectangle(cornerRadius: r).fill(c))
                .overlay(RoundedRectangle(cornerRadius: r).strokeBorder(Theme.panelLine, lineWidth: 0.5))
        } else {
            self.glassEffect(.regular, in: .rect(cornerRadius: r))
        }
    }

    /// 主視窗的底色（外部風格才換）：用系統的視窗背景，工具列、捲動邊緣的淡出都照常
    @ViewBuilder func windowSurface() -> some View {
        if let c = Theme.window {
            self.containerBackground(c, for: .window)
                .toolbarBackgroundVisibility(.hidden, for: .windowToolbar)   // 工具列不另外畫一條白底
        } else {
            self
        }
    }

    /// 強調色：外部風格才另外指定（原生就用系統的，玻璃按鈕等等維持原本的樣子）
    @ViewBuilder func themeTint() -> some View {
        if Theme.current == .native { self } else { self.tint(Theme.accent) }
    }

    /// 側邊欄底色和圖示顏色（外部風格才換；側邊欄的圖示系統預設用系統強調色，要另外指定）
    @ViewBuilder func sidebarSurface() -> some View {
        if let c = Theme.sidebar {
            self.scrollContentBackground(.hidden).background(c)
        } else {
            self
        }
    }
}

/// 文字連結樣式的按鈕（「＋ 新增一列」這種）：顏色跟著介面風格的強調色（系統的 .link 永遠是藍色）
struct TintLinkStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(.tint)
            .opacity(configuration.isPressed ? 0.55 : 1)
            .contentShape(Rectangle())
    }
}

extension ButtonStyle where Self == TintLinkStyle {
    static var tintLink: TintLinkStyle { TintLinkStyle() }
}

/// 側邊欄的圖示：原生交給系統；外部風格平常用強調色，被選取的那一列（強調色的底）自動變白
struct SideIcon<Content: View>: View {
    @Environment(\.backgroundProminence) private var prominence
    @ViewBuilder let content: () -> Content

    var body: some View {
        if Theme.current == .native {
            content()
        } else {
            content().foregroundStyle(prominence == .increased ? AnyShapeStyle(Color.white) : AnyShapeStyle(Theme.accent))
        }
    }
}
