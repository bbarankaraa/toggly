import AppKit

let fm = FileManager.default
let assets = URL(fileURLWithPath: "Assets")

func loadRGBA(_ url: URL) -> (CGContext, Int, Int) {
    let src = CGImageSourceCreateWithURL(url as CFURL, nil)!
    let img = CGImageSourceCreateImageAtIndex(src, 0, nil)!
    let w = img.width, h = img.height
    let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                        space: CGColorSpace(name: CGColorSpace.sRGB)!,
                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    ctx.draw(img, in: CGRect(x: 0, y: 0, width: w, height: h))
    return (ctx, w, h)
}

func alphaBounds(_ ctx: CGContext, _ w: Int, _ h: Int, threshold: UInt8 = 128) -> CGRect {
    let p = ctx.data!.assumingMemoryBound(to: UInt8.self)
    var minX = w, minY = h, maxX = -1, maxY = -1
    for row in 0..<h {
        for x in 0..<w where p[(row * w + x) * 4 + 3] > threshold {
            minX = min(minX, x); maxX = max(maxX, x)
            minY = min(minY, row); maxY = max(maxY, row)
        }
    }
    return CGRect(x: minX, y: h - 1 - maxY, width: maxX - minX + 1, height: maxY - minY + 1)
}

func writePNG(_ image: CGImage, _ url: URL) {
    let dest = CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil)!
    CGImageDestinationAddImage(dest, image, nil)
    CGImageDestinationFinalize(dest)
}

func render(_ size: (Int, Int), _ draw: (CGContext) -> Void) -> CGImage {
    let ctx = CGContext(data: nil, width: size.0, height: size.1, bitsPerComponent: 8, bytesPerRow: 0,
                        space: CGColorSpace(name: CGColorSpace.sRGB)!,
                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    ctx.interpolationQuality = .high
    draw(ctx)
    return ctx.makeImage()!
}

do {
    let (ctx, w, h) = loadRGBA(assets.appendingPathComponent("AppIcon-source.png"))
    let src = ctx.makeImage()!
    let bounds = alphaBounds(ctx, w, h)
    let crop = src.cropping(to: CGRect(x: bounds.minX, y: CGFloat(h) - bounds.maxY,
                                       width: bounds.width, height: bounds.height))!

    let master = render((1024, 1024)) { c in
        let side: CGFloat = 824
        let scale = side / max(bounds.width, bounds.height)
        let dw = bounds.width * scale, dh = bounds.height * scale
        c.draw(crop, in: CGRect(x: (1024 - dw) / 2, y: (1024 - dh) / 2, width: dw, height: dh))
    }
    writePNG(master, assets.appendingPathComponent("AppIcon-1024.png"))

    let iconset = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("AppIcon.iconset")
    try? fm.removeItem(at: iconset)
    try fm.createDirectory(at: iconset, withIntermediateDirectories: true)
    for base in [16, 32, 128, 256, 512] {
        for scale in [1, 2] {
            let px = base * scale
            let img = render((px, px)) { $0.draw(master, in: CGRect(x: 0, y: 0, width: px, height: px)) }
            let name = scale == 1 ? "icon_\(base)x\(base).png" : "icon_\(base)x\(base)@2x.png"
            writePNG(img, iconset.appendingPathComponent(name))
        }
    }
    let p = Process()
    p.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
    p.arguments = ["-c", "icns", iconset.path, "-o", assets.appendingPathComponent("AppIcon.icns").path]
    try p.run(); p.waitUntilExit()
    print("AppIcon.icns hazır")
}

do {
    let (ctx, w, h) = loadRGBA(assets.appendingPathComponent("MenuBarIcon-source.png"))
    let p = ctx.data!.assumingMemoryBound(to: UInt8.self)
    for i in 0..<(w * h) {
        let a = Double(p[i * 4 + 3]) / 255
        guard a > 0 else { continue }
        let lum = (0.299 * Double(p[i * 4]) + 0.587 * Double(p[i * 4 + 1]) + 0.114 * Double(p[i * 4 + 2])) / 255 / a
        let outA = UInt8(max(0, min(255, (1 - lum) * a * 255)))
        p[i * 4] = 0; p[i * 4 + 1] = 0; p[i * 4 + 2] = 0; p[i * 4 + 3] = outA
    }
    let bounds = alphaBounds(ctx, w, h, threshold: 40)
    let full = ctx.makeImage()!
    let crop = full.cropping(to: CGRect(x: bounds.minX, y: CGFloat(h) - bounds.maxY,
                                        width: bounds.width, height: bounds.height))!

    for (scale, suffix) in [(1, ""), (2, "@2x")] {
        let hh = 18 * scale
        let ww = Int((CGFloat(hh) * bounds.width / bounds.height).rounded())
        let img = render((ww, hh)) { $0.draw(crop, in: CGRect(x: 0, y: 0, width: ww, height: hh)) }
        writePNG(img, assets.appendingPathComponent("MenuBarIcon\(suffix).png"))
    }
    print("MenuBarIcon.png hazır")
}
