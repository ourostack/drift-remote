#!/usr/bin/env swift
import AppKit
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

let size = 1024
let bytesPerRow = size * 4
let colorSpace = CGColorSpaceCreateDeviceRGB()

func color(_ hex: UInt32, alpha: CGFloat = 1) -> CGColor {
    CGColor(
        colorSpace: colorSpace,
        components: [
            CGFloat((hex >> 16) & 0xFF) / 255,
            CGFloat((hex >> 8) & 0xFF) / 255,
            CGFloat(hex & 0xFF) / 255,
            alpha
        ]
    )!
}

func drawIcon(to url: URL) throws {
    guard let context = CGContext(
        data: nil,
        width: size,
        height: size,
        bitsPerComponent: 8,
        bytesPerRow: bytesPerRow,
        space: colorSpace,
        bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
    ) else { throw NSError(domain: "DriftIcon", code: 1) }

    context.setFillColor(color(0x07080B))
    context.fill(CGRect(x: 0, y: 0, width: size, height: size))
    context.translateBy(x: 0, y: CGFloat(size))
    context.scaleBy(x: 1, y: -1)

    func withRotation(_ degrees: CGFloat, center: CGPoint, body: () -> Void) {
        context.saveGState()
        context.translateBy(x: center.x, y: center.y)
        context.rotate(by: degrees * .pi / 180)
        context.translateBy(x: -center.x, y: -center.y)
        body()
        context.restoreGState()
    }

    withRotation(-7, center: CGPoint(x: 512, y: 512)) {
        context.setFillColor(color(0x1B202A))
        context.addPath(CGPath(roundedRect: CGRect(x: 214, y: 246, width: 596, height: 532), cornerWidth: 142, cornerHeight: 142, transform: nil))
        context.fillPath()
    }

    let frontCenter = CGPoint(x: 542, y: 452)
    withRotation(7, center: frontCenter) {
        let front = CGPath(roundedRect: CGRect(x: 274, y: 186, width: 536, height: 532), cornerWidth: 134, cornerHeight: 134, transform: nil)
        context.saveGState()
        context.addPath(front)
        context.clip()
        let gradient = CGGradient(colorsSpace: colorSpace, colors: [color(0x94A1FF), color(0x6679F6)] as CFArray, locations: [0, 1])!
        context.drawLinearGradient(gradient, start: CGPoint(x: 274, y: 186), end: CGPoint(x: 810, y: 718), options: [])
        context.restoreGState()

        context.setFillColor(color(0x0D1017, alpha: 0.92))
        context.addPath(CGPath(roundedRect: CGRect(x: 334, y: 246, width: 416, height: 412), cornerWidth: 104, cornerHeight: 104, transform: nil))
        context.fillPath()

        context.setFillColor(color(0xF5F6F2))
        context.fillEllipse(in: CGRect(x: 619, y: 307, width: 38, height: 38))
    }

    guard let image = context.makeImage(),
          let destination = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil) else {
        throw NSError(domain: "DriftIcon", code: 2)
    }
    CGImageDestinationAddImage(destination, image, [kCGImagePropertyHasAlpha: false] as CFDictionary)
    guard CGImageDestinationFinalize(destination) else { throw NSError(domain: "DriftIcon", code: 3) }
}

let script = URL(fileURLWithPath: CommandLine.arguments[0]).standardizedFileURL
let output = script.deletingLastPathComponent().deletingLastPathComponent()
    .appendingPathComponent("DriftRemote/Resources/Assets.xcassets/AppIcon.appiconset", isDirectory: true)

for filename in ["AppIcon-1024.png", "AppIcon-1024-dark.png", "AppIcon-1024-tinted.png"] {
    try drawIcon(to: output.appendingPathComponent(filename))
}
