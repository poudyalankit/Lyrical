// Run from the repository root with swift Scripts/GenerateIcon.swift.
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

let size = 1024
let rgb = CGColorSpace(name: CGColorSpace.sRGB)!
let canvas = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8,
                       bytesPerRow: 0, space: rgb, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
canvas.translateBy(x: 0, y: 1024)
canvas.scaleBy(x: 1, y: -1)

func color(_ hex: Int, alpha: CGFloat = 1) -> CGColor {
    let channels = [16, 8, 0].map { CGFloat((hex >> $0) & 255) / 255 }
    return CGColor(colorSpace: rgb, components: channels + [alpha])!
}

let background = CGGradient(colorsSpace: rgb, colors: [
    color(0xFF754E), color(0xFF246B), color(0xB12AED), color(0x4D25CB)
] as CFArray, locations: [0, 0.33, 0.72, 1])!
canvas.drawLinearGradient(background, start: CGPoint(x: 195, y: 0),
                          end: CGPoint(x: 825, y: 1024), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])

// The flag of the eighth note doubles as the play button.
let mark = CGMutablePath()
mark.move(to: CGPoint(x: 426, y: 615))
mark.addLine(to: CGPoint(x: 426, y: 234))
mark.addCurve(to: CGPoint(x: 528, y: 175), control1: CGPoint(x: 426, y: 179), control2: CGPoint(x: 480, y: 147))
mark.addLine(to: CGPoint(x: 804, y: 334))
mark.addCurve(to: CGPoint(x: 804, y: 452), control1: CGPoint(x: 851, y: 361), control2: CGPoint(x: 851, y: 425))
mark.addLine(to: CGPoint(x: 532, y: 608))
mark.addLine(to: CGPoint(x: 532, y: 696))
mark.addCurve(to: CGPoint(x: 319, y: 864), control1: CGPoint(x: 532, y: 801), control2: CGPoint(x: 441, y: 861))
mark.addCurve(to: CGPoint(x: 181, y: 750), control1: CGPoint(x: 232, y: 868), control2: CGPoint(x: 181, y: 821))
mark.addCurve(to: CGPoint(x: 313, y: 642), control1: CGPoint(x: 181, y: 687), control2: CGPoint(x: 242, y: 656))
mark.closeSubpath()
for (x, height) in [(171, 106), (265, 241)] {
    mark.addRoundedRect(in: CGRect(x: x, y: 394 - height / 2, width: 66, height: height),
                        cornerWidth: 33, cornerHeight: 33)
}
canvas.setShadow(offset: CGSize(width: 0, height: -14), blur: 36, color: color(0x570038, alpha: 0.23))
canvas.addPath(mark)
canvas.setFillColor(color(0xFFFFFF))
canvas.fillPath()
let url = URL(fileURLWithPath: "Lyrical/Assets.xcassets/AppIcon.appiconset/AppIcon.png")
let output = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil)!
CGImageDestinationAddImage(output, canvas.makeImage()!, nil)
precondition(CGImageDestinationFinalize(output))
