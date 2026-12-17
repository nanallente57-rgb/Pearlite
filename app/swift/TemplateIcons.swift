// Pearlite 2：範本的小圖示（側邊欄、選單列選單）。
// SF Symbols 沒有「柱＋線雙軸」「雷達圖」「文獻對比」這幾種，混用別的圖示（文件、書本）又不成套，
// 所以六個都自己畫：同樣的線寬、同樣的座標軸，當成 template 圖片，顏色跟著系統（選中、深色模式）走。
import AppKit

enum TemplateIcon {
    private static var cache: [String: NSImage] = [:]
    private static let size = NSSize(width: 18, height: 16)
    private static let lineWidth: CGFloat = 1.45

    static func image(_ id: String) -> NSImage {
        if let img = cache[id] { return img }
        let img = NSImage(size: size, flipped: true) { _ in
            NSColor.black.setStroke()
            NSColor.black.setFill()
            draw(id)
            return true
        }
        img.isTemplate = true
        cache[id] = img
        return img
    }

    // ── 畫法（座標：左上 0,0；18×16 點）──────────────────────────────────
    private static func draw(_ id: String) {
        switch id {
        case "line":
            axes()
            stroke([(5, 11), (8, 7.5), (11.5, 9), (15.5, 3.5)])
        case "scatter":
            axes()
            for (x, y) in [(5.5, 10.5), (7.5, 7.5), (10, 9.5), (12, 5.5), (15, 4)] { dot(x, y) }
        case "bar":
            axes()
            for (x, top) in [(4.5, 9.0), (8.4, 4.0), (12.3, 6.5)] { bar(x, top) }
        case "combo":
            // 左右兩條 y 軸＋柱子＋一條線
            axes(right: true)
            bar(4.8, 9.5); bar(9.2, 8)
            stroke([(5, 5.5), (9.5, 3.5), (13, 4.8)])
        case "radar":
            polygon(center: (9, 8), radius: 6.6, fractions: [1, 1, 1, 1, 1, 1], fill: false)
            polygon(center: (9, 8), radius: 6.6, fractions: [0.75, 0.5, 0.7, 0.4, 0.62, 0.45], fill: true)
        case "compare":
            // 文獻的點（空心）＋本研究（星號）
            axes()
            for (x, y) in [(5.5, 11), (8.5, 8), (11.5, 10.5)] { dot(x, y, r: 1.2, filled: false) }
            star(center: (13.6, 4.8), radius: 2.8)
        case "series":
            // 一組平行錯開的 S 形曲線（吸收邊紅移）
            axes()
            for dx: CGFloat in [0, 2.7, 5.4] { sCurve(dx) }
        case "xrd":
            // 兩條錯開的繞射圖，峰位對齊
            axes()
            spectrum(base: 12, peaks: [(7, 3.2), (11.5, 4.2)])
            spectrum(base: 6.8, peaks: [(7, 3.0), (11.5, 4.3)])
        case "xps":
            // 一個分峰：包絡線＋其中一個成分填色
            axes()
            xpsGlyph()
        case "dta":
            // 兩條錯開的熱分析曲線（台階＋放熱峰），上面一個小箭頭
            axes()
            dtaCurve(base: 12.2)
            dtaCurve(base: 7.4)
            let a = path(); a.lineWidth = 1.1
            a.move(to: NSPoint(x: 12.2, y: 0.8)); a.line(to: NSPoint(x: 12.2, y: 3.0)); a.stroke()
            let head = NSBezierPath(); head.move(to: NSPoint(x: 10.9, y: 2.3)); head.line(to: NSPoint(x: 13.5, y: 2.3))
            head.line(to: NSPoint(x: 12.2, y: 3.9)); head.close(); head.fill()
        case "surface":
            // 立體曲面：左邊一根直立的軸、底面兩條邊，上面一片拱起來的網格
            let ax = path(); ax.lineWidth = 1.0
            ax.move(to: NSPoint(x: 2.5, y: 2)); ax.line(to: NSPoint(x: 2.5, y: 11.2))
            ax.line(to: NSPoint(x: 8.6, y: 14.6)); ax.line(to: NSPoint(x: 16.2, y: 11.2)); ax.stroke()
            func arch(_ a: NSPoint, _ c: NSPoint, _ b: NSPoint) -> NSBezierPath {
                let p = path(); p.lineWidth = 1.0
                p.move(to: a); p.curve(to: b, controlPoint1: c, controlPoint2: c); return p
            }
            let back = (NSPoint(x: 5.4, y: 6.6), NSPoint(x: 10.4, y: 0.6), NSPoint(x: 16.0, y: 5.6))
            let front = (NSPoint(x: 3.4, y: 10.0), NSPoint(x: 8.2, y: 4.6), NSPoint(x: 13.4, y: 9.4))
            arch(back.0, back.1, back.2).stroke()
            arch(front.0, front.1, front.2).stroke()
            let mid = arch(NSPoint(x: 4.4, y: 8.3), NSPoint(x: 9.3, y: 2.6), NSPoint(x: 14.7, y: 7.5)); mid.lineWidth = 0.6; mid.stroke()
            for (a, b) in [(back.0, front.0), (NSPoint(x: 10.6, y: 3.8), NSPoint(x: 8.4, y: 7.2)), (back.2, front.2)] {
                let l = path(); l.lineWidth = 0.7; l.move(to: a); l.line(to: b); l.stroke()
            }
        case "linescan":
            // 上面一條照片（中間一條掃描線），下面兩格：一個元素降、一個升
            let strip = NSBezierPath(roundedRect: NSRect(x: 2.5, y: 1.2, width: 14, height: 3.4), xRadius: 0.6, yRadius: 0.6)
            strip.lineWidth = 1.1; strip.stroke()
            let scan = path(); scan.lineWidth = 1.0
            scan.move(to: NSPoint(x: 4, y: 2.9)); scan.line(to: NSPoint(x: 15, y: 2.9)); scan.stroke()
            let p1 = path()
            p1.move(to: NSPoint(x: 2.5, y: 6.2)); p1.line(to: NSPoint(x: 2.5, y: 14.5)); p1.line(to: NSPoint(x: 16.5, y: 14.5)); p1.stroke()
            stroke([(4.5, 7.6), (8, 7.6), (11, 13), (16, 13)])
            stroke([(4.5, 13), (8, 13), (11, 7.6), (16, 7.6)])
        case "photo":
            // 一張照片（兩顆顆粒）＋右下角一條比例尺
            let frame = NSBezierPath(roundedRect: NSRect(x: 2.5, y: 2.5, width: 14, height: 13), xRadius: 1.6, yRadius: 1.6)
            frame.lineWidth = 1.2; frame.stroke()
            NSBezierPath(ovalIn: NSRect(x: 5, y: 5, width: 4.2, height: 4.2)).fill()
            let o = NSBezierPath(ovalIn: NSRect(x: 9.6, y: 6.6, width: 3.2, height: 3.2)); o.lineWidth = 1; o.stroke()
            let bar = path(); bar.lineWidth = 1.6
            bar.move(to: NSPoint(x: 9.5, y: 13)); bar.line(to: NSPoint(x: 14.5, y: 13)); bar.stroke()
        case "multi":
            // 2 × 2 拼版
            for (x, y) in [(2.5, 2), (10, 2), (2.5, 8.8), (10, 8.8)] as [(CGFloat, CGFloat)] {
                let p = NSBezierPath(roundedRect: NSRect(x: x, y: y, width: 6, height: 5.4), xRadius: 1.1, yRadius: 1.1)
                p.lineWidth = 1.2
                p.stroke()
            }
        default:
            axes()
        }
    }

    private static func dtaCurve(base b: CGFloat) {
        let p = path()
        p.lineWidth = 1.15
        p.move(to: NSPoint(x: 4.5, y: b))
        p.line(to: NSPoint(x: 8, y: b))
        p.curve(to: NSPoint(x: 9.6, y: b + 0.9), controlPoint1: NSPoint(x: 8.8, y: b), controlPoint2: NSPoint(x: 8.9, y: b + 0.9))
        p.curve(to: NSPoint(x: 12.2, y: b - 3.2), controlPoint1: NSPoint(x: 10.8, y: b + 0.9), controlPoint2: NSPoint(x: 11.5, y: b - 3.2))
        p.curve(to: NSPoint(x: 14.4, y: b + 0.7), controlPoint1: NSPoint(x: 12.9, y: b - 3.2), controlPoint2: NSPoint(x: 13.4, y: b + 0.7))
        p.line(to: NSPoint(x: 16.5, y: b + 0.8))
        p.stroke()
    }

    private static func sCurve(_ dx: CGFloat) {
        let p = path()
        p.move(to: NSPoint(x: 4.8 + dx, y: 3.5))
        p.curve(to: NSPoint(x: 10.4 + dx, y: 11.8), controlPoint1: NSPoint(x: 8.2 + dx, y: 3.5), controlPoint2: NSPoint(x: 7.0 + dx, y: 11.8))
        p.lineWidth = 1.15
        p.stroke()
    }

    private static func spectrum(base: CGFloat, peaks: [(CGFloat, CGFloat)]) {
        let p = path()
        p.lineWidth = 1.15
        p.move(to: NSPoint(x: 4.5, y: base))
        for (x, h) in peaks {
            p.line(to: NSPoint(x: x - 0.9, y: base))
            p.line(to: NSPoint(x: x, y: base - h))
            p.line(to: NSPoint(x: x + 0.9, y: base))
        }
        p.line(to: NSPoint(x: 16.5, y: base))
        p.stroke()
    }

    /// XPS：兩個成分加起來的包絡線，左邊那個成分填色
    private static func xpsGlyph() {
        let base: CGFloat = 12.8
        let g = { (x: CGFloat, c: CGFloat, w: CGFloat, h: CGFloat) -> CGFloat in h * exp(-pow((x - c) / w, 2) / 2) }
        let xs = Array(stride(from: CGFloat(4.2), through: 16.5, by: 0.2))
        let comp = NSBezierPath()
        comp.move(to: NSPoint(x: xs[0], y: base))
        for x in xs { comp.line(to: NSPoint(x: x, y: base - g(x, 8, 1.5, 5))) }
        comp.line(to: NSPoint(x: xs.last!, y: base)); comp.close()
        NSColor.black.withAlphaComponent(0.3).setFill(); comp.fill(); NSColor.black.setFill()
        let env = path()
        env.lineWidth = 1.2
        for (i, x) in xs.enumerated() {
            let pt = NSPoint(x: x, y: base - g(x, 8, 1.5, 5) - g(x, 12, 1.7, 8.5))
            if i == 0 { env.move(to: pt) } else { env.line(to: pt) }
        }
        env.stroke()
    }

    private static func path() -> NSBezierPath {
        let p = NSBezierPath()
        p.lineWidth = lineWidth
        p.lineCapStyle = .round
        p.lineJoinStyle = .round
        return p
    }

    private static func axes(right: Bool = false) {
        let p = path()
        p.move(to: NSPoint(x: 2.5, y: 1.5))
        p.line(to: NSPoint(x: 2.5, y: 14))
        p.line(to: NSPoint(x: right ? 15.5 : 16.5, y: 14))
        if right { p.line(to: NSPoint(x: 15.5, y: 1.5)) }
        p.stroke()
    }

    private static func stroke(_ pts: [(CGFloat, CGFloat)]) {
        let p = path()
        p.move(to: NSPoint(x: pts[0].0, y: pts[0].1))
        for q in pts.dropFirst() { p.line(to: NSPoint(x: q.0, y: q.1)) }
        p.stroke()
    }

    private static func dot(_ x: CGFloat, _ y: CGFloat, r: CGFloat = 1.35, filled: Bool = true) {
        let p = NSBezierPath(ovalIn: NSRect(x: x - r, y: y - r, width: 2 * r, height: 2 * r))
        p.lineWidth = 1
        if filled { p.fill() } else { p.stroke() }
    }

    private static func bar(_ x: CGFloat, _ top: CGFloat) {
        let p = NSBezierPath(roundedRect: NSRect(x: x, y: top, width: 2.6, height: 14 - top), xRadius: 0.6, yRadius: 0.6)
        p.lineWidth = lineWidth
        p.stroke()
    }

    private static func polygon(center c: (CGFloat, CGFloat), radius: CGFloat, fractions: [CGFloat], fill: Bool) {
        let p = path()
        for (i, f) in fractions.enumerated() {
            let a = -CGFloat.pi / 2 + CGFloat(i) * 2 * .pi / CGFloat(fractions.count)
            let pt = NSPoint(x: c.0 + cos(a) * radius * f, y: c.1 + sin(a) * radius * f)
            if i == 0 { p.move(to: pt) } else { p.line(to: pt) }
        }
        p.close()
        if fill {
            NSColor.black.withAlphaComponent(0.3).setFill()
            p.fill()
            NSColor.black.setFill()
            return
        }
        p.stroke()
    }

    private static func star(center c: (CGFloat, CGFloat), radius: CGFloat) {
        let p = NSBezierPath()
        for i in 0..<10 {
            let a = -CGFloat.pi / 2 + CGFloat(i) * .pi / 5
            let r = i % 2 == 0 ? radius : radius * 0.45
            let pt = NSPoint(x: c.0 + cos(a) * r, y: c.1 + sin(a) * r)
            if i == 0 { p.move(to: pt) } else { p.line(to: pt) }
        }
        p.close()
        p.fill()
    }
}
