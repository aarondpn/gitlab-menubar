#!/usr/bin/env swift
// Draws the GitLab Menubar app icon with CoreGraphics and writes every macOS icon size into
// gitlab-menubar/Resources/Assets.xcassets/AppIcon.appiconset (PNGs + Contents.json).
//
// Usage: swift scripts/generate-app-icon.swift [output-appiconset-dir]
//
// The motif is an original "branch merging into trunk" graph: a white trunk with two commits
// and a mint feature branch curving into it, on a deep indigo squircle. It deliberately avoids
// GitLab's logo, tanuki and orange palette.

import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

let scriptURL = URL(fileURLWithPath: #filePath)
let repoRoot = scriptURL.deletingLastPathComponent().deletingLastPathComponent()
let outputDirectory = CommandLine.arguments.count > 1
    ? URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
    : repoRoot.appending(path: "gitlab-menubar/Resources/Assets.xcassets/AppIcon.appiconset", directoryHint: .isDirectory)

func color(_ hex: UInt32, _ alpha: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255, alpha: alpha)
}

/// Superellipse ("squircle") close to the macOS icon shape.
func squircle(in rect: CGRect, exponent: CGFloat = 5) -> CGPath {
    let path = CGMutablePath()
    let a = rect.width / 2, b = rect.height / 2
    let center = CGPoint(x: rect.midX, y: rect.midY)
    let steps = 720
    for step in 0...steps {
        let t = CGFloat(step) / CGFloat(steps) * 2 * .pi
        let c = cos(t), s = sin(t)
        let x = center.x + a * (c >= 0 ? 1 : -1) * pow(abs(c), 2 / exponent)
        let y = center.y + b * (s >= 0 ? 1 : -1) * pow(abs(s), 2 / exponent)
        if step == 0 { path.move(to: CGPoint(x: x, y: y)) } else { path.addLine(to: CGPoint(x: x, y: y)) }
    }
    path.closeSubpath()
    return path
}

func drawIcon(pixels: Int) -> CGImage? {
    let space = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
    guard let ctx = CGContext(data: nil, width: pixels, height: pixels, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
    let scale = CGFloat(pixels) / 1024
    ctx.scaleBy(x: scale, y: scale)
    // Work top-down in a 1024 canvas.
    ctx.translateBy(x: 0, y: 1024)
    ctx.scaleBy(x: 1, y: -1)
    ctx.interpolationQuality = .high
    ctx.setShouldAntialias(true)

    // Small sizes get heavier strokes so the graph stays legible.
    let weight: CGFloat = pixels <= 32 ? 1.35 : pixels <= 64 ? 1.15 : 1

    let body = CGRect(x: 100, y: 100, width: 824, height: 824)
    let shape = squircle(in: body)

    // Drop shadow under the tile (macOS icon grid).
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: 12), blur: 28, color: color(0x000000, 0.32))
    ctx.addPath(shape)
    ctx.setFillColor(color(0x252B8F))
    ctx.fillPath()
    ctx.restoreGState()

    // Tile: deep indigo, slightly lighter at the top.
    ctx.saveGState()
    ctx.addPath(shape)
    ctx.clip()
    if let gradient = CGGradient(colorsSpace: space, colors: [color(0x4250E0), color(0x1C2170)] as CFArray, locations: [0, 1]) {
        ctx.drawLinearGradient(gradient, start: CGPoint(x: 512, y: 100), end: CGPoint(x: 512, y: 924), options: [])
    }
    // Soft top sheen.
    if let sheen = CGGradient(colorsSpace: space, colors: [color(0xFFFFFF, 0.16), color(0xFFFFFF, 0)] as CFArray, locations: [0, 1]) {
        ctx.drawLinearGradient(sheen, start: CGPoint(x: 512, y: 100), end: CGPoint(x: 512, y: 520), options: [])
    }
    ctx.restoreGState()

    // Hairline inner edge.
    ctx.saveGState()
    ctx.addPath(shape)
    ctx.setStrokeColor(color(0xFFFFFF, 0.14))
    ctx.setLineWidth(4)
    ctx.addPath(shape)
    ctx.clip()
    ctx.addPath(shape)
    ctx.strokePath()
    ctx.restoreGState()

    // The graph.
    let trunkX: CGFloat = 412
    let topCommit = CGPoint(x: trunkX, y: 290)
    let bottomCommit = CGPoint(x: trunkX, y: 734)
    let branchCommit = CGPoint(x: 648, y: 382)
    let stroke: CGFloat = 54 * weight
    let commitRadius: CGFloat = 62 * weight
    let white = color(0xFFFFFF)
    let mint = color(0x4BE3A4)

    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: 10), blur: 18, color: color(0x0A0D40, 0.45))
    ctx.beginTransparencyLayer(auxiliaryInfo: nil)
    ctx.setLineCap(.round)
    ctx.setLineJoin(.round)
    ctx.setLineWidth(stroke)

    // Feature branch curving into the trunk (drawn first, the trunk sits on top).
    let branch = CGMutablePath()
    branch.move(to: branchCommit)
    branch.addLine(to: CGPoint(x: branchCommit.x, y: 470))
    branch.addCurve(to: CGPoint(x: trunkX, y: 664),
                    control1: CGPoint(x: branchCommit.x, y: 590),
                    control2: CGPoint(x: trunkX, y: 560))
    ctx.addPath(branch)
    ctx.setStrokeColor(mint)
    ctx.strokePath()

    // Trunk.
    ctx.move(to: topCommit)
    ctx.addLine(to: bottomCommit)
    ctx.setStrokeColor(white)
    ctx.strokePath()

    // Commits.
    func commit(_ center: CGPoint, _ fill: CGColor, radius: CGFloat) {
        ctx.addEllipse(in: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2))
        ctx.setFillColor(fill)
        ctx.fillPath()
    }
    commit(topCommit, white, radius: commitRadius)
    commit(bottomCommit, white, radius: commitRadius * 1.08)
    commit(branchCommit, mint, radius: commitRadius)
    ctx.endTransparencyLayer()
    ctx.restoreGState()

    // Merge point: a small ring where the branch lands.
    if pixels >= 64 {
        let ring: CGFloat = 20
        ctx.setFillColor(color(0x1F2478))
        ctx.addEllipse(in: CGRect(x: bottomCommit.x - ring, y: bottomCommit.y - ring, width: ring * 2, height: ring * 2))
        ctx.fillPath()
    }
    return ctx.makeImage()
}

func writePNG(_ image: CGImage, to url: URL) throws {
    guard let destination = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil) else {
        throw NSError(domain: "icon", code: 1, userInfo: [NSLocalizedDescriptionKey: "cannot create \(url.path)"])
    }
    CGImageDestinationAddImage(destination, image, nil)
    guard CGImageDestinationFinalize(destination) else {
        throw NSError(domain: "icon", code: 2, userInfo: [NSLocalizedDescriptionKey: "cannot write \(url.path)"])
    }
}

struct Entry { let points: Int; let scale: Int }
let entries = [16, 32, 128, 256, 512].flatMap { [Entry(points: $0, scale: 1), Entry(points: $0, scale: 2)] }

try FileManager.default.createDirectory(at: outputDirectory, withIntermediateDirectories: true)
var images: [[String: String]] = []
for entry in entries {
    let pixels = entry.points * entry.scale
    let name = "icon_\(entry.points)x\(entry.points)\(entry.scale == 2 ? "@2x" : "").png"
    guard let image = drawIcon(pixels: pixels) else { fatalError("drawing \(name) failed") }
    try writePNG(image, to: outputDirectory.appending(path: name))
    images.append(["filename": name, "idiom": "mac", "scale": "\(entry.scale)x", "size": "\(entry.points)x\(entry.points)"])
    print("wrote \(name) (\(pixels) px)")
}
let contents: [String: Any] = ["images": images, "info": ["author": "xcode", "version": 1]]
let json = try JSONSerialization.data(withJSONObject: contents, options: [.prettyPrinted, .sortedKeys])
try json.write(to: outputDirectory.appending(path: "Contents.json"))
print("wrote Contents.json to \(outputDirectory.path)")
