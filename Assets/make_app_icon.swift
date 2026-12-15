#!/usr/bin/env swift
// PromptEN — Speech Bubbles app icon generator (双气泡 · 中 ⇄ EN)
// Usage:
//   swift Assets/make_app_icon.swift [outputDir]              -> AppIcon.icns + PNGs + LogoShowcase.png
//   swift Assets/make_app_icon.swift <outDir> --frames N PX   -> animation frames f_000.png ... (for logo-anim / promo video)
import AppKit
import CoreText

let canvas: CGFloat = 1024
let args = CommandLine.arguments
let outDir = URL(fileURLWithPath: args.count > 1 && !args[1].hasPrefix("--") ? args[1] : "Assets", isDirectory: true)
try? FileManager.default.createDirectory(at: outDir, withIntermediateDirectories: true)
let srgb = CGColorSpace(name: CGColorSpace.sRGB)!

func hex(_ v: UInt32, _ a: CGFloat = 1) -> CGColor {
    CGColor(colorSpace: srgb, components: [CGFloat((v >> 16) & 0xFF) / 255.0,
                                           CGFloat((v >> 8) & 0xFF) / 255.0,
                                           CGFloat(v & 0xFF) / 255.0, a])!
}
func grad(_ colors: [CGColor], _ locs: [CGFloat]) -> CGGradient {
    CGGradient(colorsSpace: srgb, colors: colors as CFArray, locations: locs)!
}
func radial(_ ctx: CGContext, center: CGPoint, radius: CGFloat, _ colors: [CGColor], _ locs: [CGFloat]) {
    ctx.drawRadialGradient(grad(colors, locs), startCenter: center, startRadius: 0, endCenter: center, endRadius: radius, options: [])
}
func linear(_ ctx: CGContext, from: CGPoint, to: CGPoint, _ colors: [CGColor], _ locs: [CGFloat], extend: Bool = true) {
    ctx.drawLinearGradient(grad(colors, locs), start: from, end: to, options: extend ? [.drawsBeforeStartLocation, .drawsAfterEndLocation] : [])
}
func fillLinear(_ ctx: CGContext, path: CGPath, from: CGPoint, to: CGPoint, _ colors: [CGColor], _ locs: [CGFloat]) {
    ctx.saveGState(); ctx.addPath(path); ctx.clip(); linear(ctx, from: from, to: to, colors, locs); ctx.restoreGState()
}
func strokeLinear(_ ctx: CGContext, path: CGPath, lineWidth: CGFloat, from: CGPoint, to: CGPoint, _ colors: [CGColor], _ locs: [CGFloat]) {
    ctx.saveGState(); ctx.addPath(path); ctx.setLineWidth(lineWidth); ctx.setLineCap(.round); ctx.setLineJoin(.round)
    ctx.replacePathWithStrokedPath(); ctx.clip(); linear(ctx, from: from, to: to, colors, locs); ctx.restoreGState()
}
func squircle(center: CGPoint, half: CGFloat, n: CGFloat = 5.0, steps: Int = 720) -> CGPath {
    let path = CGMutablePath()
    for i in 0...steps {
        let t = CGFloat(i) / CGFloat(steps) * 2 * .pi
        let c = cos(t), s = sin(t)
        let x = center.x + half * copysign(pow(abs(c), 2.0 / n), c)
        let y = center.y + half * copysign(pow(abs(s), 2.0 / n), s)
        if i == 0 { path.move(to: CGPoint(x: x, y: y)) } else { path.addLine(to: CGPoint(x: x, y: y)) }
    }
    path.closeSubpath()
    return path
}
func softGlow(_ ctx: CGContext, center: CGPoint, rx: CGFloat, ry: CGFloat, color: CGColor, alpha: CGFloat) {
    ctx.saveGState(); ctx.translateBy(x: center.x, y: center.y); ctx.scaleBy(x: rx, y: ry)
    let g = grad([color.copy(alpha: alpha)!, color.copy(alpha: alpha * 0.4)!, color.copy(alpha: 0)!], [0, 0.5, 1])
    ctx.drawRadialGradient(g, startCenter: .zero, startRadius: 0, endCenter: .zero, endRadius: 1, options: [])
    ctx.restoreGState()
}
func sparkle(_ ctx: CGContext, at c: CGPoint, size: CGFloat, color: CGColor) {
    let p = CGMutablePath()
    let k = size * 0.16
    p.move(to: CGPoint(x: c.x, y: c.y + size))
    p.addQuadCurve(to: CGPoint(x: c.x + size, y: c.y), control: CGPoint(x: c.x + k, y: c.y + k))
    p.addQuadCurve(to: CGPoint(x: c.x, y: c.y - size), control: CGPoint(x: c.x + k, y: c.y - k))
    p.addQuadCurve(to: CGPoint(x: c.x - size, y: c.y), control: CGPoint(x: c.x - k, y: c.y - k))
    p.addQuadCurve(to: CGPoint(x: c.x, y: c.y + size), control: CGPoint(x: c.x - k, y: c.y + k))
    p.closeSubpath()
    ctx.saveGState(); ctx.setShadow(offset: .zero, blur: 18, color: color)
    ctx.addPath(p); ctx.setFillColor(color); ctx.fillPath(); ctx.restoreGState()
}
/// Draw shapes inside a transparency layer with one group shadow (blur 0 = plain fill)
func shadowPass(_ ctx: CGContext, blur: CGFloat, color: CGColor, offset: CGSize, fill: CGColor, paths: [CGPath]) {
    ctx.saveGState()
    ctx.beginTransparencyLayer(auxiliaryInfo: nil)
    if blur > 0 { ctx.setShadow(offset: offset, blur: blur, color: color) }
    ctx.setFillColor(fill)
    for p in paths { ctx.addPath(p); ctx.fillPath() }
    ctx.endTransparencyLayer()
    ctx.restoreGState()
}

// MARK: - Speech Bubbles icon
func drawIcon(in ctx: CGContext, pixelSize px: Int, phase: CGFloat = 0) {
    let scale = CGFloat(px) / canvas
    let simplified = px <= 40
    ctx.saveGState()
    ctx.scaleBy(x: scale, y: scale)
    ctx.setShouldAntialias(true)
    ctx.interpolationQuality = .high

    let center = CGPoint(x: 512, y: 512)
    let tile = squircle(center: center, half: 412, n: 5.0)
    let ph = phase * 2 * .pi

    // 1. Obsidian tile with cool / warm ambient glows
    ctx.saveGState(); ctx.addPath(tile); ctx.clip()
    linear(ctx, from: CGPoint(x: 512, y: 924), to: CGPoint(x: 512, y: 100), [hex(0x0E1224), hex(0x080A16), hex(0x04060C)], [0, 0.5, 1])
    radial(ctx, center: CGPoint(x: 330, y: 650), radius: 470, [hex(0x22D3EE, 0.30), hex(0x22D3EE, 0.0)], [0, 1])
    radial(ctx, center: CGPoint(x: 700, y: 400), radius: 470, [hex(0xFF7A2F, 0.32), hex(0xFF7A2F, 0.0)], [0, 1])
    radial(ctx, center: CGPoint(x: 512, y: 512), radius: 480, [hex(0x4F46E5, 0.22), hex(0x4F46E5, 0.0)], [0, 1])
    linear(ctx, from: CGPoint(x: 512, y: 924), to: CGPoint(x: 512, y: 780), [hex(0xFFFFFF, 0.06), hex(0xFFFFFF, 0.0)], [0, 1])
    ctx.restoreGState()

    // 2. Aurora rim (rotates during animation)
    let rimPath = squircle(center: center, half: 412 - 4, n: 5.0)
    let rimVec = CGPoint(x: cos(ph) * 372, y: sin(ph) * 372)
    strokeLinear(ctx, path: rimPath, lineWidth: 8,
                 from: CGPoint(x: 512 - rimVec.x, y: 512 - rimVec.y), to: CGPoint(x: 512 + rimVec.x, y: 512 + rimVec.y),
                 [hex(0x7DF9FF, 0.80), hex(0x818CF8, 0.55), hex(0xF472B6, 0.65), hex(0xFFB13B, 0.75)], [0, 0.35, 0.7, 1])

    // gentle float animation offsets
    let floatAmp: CGFloat = simplified ? 0 : 7
    let coolDY = sin(ph) * floatAmp
    let warmDY = -sin(ph) * floatAmp

    // 3. Cool bubble (back, top-left)
    let coolRect = CGRect(x: 150, y: 478 + coolDY, width: 420, height: 290)
    let coolBubble = CGPath(roundedRect: coolRect, cornerWidth: 118, cornerHeight: 118, transform: nil)
    let coolTail = CGMutablePath()
    coolTail.move(to: CGPoint(x: 252, y: coolRect.minY + 8))
    coolTail.addLine(to: CGPoint(x: 188, y: 388 + coolDY))
    coolTail.addLine(to: CGPoint(x: 348, y: coolRect.minY))
    coolTail.closeSubpath()

    if !simplified {
        shadowPass(ctx, blur: 44, color: hex(0x22D3EE, 0.75), offset: .zero, fill: hex(0x38BDF8), paths: [coolBubble, coolTail])
    }
    let coolFrom = CGPoint(x: 210, y: coolRect.maxY), coolTo = CGPoint(x: 560, y: coolRect.minY - 60)
    let coolColors = [hex(0xA5F3FC), hex(0x38BDF8), hex(0x6366F1), hex(0x4F46E5)]
    let coolLocs: [CGFloat] = [0, 0.42, 0.78, 1]
    fillLinear(ctx, path: coolBubble, from: coolFrom, to: coolTo, coolColors, coolLocs)
    fillLinear(ctx, path: coolTail, from: coolFrom, to: coolTo, coolColors, coolLocs)
    ctx.saveGState(); ctx.addPath(coolBubble); ctx.clip()
    linear(ctx, from: CGPoint(x: 360, y: coolRect.maxY), to: CGPoint(x: 360, y: coolRect.maxY - 120), [hex(0xFFFFFF, 0.34), hex(0xFFFFFF, 0.0)], [0, 1])
    linear(ctx, from: CGPoint(x: 360, y: coolRect.minY), to: CGPoint(x: 360, y: coolRect.minY + 80), [hex(0x1E1B4B, 0.20), hex(0x1E1B4B, 0.0)], [0, 1])
    softGlow(ctx, center: CGPoint(x: 240, y: coolRect.maxY - 60), rx: 150, ry: 34, color: hex(0xFFFFFF), alpha: 0.35)
    ctx.restoreGState()
    if !simplified {
        ctx.saveGState(); ctx.addPath(coolBubble); ctx.setLineWidth(4); ctx.setStrokeColor(hex(0xFFFFFF, 0.28)); ctx.strokePath(); ctx.restoreGState()
    }

    // 4. Warm bubble (front, bottom-right)
    let warmRect = CGRect(x: 430, y: 300 + warmDY, width: 430, height: 290)
    let warmBubble = CGPath(roundedRect: warmRect, cornerWidth: 118, cornerHeight: 118, transform: nil)
    let warmTail = CGMutablePath()
    warmTail.move(to: CGPoint(x: 780, y: warmRect.minY + 18))
    warmTail.addLine(to: CGPoint(x: 848, y: 214 + warmDY))
    warmTail.addLine(to: CGPoint(x: 676, y: warmRect.minY + 6))
    warmTail.closeSubpath()

    if !simplified {
        // dark drop shadow of the front bubble onto the back bubble
        shadowPass(ctx, blur: 38, color: hex(0x1A0A12, 0.55), offset: CGSize(width: 0, height: -14), fill: hex(0xFF7A2F), paths: [warmBubble, warmTail])
        // warm outer glow
        shadowPass(ctx, blur: 44, color: hex(0xFF7A2F, 0.55), offset: .zero, fill: hex(0xFF9A3C), paths: [warmBubble, warmTail])
    }
    let warmFrom = CGPoint(x: 470, y: warmRect.maxY), warmTo = CGPoint(x: 840, y: warmRect.minY - 70)
    let warmColors = [hex(0xFFE066), hex(0xFF9A3C), hex(0xFF4D6D), hex(0xFF2D87)]
    let warmLocs: [CGFloat] = [0, 0.38, 0.72, 1]
    fillLinear(ctx, path: warmBubble, from: warmFrom, to: warmTo, warmColors, warmLocs)
    fillLinear(ctx, path: warmTail, from: warmFrom, to: warmTo, warmColors, warmLocs)
    ctx.saveGState(); ctx.addPath(warmBubble); ctx.clip()
    linear(ctx, from: CGPoint(x: 645, y: warmRect.maxY), to: CGPoint(x: 645, y: warmRect.maxY - 110), [hex(0xFFFFFF, 0.34), hex(0xFFFFFF, 0.0)], [0, 1])
    linear(ctx, from: CGPoint(x: 645, y: warmRect.minY), to: CGPoint(x: 645, y: warmRect.minY + 80), [hex(0x7A1030, 0.20), hex(0x7A1030, 0.0)], [0, 1])
    softGlow(ctx, center: CGPoint(x: 520, y: warmRect.maxY - 58), rx: 140, ry: 32, color: hex(0xFFFFFF), alpha: 0.35)
    ctx.restoreGState()
    ctx.saveGState(); ctx.addPath(warmBubble); ctx.setLineWidth(simplified ? 18 : 10); ctx.setStrokeColor(hex(0xFFFFFF, 0.92)); ctx.strokePath(); ctx.restoreGState()

    // 5. Sparkles
    if !simplified {
        let tw1 = 1 + 0.14 * sin(ph * 2)
        let tw2 = 1 + 0.18 * sin(ph * 2 + 1.4)
        sparkle(ctx, at: CGPoint(x: 512, y: 640), size: 34 * tw1, color: hex(0xFFFFFF))
        sparkle(ctx, at: CGPoint(x: 762, y: 720), size: 20 * tw2, color: hex(0xBDF2FF))
        softGlow(ctx, center: CGPoint(x: 420, y: 762), rx: 14, ry: 14, color: hex(0xFFFFFF), alpha: 0.6 * (0.7 + 0.3 * sin(ph * 2 + 0.5)))
        softGlow(ctx, center: CGPoint(x: 800, y: 300), rx: 12, ry: 12, color: hex(0xFFFFFF), alpha: 0.55 * (0.7 + 0.3 * sin(ph * 2 + 2.2)))
    }
    ctx.restoreGState()
}

// MARK: - Rendering
func renderImage(pixelSize: Int, phase: CGFloat = 0) -> CGImage {
    let ctx = CGContext(data: nil, width: pixelSize, height: pixelSize,
                        bitsPerComponent: 8, bytesPerRow: 0, space: srgb,
                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    drawIcon(in: ctx, pixelSize: pixelSize, phase: phase)
    return ctx.makeImage()!
}
func savePNG(_ image: CGImage, to url: URL) {
    let rep = NSBitmapImageRep(cgImage: image)
    guard let data = rep.representation(using: .png, properties: [:]) else { fatalError("PNG encode failed") }
    try! data.write(to: url)
}

let fm = FileManager.default
if let fIdx = args.firstIndex(of: "--frames") {
    let count = Int(args[fIdx + 1]) ?? 48
    let px = Int(args[fIdx + 2]) ?? 512
    let framesDir = outDir.appendingPathComponent("frames", isDirectory: true)
    try? fm.removeItem(at: framesDir)
    try! fm.createDirectory(at: framesDir, withIntermediateDirectories: true)
    for i in 0..<count {
        let img = renderImage(pixelSize: px, phase: CGFloat(i) / CGFloat(count))
        savePNG(img, to: framesDir.appendingPathComponent(String(format: "f_%03d.png", i)))
    }
    print("rendered \(count) animation frames at \(px)px")
} else {
    let iconsetDir = outDir.appendingPathComponent("AppIcon.iconset", isDirectory: true)
    try? fm.removeItem(at: iconsetDir)
    try! fm.createDirectory(at: iconsetDir, withIntermediateDirectories: true)
    let entries: [(String, Int)] = [
        ("icon_16x16.png", 16), ("icon_16x16@2x.png", 32),
        ("icon_32x32.png", 32), ("icon_32x32@2x.png", 64),
        ("icon_128x128.png", 128), ("icon_128x128@2x.png", 256),
        ("icon_256x256.png", 256), ("icon_256x256@2x.png", 512),
        ("icon_512x512.png", 512), ("icon_512x512@2x.png", 1024)
    ]
    for (name, px) in entries {
        savePNG(renderImage(pixelSize: px), to: iconsetDir.appendingPathComponent(name))
        print("rendered \(name) (\(px)px)")
    }
    savePNG(renderImage(pixelSize: 1024), to: outDir.appendingPathComponent("AppIcon-1024.png"))
    savePNG(renderImage(pixelSize: 256), to: outDir.appendingPathComponent("AppIcon-256.png"))

    // Showcase sheet: light / dark halves + Dock mock
    func makePreview() -> CGImage {
        let W = 1600, H = 1040
        let ctx = CGContext(data: nil, width: W, height: H, bitsPerComponent: 8, bytesPerRow: 0, space: srgb,
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.interpolationQuality = .high
        let Hc = CGFloat(H)
        linear(ctx, from: CGPoint(x: 0, y: Hc), to: CGPoint(x: 0, y: Hc / 2), [hex(0xFAFAFC), hex(0xE9EBF0)], [0, 1], extend: false)
        linear(ctx, from: CGPoint(x: 0, y: Hc / 2), to: CGPoint(x: 0, y: 0), [hex(0x121319), hex(0x07070A)], [0, 1], extend: false)
        let sizes: [(Int, CGFloat)] = [(360, 70), (128, 520), (64, 720), (32, 850), (16, 940)]
        for (px, x) in sizes {
            let img = renderImage(pixelSize: px)
            let sz = CGFloat(px)
            ctx.draw(img, in: CGRect(x: x, y: Hc * 0.75 - sz / 2, width: sz, height: sz))
            ctx.draw(img, in: CGRect(x: x, y: Hc * 0.25 - sz / 2, width: sz, height: sz))
        }
        for (baseY, barAlpha, strokeAlpha) in [(Hc * 0.75 - 78, 0.55, 0.9), (Hc * 0.25 - 78, 0.16, 0.22)] {
            let dock = CGRect(x: 1080, y: baseY, width: 470, height: 130)
            let dp = CGPath(roundedRect: dock, cornerWidth: 36, cornerHeight: 36, transform: nil)
            ctx.saveGState()
            ctx.setShadow(offset: CGSize(width: 0, height: -8), blur: 24, color: hex(0x000000, barAlpha > 0.3 ? 0.16 : 0.5))
            ctx.addPath(dp); ctx.setFillColor(hex(0xFFFFFF, barAlpha)); ctx.fillPath()
            ctx.restoreGState()
            ctx.addPath(dp); ctx.setStrokeColor(hex(0xFFFFFF, strokeAlpha)); ctx.setLineWidth(2); ctx.strokePath()
            let dockIcon = renderImage(pixelSize: 96)
            ctx.draw(dockIcon, in: CGRect(x: dock.minX + 22, y: dock.minY + 17, width: 96, height: 96))
            let palette: [UInt32] = [0x3B82F6, 0x22C55E, 0x8B5CF6, 0xF59E0B]
            for (i, c) in palette.enumerated() {
                let r = CGRect(x: dock.minX + 138 + CGFloat(i) * 80, y: dock.minY + 25, width: 80, height: 80)
                let p = CGPath(roundedRect: r, cornerWidth: 20, cornerHeight: 20, transform: nil)
                ctx.addPath(p)
                ctx.setFillColor(hex(c, barAlpha > 0.3 ? 0.22 : 0.32))
                ctx.fillPath()
            }
        }
        return ctx.makeImage()!
    }
    savePNG(makePreview(), to: outDir.appendingPathComponent("LogoShowcase.png"))
    print("rendered LogoShowcase.png")

    let proc = Process()
    proc.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
    proc.arguments = ["-c", "icns", iconsetDir.path, "-o", outDir.appendingPathComponent("AppIcon.icns").path]
    try! proc.run()
    proc.waitUntilExit()
    print("iconutil exit: \(proc.terminationStatus)")
}
