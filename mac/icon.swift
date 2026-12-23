// icon.swift <sortie.png> [image carrée] : icône macOS 1024x1024 (carré arrondi de 824, marge et ombre standard).
// Sans image : une lame claire sur fond rouge sombre, dessinée ici. Avec une image : agrandie et recadrée dans le carré arrondi.
import AppKit
import CoreImage
let a = CommandLine.arguments
let side = 824.0, rgb = CGColorSpace(name: CGColorSpace.sRGB)!
let c = CGContext(data: nil, width: 1024, height: 1024, bitsPerComponent: 8, bytesPerRow: 0, space: rgb,
                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
let box = CGRect(x: 100, y: 100, width: side, height: side)
let shape = CGPath(roundedRect: box, cornerWidth: 185, cornerHeight: 185, transform: nil)
c.saveGState()
c.setShadow(offset: CGSize(width: 0, height: -10), blur: 20, color: CGColor(gray: 0, alpha: 0.35))
c.addPath(shape); c.setFillColor(CGColor(gray: 0, alpha: 1)); c.fillPath()
c.restoreGState()
c.addPath(shape); c.clip()
if a.count > 2 {
    let input = CIImage(contentsOf: URL(fileURLWithPath: a[2]))!
    let big = input.clampedToExtent()
        .applyingFilter("CINoiseReduction", parameters: ["inputNoiseLevel": 0.01, "inputSharpness": 0.3])
        .applyingFilter("CILanczosScaleTransform", parameters: ["inputScale": side / input.extent.width, "inputAspectRatio": 1.0])
        .applyingFilter("CIUnsharpMask", parameters: ["inputRadius": 5.0, "inputIntensity": 0.35])
        .cropped(to: CGRect(x: 0, y: 0, width: side, height: side))
    c.draw(CIContext().createCGImage(big, from: big.extent)!, in: box)
} else {
    func gradient(_ colors: [[CGFloat]], _ from: CGPoint, _ to: CGPoint) {
        let g = CGGradient(colorsSpace: rgb, colors: colors.map { CGColor(colorSpace: rgb, components: $0 + [1])! } as CFArray, locations: nil)!
        c.drawLinearGradient(g, start: from, end: to, options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
    }
    gradient([[0.55, 0.05, 0.09], [0.10, 0.01, 0.03]], CGPoint(x: 512, y: 924), CGPoint(x: 512, y: 100))
    c.translateBy(x: 512, y: 512); c.rotate(by: -.pi / 4)
    func poly(_ p: [(Double, Double)]) { c.beginPath(); c.addLines(between: p.map { CGPoint(x: $0.0, y: $0.1) }); c.closePath() }
    for (sign, light) in [(-1.0, [[0.97, 0.97, 1.0], [0.72, 0.75, 0.82]]), (1.0, [[0.66, 0.69, 0.77], [0.42, 0.45, 0.54]])] as [(Double, [[CGFloat]])] {
        c.saveGState(); poly([(0, 400), (sign * 38, 310), (sign * 32, -150), (0, -150)]); c.clip()
        gradient(light, CGPoint(x: 0, y: 400), CGPoint(x: 0, y: -150)); c.restoreGState()
    }
    c.setFillColor(CGColor(colorSpace: rgb, components: [0.86, 0.70, 0.36, 1])!)
    poly([(-135, -120), (0, -150), (135, -120), (110, -178), (0, -196), (-110, -178)]); c.fillPath()
    c.fillEllipse(in: CGRect(x: -34, y: -392, width: 68, height: 68))
    c.setFillColor(CGColor(colorSpace: rgb, components: [0.12, 0.09, 0.11, 1])!)
    c.fill([CGRect(x: -20, y: -336, width: 40, height: 150)])
}
try! NSBitmapImageRep(cgImage: c.makeImage()!).representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: a[1]))
