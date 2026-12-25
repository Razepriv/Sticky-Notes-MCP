/// Makes the pictures of the landing page with the app's own drawing code. Run it with `scripts/site/make.sh`.
import AppKit
import SwiftUI
import UniformTypeIdentifiers

func save(_ image: CGImage, _ name: String, quality: Double = 0.72) {
    let url = URL(filePath: CommandLine.arguments[1]).appending(path: name)
    let type: UTType = name.hasSuffix(".avif") ? UTType("public.avif")! : .png
    guard let file = CGImageDestinationCreateWithURL(url as CFURL, type.identifier as CFString, 1, nil) else { fatalError("Can't write \(name)") }
    CGImageDestinationAddImage(file, image, [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary)
    guard CGImageDestinationFinalize(file) else { fatalError("Can't write \(name)") }
}

func canvas(_ width: Int, _ height: Int, _ draw: (CGContext) -> Void) -> CGImage {
    let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    draw(context)
    return context.makeImage()!
}

MainActor.assumeIsolated {
    guard let renderer = PaperRenderer.shared else { fatalError("This Mac can't draw the paper.") }
    // The monitor was drawn as a PNG by monitor.swift.
    if CommandLine.arguments.count > 2, let monitor = NSBitmapImageRep(data: try! Data(contentsOf: URL(filePath: CommandLine.arguments[2])))?.cgImage {
        save(monitor, "monitor.avif", quality: 0.62)
    }
    for preset in Preset.allCases {
        let look = preset.applied(to: Look())
        // Paper without its corner: 252 by 640 points, and the curled corner by itself.
        var sheet = Sheet(look)
        (sheet.hasPad, sheet.scale) = (0, 2)
        (sheet.view, sheet.size) = (SIMD2(252, 640), SIMD2(252, 640))
        save(renderer.picture(of: sheet)!, "paper-\(preset.rawValue).avif", quality: 0.88)
        sheet.tip = SIMD2(26, 26)
        (sheet.view, sheet.origin) = (SIMD2(48, 48), SIMD2(-204, -592))
        save(renderer.picture(of: sheet)!, "corner-\(preset.rawValue).png")
        // The pin, with the shadow it casts, on paper that is cut away again below it.
        var pinned = Sheet(look)
        (pinned.hasPad, pinned.hasPin, pinned.scale) = (0, 1, 3)
        (pinned.view, pinned.size, pinned.origin) = (SIMD2(60, 60), SIMD2(252, 640), SIMD2(-96, 0))
        save(renderer.picture(of: pinned)!, "pin-\(preset.rawValue).avif", quality: 0.88)
        // A strip that is crumpled into a ball, in ten steps, side by side.
        let frames = (0..<10).map { step -> CGImage in
            var ball = Ball(look)
            (ball.view, ball.center) = (SIMD2(280, 130), SIMD2(140, 65))
            (ball.size, ball.sheet, ball.place) = (SIMD2(252, 62), SIMD2(252, 640), SIMD2(0, 60))
            (ball.crumple, ball.seed, ball.spin, ball.radius) = (Float(step) / 9, 4, Float(step) * 0.05, 19)
            return renderer.picture(of: ball, scale: 2)!
        }
        save(canvas(560, 2_600) { context in
            for (step, frame) in frames.enumerated() { context.draw(frame, in: CGRect(x: 0, y: 2_600 - 260 * (step + 1), width: 560, height: 260)) }
        }, "ball-\(preset.rawValue).avif", quality: 0.6)
    }
    // For browsers that cannot draw the creature themselves
    for creature in Creature.allCases where creature != .none {
        for (name, outfit) in [("", Outfit.none), ("-glasses", .glasses)] {
            var plush = Plush()
            (plush.fur, plush.kind, plush.outfit) = (creature.fur.vector, creature.number, outfit.number)
            plush.cloth = Look().pin.vector
            (plush.view, plush.feet, plush.scale) = (SIMD2(112, 104), SIMD2(54, 78), 4)
            (plush.left, plush.right) = (SIMD2(-12.5, 10), SIMD2(12.5, 10))
            (plush.lie, plush.perk) = (1, 0.6)
            save(renderer.picture(of: plush)!, "\(creature.rawValue)\(name).avif", quality: 0.7)
        }
    }
    let star = ImageRenderer(content: FoilStar().frame(width: 120, height: 120))
    star.scale = 3
    save(star.cgImage!, "star.avif", quality: 0.75)
}
