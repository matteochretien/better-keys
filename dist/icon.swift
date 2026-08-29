#!/usr/bin/env swift
//
// Draws the app icon and writes dist/AppIcon.icns.
//
// The art is code rather than a checked-in design file so the small sizes can differ from
// the large ones: below 32 px the keycap's shadow and the gap around it turn to mush, so
// those slots are drawn flatter and tighter instead of being resampled from the 1024.
//
//   swift dist/icon.swift          # rewrite dist/AppIcon.icns
//   swift dist/icon.swift --png    # also leave the individual PNGs behind, to eyeball
//
import AppKit
import CoreGraphics
import CoreText
import Foundation

// The 1024 grid Apple's icon template uses: 824 pt of art centred in a 1024 pt canvas.
let canvas: CGFloat = 1024
let art = CGRect(x: 100, y: 100, width: 824, height: 824)

let backgroundTop = rgb(0x8E86FF)
let backgroundBottom = rgb(0x3B33CE)
let capTop = rgb(0xFFFFFF)
let capBottom = rgb(0xE9E7FB)
let capSkirt = rgb(0xB6B1EC)
let capShadow = rgb(0x140F4A, 0.35)
let glyphColor = rgb(0x2E27B4)

/// How much of the drawing survives at a given size. The keycap is a white box holding a
/// glyph inside a violet box; by 16 pt that is three nested shapes across sixteen pixels,
/// so the small slots trade detail for contrast.
enum Treatment {
  /// The keycap with its shadow and side wall.
  case full
  /// The same keycap, larger and flat: the shadow only smears at this size.
  case compact
  /// Glyph alone on the tile — the keycap costs more pixels than it earns.
  case minimal

  init(size: CGFloat) {
    switch size {
    case ...16: self = .minimal
    case ...32: self = .compact
    default: self = .full
    }
  }
}

func rgb(_ hex: UInt32, _ alpha: CGFloat = 1) -> CGColor {
  CGColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255,
          green: CGFloat((hex >> 8) & 0xFF) / 255,
          blue: CGFloat(hex & 0xFF) / 255, alpha: alpha)
}

/// macOS corners are a continuous curve, not a circular arc; a superellipse is close enough
/// that the icon sits flush with its neighbours in the Dock.
func superellipse(in rect: CGRect, n: CGFloat = 5) -> CGPath {
  let path = CGMutablePath()
  let (a, b) = (rect.width / 2, rect.height / 2)
  let steps = 720
  for i in 0...steps {
    let t = CGFloat(i) / CGFloat(steps) * 2 * .pi
    let (ct, st) = (cos(t), sin(t))
    let point = CGPoint(x: rect.midX + a * (ct < 0 ? -1 : 1) * pow(abs(ct), 2 / n),
                        y: rect.midY + b * (st < 0 ? -1 : 1) * pow(abs(st), 2 / n))
    i == 0 ? path.move(to: point) : path.addLine(to: point)
  }
  path.closeSubpath()
  return path
}

func fillVertical(_ ctx: CGContext, _ path: CGPath, from top: CGColor, to bottom: CGColor) {
  let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                            colors: [top, bottom] as CFArray, locations: [0, 1])!
  let box = path.boundingBox
  ctx.saveGState()
  ctx.addPath(path)
  ctx.clip()
  ctx.drawLinearGradient(gradient, start: CGPoint(x: box.midX, y: box.maxY),
                         end: CGPoint(x: box.midX, y: box.minY), options: [])
  ctx.restoreGState()
}

/// The Return glyph: down the right side, left along the bottom, into an arrowhead. Drawn
/// rather than set in a font so its weight can follow the size rather than the typeface.
func drawReturnArrow(_ ctx: CGContext, in box: CGRect, stroke: CGFloat, color: CGColor) {
  let head = stroke * 1.9
  let shaft = CGMutablePath()
  shaft.move(to: CGPoint(x: box.maxX, y: box.maxY))
  shaft.addLine(to: CGPoint(x: box.maxX, y: box.minY))
  shaft.addLine(to: CGPoint(x: box.minX + head * 0.75, y: box.minY))

  ctx.saveGState()
  ctx.setLineWidth(stroke)
  ctx.setLineCap(.round)
  ctx.setLineJoin(.round)
  ctx.setStrokeColor(color)
  ctx.addPath(shaft)
  ctx.strokePath()

  let arrowhead = CGMutablePath()
  arrowhead.move(to: CGPoint(x: box.minX, y: box.minY))
  arrowhead.addLine(to: CGPoint(x: box.minX + head, y: box.minY + head * 0.78))
  arrowhead.addLine(to: CGPoint(x: box.minX + head, y: box.minY - head * 0.78))
  arrowhead.closeSubpath()
  ctx.addPath(arrowhead)
  ctx.setFillColor(color)
  ctx.fillPath()
  ctx.restoreGState()
}

func drawIcon(_ ctx: CGContext, treatment: Treatment) {
  // The minimal tile has no keycap to frame the glyph, so it takes the border padding back
  // and spends it on the arrow instead.
  let tile = treatment == .minimal ? art.insetBy(dx: -20, dy: -20) : art
  fillVertical(ctx, superellipse(in: tile), from: backgroundTop, to: backgroundBottom)

  guard treatment != .minimal else {
    let box = CGRect(x: tile.midX - tile.width * 0.27, y: tile.midY - tile.height * 0.21,
                     width: tile.width * 0.54, height: tile.height * 0.42)
    drawReturnArrow(ctx, in: box, stroke: tile.width * 0.15, color: capTop)
    return
  }

  let side = tile.width * (treatment == .compact ? 0.70 : 0.62)
  let cap = CGRect(x: tile.midX - side / 2, y: tile.midY - side / 2 + tile.height * 0.02,
                   width: side, height: side)
  let radius = side * 0.19

  // The skirt is the keycap's side wall: the same shape, dropped and darkened.
  let skirt = CGPath(roundedRect: cap.offsetBy(dx: 0, dy: -side * 0.075),
                     cornerWidth: radius, cornerHeight: radius, transform: nil)
  ctx.saveGState()
  if treatment == .full {
    ctx.setShadow(offset: CGSize(width: 0, height: -side * 0.05), blur: side * 0.12, color: capShadow)
  }
  ctx.addPath(skirt)
  ctx.setFillColor(capSkirt)
  ctx.fillPath()
  ctx.restoreGState()

  let face = CGPath(roundedRect: cap, cornerWidth: radius, cornerHeight: radius, transform: nil)
  fillVertical(ctx, face, from: capTop, to: capBottom)

  let glyph = CGRect(x: cap.midX - side * 0.26, y: cap.midY - side * 0.20,
                     width: side * 0.52, height: side * 0.40)
  drawReturnArrow(ctx, in: glyph, stroke: side * (treatment == .compact ? 0.13 : 0.115),
                  color: glyphColor)
}

func render(size: CGFloat) -> CGImage {
  let ctx = CGContext(data: nil, width: Int(size), height: Int(size), bitsPerComponent: 8,
                      bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
  ctx.interpolationQuality = .high
  ctx.scaleBy(x: size / canvas, y: size / canvas)
  drawIcon(ctx, treatment: Treatment(size: size))
  return ctx.makeImage()!
}

func write(_ image: CGImage, to path: String) {
  let destination = CGImageDestinationCreateWithURL(
    URL(fileURLWithPath: path) as CFURL, "public.png" as CFString, 1, nil)!
  CGImageDestinationAddImage(destination, image, nil)
  CGImageDestinationFinalize(destination)
}

// Every slot iconutil expects; macOS picks by display scale, so both halves of each pair
// have to be there.
let slots: [(name: String, size: CGFloat)] = [
  ("icon_16x16", 16), ("icon_16x16@2x", 32),
  ("icon_32x32", 32), ("icon_32x32@2x", 64),
  ("icon_128x128", 128), ("icon_128x128@2x", 256),
  ("icon_256x256", 256), ("icon_256x256@2x", 512),
  ("icon_512x512", 512), ("icon_512x512@2x", 1024),
]

let dist = URL(fileURLWithPath: CommandLine.arguments[0]).deletingLastPathComponent().path
let iconset = "\(dist)/AppIcon.iconset"
try? FileManager.default.removeItem(atPath: iconset)
try FileManager.default.createDirectory(atPath: iconset, withIntermediateDirectories: true)

var rendered: [CGFloat: CGImage] = [:]
for slot in slots {
  let image = rendered[slot.size] ?? render(size: slot.size)
  rendered[slot.size] = image
  write(image, to: "\(iconset)/\(slot.name).png")
}

let iconutil = Process()
iconutil.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
iconutil.arguments = ["-c", "icns", iconset, "-o", "\(dist)/AppIcon.icns"]
try iconutil.run()
iconutil.waitUntilExit()
guard iconutil.terminationStatus == 0 else { exit(iconutil.terminationStatus) }

if !CommandLine.arguments.contains("--png") {
  try? FileManager.default.removeItem(atPath: iconset)
}

print("Wrote \(dist)/AppIcon.icns")
