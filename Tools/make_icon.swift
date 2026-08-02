import AppKit

// 用法: swift Tools/make_icon.swift <artwork.(jpg|png)> <输出 iconset 目录>
// 按 macOS Big Sur+ 图标栅格合成：squircle 占画布 824/1024，圆角半径约 22.37%，带投影，四周透明
let args = CommandLine.arguments
guard args.count == 3 else {
    print("usage: make_icon.swift <artwork> <out.iconset>")
    exit(1)
}
let artPath = args[1]
let outDir = args[2]

guard let art = NSImage(contentsOfFile: artPath),
      let cgArt = art.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
    print("无法读取素材: \(artPath)")
    exit(1)
}

try? FileManager.default.createDirectory(atPath: outDir, withIntermediateDirectories: true)

// iconset 规范：(点尺寸, 文件名)
let specs: [(Int, String)] = [
    (16, "icon_16x16"), (32, "icon_16x16@2x"),
    (32, "icon_32x32"), (64, "icon_32x32@2x"),
    (128, "icon_128x128"), (256, "icon_128x128@2x"),
    (256, "icon_256x256"), (512, "icon_256x256@2x"),
    (512, "icon_512x512"), (1024, "icon_512x512@2x"),
]

for (size, name) in specs {
    let s = CGFloat(size)
    guard let ctx = CGContext(
        data: nil, width: size, height: size, bitsPerComponent: 8,
        bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    ) else { continue }

    // Big Sur 栅格：图标占画布 824/1024 ≈ 80.5%，居中
    let iconSide = s * 824.0 / 1024.0
    let rect = CGRect(x: (s - iconSide) / 2, y: (s - iconSide) / 2, width: iconSide, height: iconSide)
    let radius = iconSide * 0.2237
    let path = CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)

    // 先填充形状投下柔和阴影（CG 坐标系 y 轴向上，正 offset.height 即视觉上向下）
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -s * 0.012),
                  blur: s * 0.025,
                  color: CGColor(gray: 0, alpha: 0.35))
    ctx.addPath(path)
    ctx.setFillColor(CGColor(gray: 0, alpha: 1))
    ctx.fillPath()
    ctx.restoreGState()

    // 裁剪为 squircle 并绘制素材
    ctx.addPath(path)
    ctx.clip()
    ctx.draw(cgArt, in: rect)

    guard let img = ctx.makeImage() else { continue }
    let url = URL(fileURLWithPath: "\(outDir)/\(name).png")
    guard let dest = CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil) else { continue }
    CGImageDestinationAddImage(dest, img, nil)
    CGImageDestinationFinalize(dest)
}
print("iconset 已生成: \(outDir)")
