// Renders the app icon and the menu-bar icon into an asset catalog
// Usage: swift Design/render-icons.swift App/Assets.xcassets

import AppKit
import CoreGraphics
import Foundation

struct Segment {
    let start: CGPoint
    let end: CGPoint
}

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data("render-icons: \(message)\n".utf8))
    exit(1)
}

func color(_ value: UInt32, alpha: CGFloat = 1) -> CGColor {
    CGColor(
        srgbRed: CGFloat((value >> 16) & 0xFF) / 255,
        green: CGFloat((value >> 8) & 0xFF) / 255,
        blue: CGFloat(value & 0xFF) / 255,
        alpha: alpha
    )
}

func stroke(_ segments: [Segment], in context: CGContext, width: CGFloat, color strokeColor: CGColor) {
    let path = CGMutablePath()
    for segment in segments {
        path.move(to: segment.start)
        path.addLine(to: segment.end)
    }
    context.addPath(path)
    context.setStrokeColor(strokeColor)
    context.setLineWidth(width)
    context.setLineCap(.round)
    context.strokePath()
}

func fillVertically(_ context: CGContext, from top: CGColor, to bottom: CGColor, in rect: CGRect) {
    guard
        let gradient = CGGradient(
            colorsSpace: CGColorSpace(name: CGColorSpace.sRGB),
            colors: [top, bottom] as CFArray,
            locations: [0, 1]
        )
    else { fail("cannot create a gradient") }
    context.drawLinearGradient(
        gradient,
        start: CGPoint(x: rect.midX, y: rect.maxY),
        end: CGPoint(x: rect.midX, y: rect.minY),
        options: []
    )
}

// The same sharp is drawn on the app icon and in the menu bar. Offset uprights and rising crossbars make it a
// music sharp rather than a number sign
func drawSharp(in context: CGContext, center: CGPoint, height: CGFloat, color sharpColor: CGColor) {
    let upright = 0.17 * height
    let barHalfWidth = 0.34 * height
    let barOffset = 0.16 * height
    let rise = 0.10 * height
    var segments = [
        Segment(
            start: CGPoint(x: center.x - upright, y: center.y - 0.50 * height),
            end: CGPoint(x: center.x - upright, y: center.y + 0.42 * height)
        ),
        Segment(
            start: CGPoint(x: center.x + upright, y: center.y - 0.42 * height),
            end: CGPoint(x: center.x + upright, y: center.y + 0.50 * height)
        ),
    ]
    for offset in [-barOffset, barOffset] {
        segments.append(
            Segment(
                start: CGPoint(x: center.x - barHalfWidth, y: center.y + offset - rise / 2),
                end: CGPoint(x: center.x + barHalfWidth, y: center.y + offset + rise / 2)
            )
        )
    }
    stroke(segments, in: context, width: 0.13 * height, color: sharpColor)
}

// Drawn on a 1024-point canvas with the macOS icon grid: an 824-point rounded square with a drop shadow
func drawAppIcon(in context: CGContext) {
    let canvas: CGFloat = 1024
    let page = CGRect(x: 100, y: 100, width: 824, height: 824)
    let outline = CGPath(roundedRect: page, cornerWidth: 185, cornerHeight: 185, transform: nil)
    let paperTop = color(0xFFFDF6)
    let paperBottom = color(0xF4ECD8)

    context.saveGState()
    context.setShadow(offset: CGSize(width: 0, height: -10), blur: 24, color: CGColor(gray: 0, alpha: 0.28))
    context.addPath(outline)
    context.setFillColor(paperBottom)
    context.fillPath()
    context.restoreGState()

    context.saveGState()
    context.addPath(outline)
    context.clip()
    fillVertically(context, from: paperTop, to: paperBottom, in: page)
    let rules = (0..<5).map { index in
        let y = 622 - CGFloat(index) * 124
        return Segment(start: CGPoint(x: 0, y: y), end: CGPoint(x: canvas, y: y))
    }
    stroke(rules, in: context, width: 7, color: color(0x9DB0CF, alpha: 0.55))
    context.setLineCap(.butt)
    context.setStrokeColor(color(0xD9493F, alpha: 0.8))
    context.setLineWidth(12)
    context.move(to: CGPoint(x: 230, y: page.minY))
    context.addLine(to: CGPoint(x: 230, y: page.maxY))
    context.strokePath()
    drawSharp(in: context, center: CGPoint(x: 378, y: 758), height: 200, color: color(0xD9493F))
    fillVertically(
        context,
        from: CGColor(gray: 1, alpha: 0.18),
        to: CGColor(gray: 1, alpha: 0),
        in: CGRect(x: 0, y: page.midY, width: canvas, height: page.height / 2)
    )
    context.restoreGState()

    context.addPath(outline)
    context.setStrokeColor(CGColor(gray: 0, alpha: 0.12))
    context.setLineWidth(2)
    context.strokePath()
}

// The margin line is as tall as the sharp so it reads as part of the glyph, not as a separator between
// menu-bar items
func drawMenuBarIcon(in context: CGContext, size: CGSize) {
    let height: CGFloat = 16
    let glyphWidth = 0.91 * height
    let left = (size.width - glyphWidth) / 2 + 0.03 * height
    let middle = size.height / 2
    let sharpHeight = 0.84 * height
    let black = CGColor(gray: 0, alpha: 1)
    let margin = Segment(
        start: CGPoint(x: left, y: middle - sharpHeight / 2),
        end: CGPoint(x: left, y: middle + sharpHeight / 2)
    )
    stroke([margin], in: context, width: 0.06 * height, color: black)
    drawSharp(in: context, center: CGPoint(x: left + 0.54 * height, y: middle), height: sharpHeight, color: black)
}

func writePNG(pixels: Int, to url: URL) {
    guard
        let space = CGColorSpace(name: CGColorSpace.sRGB),
        let context = CGContext(
            data: nil,
            width: pixels,
            height: pixels,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: space,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )
    else { fail("cannot create a \(pixels)-pixel bitmap") }
    context.scaleBy(x: CGFloat(pixels) / 1024, y: CGFloat(pixels) / 1024)
    drawAppIcon(in: context)
    guard
        let image = context.makeImage(),
        let data = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])
    else { fail("cannot encode \(url.lastPathComponent)") }
    write(data, to: url)
}

func writePDF(size: CGSize, to url: URL) {
    var mediaBox = CGRect(origin: .zero, size: size)
    guard let context = CGContext(url as CFURL, mediaBox: &mediaBox, nil) else {
        fail("cannot create \(url.lastPathComponent)")
    }
    context.beginPDFPage(nil)
    drawMenuBarIcon(in: context, size: size)
    context.endPDFPage()
    context.closePDF()
}

func writeJSON(_ object: Any, to url: URL) {
    do {
        var data = try JSONSerialization.data(withJSONObject: object, options: [.prettyPrinted, .sortedKeys])
        data.append(Data("\n".utf8))
        write(data, to: url)
    } catch {
        fail("cannot encode \(url.lastPathComponent): \(error)")
    }
}

func write(_ data: Data, to url: URL) {
    do {
        try data.write(to: url, options: .atomic)
    } catch {
        fail("cannot write \(url.path): \(error)")
    }
}

func makeDirectory(_ url: URL) {
    do {
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    } catch {
        fail("cannot create \(url.path): \(error)")
    }
}

guard CommandLine.arguments.count == 2 else { fail("usage: swift Design/render-icons.swift <Assets.xcassets>") }
let catalog = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
let xcodeInfo: [String: Any] = ["author": "xcode", "version": 1]
makeDirectory(catalog)
writeJSON(["info": xcodeInfo], to: catalog.appendingPathComponent("Contents.json"))

let appIcon = catalog.appendingPathComponent("AppIcon.appiconset", isDirectory: true)
makeDirectory(appIcon)
var appIconImages: [[String: String]] = []
for points in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let filename = "icon_\(points)x\(points)\(scale == 2 ? "@2x" : "").png"
        writePNG(pixels: points * scale, to: appIcon.appendingPathComponent(filename))
        appIconImages.append([
            "filename": filename, "idiom": "mac", "scale": "\(scale)x", "size": "\(points)x\(points)",
        ])
    }
}
writeJSON(["images": appIconImages, "info": xcodeInfo], to: appIcon.appendingPathComponent("Contents.json"))

let menuBarIcon = catalog.appendingPathComponent("MenuBarIcon.imageset", isDirectory: true)
makeDirectory(menuBarIcon)
writePDF(size: CGSize(width: 16, height: 16), to: menuBarIcon.appendingPathComponent("MenuBarIcon.pdf"))
writeJSON(
    [
        "images": [["filename": "MenuBarIcon.pdf", "idiom": "universal"]],
        "info": xcodeInfo,
        "properties": ["preserves-vector-representation": true, "template-rendering-intent": "template"],
    ],
    to: menuBarIcon.appendingPathComponent("Contents.json")
)
