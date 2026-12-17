// Draws the app icon and writes it as a 1024 px PNG. Usage: swift scripts/make-icon.swift <out.png>
// scripts/make-icon.sh turns that into Resources/AppIcon.icns.
import AppKit

let size = 1024
let space = CGColorSpaceCreateDeviceRGB()
let ctx = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
                    space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!

func rgb(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> CGColor {
    CGColor(colorSpace: space, components: [r, g, b, a])!
}
let blue = rgb(0.22, 0.60, 1.00)
let violet = rgb(0.46, 0.27, 0.94)

func fillGradient(in path: CGPath, from: CGPoint, to: CGPoint) {
    ctx.saveGState()
    ctx.addPath(path)
    ctx.clip()
    let gradient = CGGradient(colorsSpace: space, colors: [blue, violet] as CFArray, locations: [0, 1])!
    ctx.drawLinearGradient(gradient, start: from, end: to, options: [])
    ctx.restoreGState()
}

// Background tile, on the standard macOS grid: 824 px inside a 1024 px canvas.
let tile = CGRect(x: 100, y: 100, width: 824, height: 824)
let tilePath = CGPath(roundedRect: tile, cornerWidth: 186, cornerHeight: 186, transform: nil)
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -12), blur: 24, color: rgb(0, 0, 0, 0.30))
ctx.addPath(tilePath)
ctx.setFillColor(violet)
ctx.fillPath()
ctx.restoreGState()
fillGradient(in: tilePath, from: CGPoint(x: 220, y: 924), to: CGPoint(x: 804, y: 100))

// Three cards fanned from a point below them: the one in front is the app you are flicking to.
ctx.saveGState()
ctx.addPath(tilePath)
ctx.clip()
let pivot = CGPoint(x: 556, y: 162)
let card = CGRect(x: -150, y: 190, width: 300, height: 390)
func drawCard(angle: CGFloat, alpha: CGFloat, shadow: Bool, front: Bool = false) {
    ctx.saveGState()
    ctx.translateBy(x: pivot.x, y: pivot.y)
    ctx.rotate(by: angle * .pi / 180)
    let path = CGPath(roundedRect: card, cornerWidth: 62, cornerHeight: 62, transform: nil)
    if shadow { ctx.setShadow(offset: CGSize(width: 0, height: -14), blur: 40, color: rgb(0.10, 0.05, 0.35, 0.45)) }
    ctx.addPath(path)
    ctx.setFillColor(rgb(1, 1, 1, alpha))
    ctx.fillPath()
    ctx.setShadow(offset: .zero, blur: 0, color: nil)
    if front {
        let app = CGRect(x: -80, y: 370, width: 160, height: 160)
        let appPath = CGPath(roundedRect: app, cornerWidth: 42, cornerHeight: 42, transform: nil)
        fillGradient(in: appPath, from: CGPoint(x: -80, y: 530), to: CGPoint(x: 80, y: 370))
        ctx.addPath(CGPath(roundedRect: CGRect(x: -80, y: 296, width: 160, height: 30),
                           cornerWidth: 15, cornerHeight: 15, transform: nil))
        ctx.setFillColor(rgb(0.46, 0.27, 0.94, 0.28))
        ctx.fillPath()
        ctx.addPath(CGPath(roundedRect: CGRect(x: -80, y: 244, width: 100, height: 30),
                           cornerWidth: 15, cornerHeight: 15, transform: nil))
        ctx.fillPath()
    }
    ctx.restoreGState()
}
drawCard(angle: 30, alpha: 0.30, shadow: false)
drawCard(angle: 8, alpha: 0.55, shadow: false)
drawCard(angle: -16, alpha: 1.0, shadow: true, front: true)
ctx.restoreGState()

let rep = NSBitmapImageRep(cgImage: ctx.makeImage()!)
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
