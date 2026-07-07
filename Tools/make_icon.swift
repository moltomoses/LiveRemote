import AppKit
import CoreGraphics

let size = 1024
let cs = CGColorSpace(name: CGColorSpace.sRGB)!
let ctx = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8,
                    bytesPerRow: 0, space: cs,
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!

func color(_ hex: UInt32, _ alpha: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255,
            green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255, alpha: alpha)
}

// Background: deep navy -> WVU blue diagonal
let bg = CGGradient(colorsSpace: cs,
                    colors: [color(0x000E20), color(0x002855), color(0x0A3A6E)] as CFArray,
                    locations: [0, 0.55, 1])!
ctx.drawLinearGradient(bg, start: CGPoint(x: 0, y: CGFloat(size)),
                       end: CGPoint(x: CGFloat(size), y: 0), options: [])

// Soft gold glow behind the letter
let glow = CGGradient(colorsSpace: cs,
                      colors: [color(0xEAAA00, 0.32), color(0xEAAA00, 0.0)] as CFArray,
                      locations: [0, 1])!
ctx.drawRadialGradient(glow, startCenter: CGPoint(x: 512, y: 470), startRadius: 0,
                       endCenter: CGPoint(x: 512, y: 470), endRadius: 560, options: [])

// Thin gold arc accent sweeping the lower-left
ctx.saveGState()
ctx.setStrokeColor(color(0xEAAA00, 0.55))
ctx.setLineWidth(14)
ctx.setLineCap(.round)
ctx.addArc(center: CGPoint(x: 512, y: 512), radius: 400,
           startAngle: .pi * 1.15, endAngle: .pi * 1.85, clockwise: false)
ctx.strokePath()
ctx.restoreGState()

// The letter A, drawn as a clipping mask filled with a gold gradient
let font = NSFont(name: "AvenirNext-Heavy", size: 700) ?? NSFont.boldSystemFont(ofSize: 700)
let attr = NSAttributedString(string: "A", attributes: [.font: font])
let line = CTLineCreateWithAttributedString(attr)
let bounds = CTLineGetImageBounds(line, ctx)

ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -14), blur: 40,
              color: color(0x000000, 0.55))
ctx.textPosition = CGPoint(x: (CGFloat(size) - bounds.width) / 2 - bounds.minX,
                           y: (CGFloat(size) - bounds.height) / 2 - bounds.minY)
// Draw once for the shadow
CTLineDraw(line, ctx)
ctx.restoreGState()

// Now clip to the glyph and pour the gold gradient through it
ctx.saveGState()
ctx.textPosition = CGPoint(x: (CGFloat(size) - bounds.width) / 2 - bounds.minX,
                           y: (CGFloat(size) - bounds.height) / 2 - bounds.minY)
ctx.setTextDrawingMode(.clip)
CTLineDraw(line, ctx)
let gold = CGGradient(colorsSpace: cs,
                      colors: [color(0xFFD75E), color(0xEAAA00), color(0xC68A00)] as CFArray,
                      locations: [0, 0.55, 1])!
ctx.drawLinearGradient(gold, start: CGPoint(x: 512, y: 850),
                       end: CGPoint(x: 512, y: 170), options: [])
ctx.restoreGState()

let image = ctx.makeImage()!
let rep = NSBitmapImageRep(cgImage: image)
let png = rep.representation(using: .png, properties: [:])!
try! png.write(to: URL(fileURLWithPath: "/tmp/icon1024.png"))
print("written")
