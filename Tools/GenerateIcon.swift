import AppKit
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

guard CommandLine.arguments.count >= 2 else {
    fputs("Usage: GenerateIcon.swift <output.icns>\n", stderr)
    exit(1)
}

let outputPath = CommandLine.arguments[1]
let sourcePath = URL(fileURLWithPath: outputPath)
    .deletingLastPathComponent()
    .appendingPathComponent("AppIconSource.jpg")

guard let nsImg = NSImage(contentsOf: sourcePath),
      let srcCG = nsImg.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
    fputs("Failed to load \(sourcePath.path)\n", stderr)
    exit(1)
}

// Find tight bounding box of the squircle against pure white background
func findSquircleBounds(in image: CGImage) -> CGRect {
    let w = image.width
    let h = image.height
    var bytes = [UInt8](repeating: 255, count: w * h * 4)
    let cs = CGColorSpaceCreateDeviceRGB()
    let ctx = CGContext(
        data: &bytes,
        width: w,
        height: h,
        bitsPerComponent: 8,
        bytesPerRow: w * 4,
        space: cs,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    )!
    ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))

    var minX = w, maxX = 0, minY = h, maxY = 0
    for y in 0..<h {
        for x in 0..<w {
            let idx = (y * w + x) * 4
            let r = bytes[idx], g = bytes[idx + 1], b = bytes[idx + 2]
            // Anything darker than near-white (#F6F6F6)
            if r < 246 || g < 246 || b < 246 {
                if x < minX { minX = x }
                if x > maxX { maxX = x }
                if y < minY { minY = y }
                if y > maxY { maxY = y }
            }
        }
    }
    guard maxX > minX && maxY > minY else {
        return CGRect(x: 0, y: 0, width: w, height: h)
    }
    return CGRect(x: minX, y: minY, width: maxX - minX + 1, height: maxY - minY + 1)
}

let cropRect = findSquircleBounds(in: srcCG)
let croppedCG = srcCG.cropping(to: cropRect) ?? srcCG

// Continuous macOS squircle path approximation
func macOSSquirclePath(in rect: CGRect) -> CGPath {
    CGPath(
        roundedRect: rect,
        cornerWidth: rect.width * 0.2237,
        cornerHeight: rect.height * 0.2237,
        transform: nil
    )
}

func renderIconPNG(size: Int) -> Data {
    let s = CGFloat(size)
    let colorSpace = CGColorSpaceCreateDeviceRGB()
    let ctx = CGContext(
        data: nil,
        width: size,
        height: size,
        bitsPerComponent: 8,
        bytesPerRow: size * 4,
        space: colorSpace,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    )!

    ctx.interpolationQuality = .high
    // Apple macOS icon grid: ~82.4% squircle inside transparent 1024x1024 canvas
    let inset = s * 0.088
    let tileRect = CGRect(x: inset, y: inset, width: s - inset * 2, height: s - inset * 2)
    let squircle = macOSSquirclePath(in: tileRect)

    // Subtle macOS icon drop shadow
    ctx.saveGState()
    ctx.setShadow(
        offset: CGSize(width: 0, height: -s * 0.012),
        blur: s * 0.025,
        color: CGColor(red: 0, green: 0, blue: 0, alpha: 0.22)
    )
    ctx.setFillColor(CGColor(red: 0.99, green: 0.96, blue: 0.92, alpha: 1.0))
    ctx.addPath(squircle)
    ctx.fillPath()
    ctx.restoreGState()

    // Clip cleanly to the squircle (slightly inset 1px inside artwork edge to eliminate any white fringe)
    ctx.saveGState()
    ctx.addPath(squircle)
    ctx.clip()
    let bleed = tileRect.width * 0.008
    ctx.draw(croppedCG, in: tileRect.insetBy(dx: -bleed, dy: -bleed))
    ctx.restoreGState()

    let cgImage = ctx.makeImage()!
    let data = NSMutableData()
    let dest = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil)!
    CGImageDestinationAddImage(dest, cgImage, nil)
    CGImageDestinationFinalize(dest)
    return data as Data
}

let chunks: [(String, Int)] = [
    ("ic11", 32),
    ("ic12", 64),
    ("ic07", 128),
    ("ic13", 256),
    ("ic08", 256),
    ("ic14", 512),
    ("ic09", 512),
    ("ic10", 1024)
]

func appendUInt32BE(_ data: inout Data, _ value: UInt32) {
    var be = value.bigEndian
    withUnsafeBytes(of: &be) { data.append(contentsOf: $0) }
}

var body = Data()
var preview1024 = Data()
for (code, px) in chunks {
    let png = renderIconPNG(size: px)
    if px == 1024 { preview1024 = png }
    body.append(contentsOf: code.utf8)
    appendUInt32BE(&body, UInt32(8 + png.count))
    body.append(png)
}

var icns = Data()
icns.append(contentsOf: "icns".utf8)
appendUInt32BE(&icns, UInt32(8 + body.count))
icns.append(body)

let outURL = URL(fileURLWithPath: outputPath)
try FileManager.default.createDirectory(at: outURL.deletingLastPathComponent(), withIntermediateDirectories: true)
try icns.write(to: outURL)

let pngOut = outURL.deletingLastPathComponent().appendingPathComponent("AppIcon.png")
try preview1024.write(to: pngOut)
print("Wrote \(outputPath) (\(icns.count) bytes) and \(pngOut.path)")
