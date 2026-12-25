// Draws the app's icon, a yellow ruled note held by a red pin, and writes it as an .icns file.
// Run it from the repository after changing the drawing:
//   swift scripts/make-icon.swift Resources/AppIcon.icns
// With a second path it also saves the largest size as a PNG, to look at.
import AppKit
import SwiftUI

let space = CGColorSpace(name: CGColorSpace.sRGB)!

func color(_ hex: Int, _ alpha: Double = 1) -> CGColor {
    CGColor(colorSpace: space, components: [Double(hex >> 16 & 0xFF) / 255, Double(hex >> 8 & 0xFF) / 255, Double(hex & 0xFF) / 255, alpha])!
}

/// Everything is laid out on a canvas of 1024 by 1024 with y going up, whatever the size in pixels.
struct Drawing {
    let context: CGContext
    let pixels: Int
    var scale: Double { Double(pixels) / 1024 }
    /// The smallest icon keeps only what can still be seen, and draws it thicker.
    var isSmall: Bool { pixels <= 64 }

    init(pixels: Int) {
        self.pixels = pixels
        context = CGContext(data: nil, width: pixels, height: pixels, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.scaleBy(x: scale, y: scale)
        context.interpolationQuality = .high
    }

    /// Keeps clips, shadows and transforms to the drawing inside.
    func group(_ draw: () -> Void) {
        context.saveGState()
        draw()
        context.restoreGState()
    }

    /// Shadows ignore the scale of the canvas, so it is applied here.
    func shadow(_ x: Double, _ y: Double, blur: Double, _ alpha: Double) {
        context.setShadow(offset: CGSize(width: x * scale, height: y * scale), blur: blur * scale, color: color(0x0A0E2A, alpha))
    }

    func fill(_ path: CGPath, _ fill: CGColor) {
        context.addPath(path)
        context.setFillColor(fill)
        context.fillPath()
    }

    func fill(_ path: CGPath, from start: CGPoint, to end: CGPoint, _ stops: [(Double, CGColor)]) {
        group {
            context.addPath(path)
            context.clip()
            context.drawLinearGradient(gradient(stops), start: start, end: end, options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        }
    }

    func gradient(_ stops: [(Double, CGColor)]) -> CGGradient {
        CGGradient(colorsSpace: space, colors: stops.map(\.1) as CFArray, locations: stops.map { CGFloat($0.0) })!
    }

    func stroke(_ path: CGPath, _ stroke: CGColor, width: Double) {
        context.addPath(path)
        context.setStrokeColor(stroke)
        context.setLineWidth(width)
        context.setLineCap(.round)
        context.setLineJoin(.round)
        context.strokePath()
    }

    // MARK: The parts

    /// The rounded square that macOS expects, so that it does not put the icon on a plate of its own.
    func tile() {
        let frame = CGRect(x: 100, y: 100, width: 824, height: 824)
        let shape = RoundedRectangle(cornerRadius: 185.4, style: .continuous).path(in: frame).cgPath
        group {
            shadow(0, -10, blur: 22, 0.32)
            fill(shape, color(0x2B3685))
        }
        fill(shape, from: CGPoint(x: 512, y: 924), to: CGPoint(x: 512, y: 100), [(0, color(0x5C6BC9)), (1, color(0x222B72))])
        group {
            context.addPath(shape)
            context.clip()
            context.drawRadialGradient(gradient([(0, color(0xFFFFFF, 0.20)), (1, color(0xFFFFFF, 0))]), startCenter: CGPoint(x: 380, y: 860),
                                       startRadius: 0, endCenter: CGPoint(x: 380, y: 860), endRadius: 620, options: [])
            stroke(shape, color(0xFFFFFF, 0.22), width: 6)
        }
    }

    func note() {
        let sheet = CGRect(x: -296, y: -312, width: 592, height: 604)
        let fold = 128.0
        let (right, bottom) = (sheet.maxX, sheet.minY)

        // The sheet, without the corner that has turned up.
        let paper = CGMutablePath()
        paper.move(to: CGPoint(x: sheet.minX, y: sheet.maxY))
        paper.addLine(to: CGPoint(x: right, y: sheet.maxY))
        paper.addLine(to: CGPoint(x: right, y: bottom + fold))
        paper.addQuadCurve(to: CGPoint(x: right - fold, y: bottom), control: CGPoint(x: right - fold * 0.42, y: bottom + fold * 0.42))
        paper.addLine(to: CGPoint(x: sheet.minX, y: bottom))
        paper.closeSubpath()

        group {
            shadow(10, -26, blur: 46, 0.55)
            fill(paper, color(0xFEED87))
        }
        fill(paper, from: CGPoint(x: -120, y: sheet.maxY), to: CGPoint(x: 160, y: bottom), [(0, color(0xFFF4A6)), (0.55, color(0xFEE978)), (1, color(0xF7D754))])

        group {
            context.addPath(paper)
            context.clip()
            lines(sheet)
        }
        if !isSmall { writing() }
        corner(x: right, y: bottom, fold)
    }

    private func lines(_ sheet: CGRect) {
        func line(_ from: CGPoint, _ to: CGPoint, _ tint: CGColor, _ width: Double) {
            let path = CGMutablePath()
            path.move(to: from)
            path.addLine(to: to)
            stroke(path, tint, width: width)
        }
        for y in stride(from: 122.0, through: -278, by: -100) {
            line(CGPoint(x: sheet.minX, y: y), CGPoint(x: sheet.maxX, y: y), color(0x5B86C4, 0.75), isSmall ? 16 : 8)
        }
        let margins: [Double] = isSmall ? [-172] : [-180, -164]
        for x in margins {
            line(CGPoint(x: x, y: sheet.minY), CGPoint(x: x, y: sheet.maxY), color(0xE0524F, 0.8), isSmall ? 14 : 6)
        }
    }

    /// Two items: one is done and crossed out, the other is still waiting.
    private func writing() {
        let ink = color(0x26307A)
        func curve(_ points: [(Double, Double)]) -> CGPath {
            let path = CGMutablePath()
            path.move(to: CGPoint(x: points[0].0, y: points[0].1))
            for at in stride(from: 1, to: points.count - 1, by: 2) {
                path.addQuadCurve(to: CGPoint(x: points[at + 1].0, y: points[at + 1].1), control: CGPoint(x: points[at].0, y: points[at].1))
            }
            return path
        }
        /// A word nobody can read: a row of loops that gets smaller towards its end.
        func scribble(from start: Double, to end: Double, y: Double, _ tint: CGColor) {
            let path = CGMutablePath()
            path.move(to: CGPoint(x: start, y: y + 8))
            let count = Int((end - start) / 30)
            for step in 0..<count {
                let x = start + Double(step) * 30
                let height = [44.0, 26, 30, 50, 24, 28, 40, 24][step % 8]
                path.addCurve(to: CGPoint(x: x + 30, y: y + 8), control1: CGPoint(x: x + 12, y: y + height), control2: CGPoint(x: x + 24, y: y + height - 6))
            }
            stroke(path, tint, width: 13)
        }
        func box(y: Double) {
            let path = CGMutablePath()
            path.addLines(between: [(-270, 0), (-266, 68), (-198, 70), (-201, -2)].map { CGPoint(x: $0.0, y: y + $0.1) })
            path.closeSubpath()
            stroke(path, ink, width: 11)
        }
        box(y: 36)
        stroke(curve([(-252, 82), (-242, 70), (-233, 56), (-212, 112), (-166, 142)]), ink, width: 16)
        scribble(from: -126, to: 174, y: 30, color(0x26307A, 0.5))
        stroke(curve([(-142, 54), (30, 42), (200, 58)]), ink, width: 14)
        box(y: -164)
        scribble(from: -126, to: 114, y: -170, ink)
    }

    /// The back of the paper, seen where the corner has turned up.
    private func corner(x: Double, y: Double, _ fold: Double) {
        let tip = CGPoint(x: x - fold * 0.86, y: y + fold * 0.86)
        let flap = CGMutablePath()
        flap.move(to: CGPoint(x: x, y: y + fold))
        flap.addQuadCurve(to: tip, control: CGPoint(x: x - fold * 0.44, y: y + fold * 0.80))
        flap.addQuadCurve(to: CGPoint(x: x - fold, y: y), control: CGPoint(x: x - fold * 0.80, y: y + fold * 0.44))
        flap.addQuadCurve(to: CGPoint(x: x, y: y + fold), control: CGPoint(x: x - fold * 0.42, y: y + fold * 0.42))
        group {
            shadow(-8, 8, blur: 22, 0.38)
            fill(flap, color(0xF3D45C))
        }
        fill(flap, from: tip, to: CGPoint(x: x - fold * 0.42, y: y + fold * 0.42),
             [(0, color(0xFFF7C4)), (0.45, color(0xF8E07A)), (1, color(0xCFA732))])
    }

    /// Seen from above and a little from the front, so the head covers most of the collar.
    func pin(at center: CGPoint, size: Double) {
        func ellipse(_ x: Double, _ y: Double, _ width: Double, _ height: Double) -> CGPath {
            CGPath(ellipseIn: CGRect(x: x - width / 2, y: y - height / 2, width: width, height: height), transform: nil)
        }
        group {
            context.translateBy(x: center.x, y: center.y)
            context.scaleBy(x: size, y: size)
            context.rotate(by: -0.16)
            // The shadow falls away from the light, down and to the right.
            group {
                shadow(34, -40, blur: 34, 0.6)
                fill(ellipse(0, -34, 150, 118), color(0xA30B0B))
            }
            let side = [(0.0, color(0xF0443C)), (0.35, color(0xD31513)), (1, color(0x7E0607))]
            // The collar, the neck and the head, from the paper up.
            fill(ellipse(0, -38, 156, 122), color(0x7E0607))
            fill(ellipse(0, -28, 156, 122), from: CGPoint(x: -78, y: 20), to: CGPoint(x: 78, y: -70), side)
            let neck = CGMutablePath()
            neck.move(to: CGPoint(x: -46, y: -30))
            neck.addQuadCurve(to: CGPoint(x: 46, y: -30), control: CGPoint(x: 0, y: -66))
            neck.addLine(to: CGPoint(x: 62, y: 46))
            neck.addLine(to: CGPoint(x: -62, y: 46))
            neck.closeSubpath()
            fill(neck, from: CGPoint(x: -52, y: 0), to: CGPoint(x: 56, y: 0), [(0, color(0xC81513)), (0.3, color(0xE5302A)), (1, color(0x6A0405))])
            fill(ellipse(0, 40, 184, 146), color(0x86080A))
            fill(ellipse(0, 54, 184, 146), from: CGPoint(x: -70, y: 120), to: CGPoint(x: 70, y: -10),
                 [(0, color(0xFF6A5C)), (0.45, color(0xE3211D)), (1, color(0xB40D0E))])
            fill(ellipse(0, 57, 138, 104), from: CGPoint(x: -50, y: 104), to: CGPoint(x: 50, y: 8), [(0, color(0xD91C19)), (1, color(0xF2483F))])
            group {
                context.translateBy(x: -34, y: 86)
                context.rotate(by: 0.5)
                fill(ellipse(0, 0, 62, 28), color(0xFFFFFF, 0.72))
            }
        }
    }

    func image() -> CGImage {
        tile()
        group {
            context.translateBy(x: 512, y: 500)
            context.rotate(by: 0.07)
            if isSmall { context.scaleBy(x: 1.08, y: 1.08) }
            note()
        }
        let size = isSmall ? 1.3 : 1.05
        // The top of its head stays inside the tile.
        pin(at: CGPoint(x: 495, y: min(742, 886 - 130 * size)), size: size)
        return context.makeImage()!
    }
}

func write(_ image: CGImage, to file: URL) throws {
    try NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])!.write(to: file)
}

guard CommandLine.arguments.count >= 2 else {
    FileHandle.standardError.write(Data("Usage: swift scripts/make-icon.swift <file.icns> [preview.png]\n".utf8))
    exit(2)
}
let set = FileManager.default.temporaryDirectory.appending(path: "sticky-notes-\(UUID().uuidString).iconset")
try FileManager.default.createDirectory(at: set, withIntermediateDirectories: true)
// Nothing of 32 pixels or less: macOS 27 puts those on a grey plate whatever their shape, but not a larger one it shrinks.
for points in [32, 128, 256, 512] {
    if points > 32 { try write(Drawing(pixels: points).image(), to: set.appending(path: "icon_\(points)x\(points).png")) }
    try write(Drawing(pixels: points * 2).image(), to: set.appending(path: "icon_\(points)x\(points)@2x.png"))
}
let convert = Process()
convert.executableURL = URL(filePath: "/usr/bin/iconutil")
convert.arguments = ["--convert", "icns", "--output", CommandLine.arguments[1], set.path]
try convert.run()
convert.waitUntilExit()
if CommandLine.arguments.count > 2 {
    try write(Drawing(pixels: 1024).image(), to: URL(filePath: CommandLine.arguments[2]))
}
try? FileManager.default.removeItem(at: set)
exit(convert.terminationStatus)
