import AppKit

func color(_ value: UInt32, _ a: CGFloat = 1) -> CGColor {
    CGColor(red: CGFloat((value >> 16) & 255) / 255, green: CGFloat((value >> 8) & 255) / 255,
            blue: CGFloat(value & 255) / 255, alpha: a)
}

let canvas = 1024
let space = CGColorSpace(name: CGColorSpace.sRGB)!
let ctx = CGContext(data: nil, width: canvas, height: canvas, bitsPerComponent: 8, bytesPerRow: 0,
                    space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!

func halo(_ point: CGPoint, _ x: CGFloat, _ y: CGFloat, _ stops: [CGColor]) {
    let paint = CGGradient(colorsSpace: space, colors: stops as CFArray, locations: nil)!
    ctx.saveGState()
    ctx.translateBy(x: point.x, y: point.y)
    ctx.scaleBy(x: x, y: y)
    ctx.drawRadialGradient(paint, startCenter: .zero, startRadius: 0, endCenter: .zero, endRadius: 1, options: [])
    ctx.restoreGState()
}

func dot(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat, _ ink: CGColor) {
    ctx.setFillColor(ink)
    ctx.fillEllipse(in: CGRect(x: x - r, y: y - r, width: 2 * r, height: 2 * r))
}

var seed: UInt64 = 78489
func random() -> CGFloat {
    seed = seed &* 2862933555777941757 &+ 3037000493
    return CGFloat((seed >> 32) & 0xFFFFFF) / 16777216
}

let plate = CGRect(x: 62, y: 70, width: 900, height: 900)
let outline = CGPath(roundedRect: plate, cornerWidth: 203, cornerHeight: 203, transform: nil)
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -20), blur: 31, color: color(0x110b24, 0.34))
ctx.setFillColor(color(0x100b23)); ctx.addPath(outline); ctx.fillPath()
ctx.restoreGState()

ctx.saveGState()
ctx.addPath(outline); ctx.clip()
let base = CGGradient(colorsSpace: space, colors: [color(0x251943), color(0x17112d), color(0x09091b)] as CFArray, locations: nil)!
ctx.drawLinearGradient(base, start: CGPoint(x: 240, y: 1010), end: CGPoint(x: 780, y: 108),
                       options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
halo(CGPoint(x: 512, y: 473), 500, 460, [color(0x7759a3, 0.60), color(0x512d79, 0.18), color(0x452d75, 0)])
halo(CGPoint(x: 512, y: 267), 287, 86, [color(0xa17acb, 0.54), color(0x7f64af, 0.12), color(0x623d90, 0)])

for _ in 0..<127 {
    dot(84 + random() * 856, 100 + random() * 846, 0.9 + random() * 2.1, color(0xe8d7ff, 0.18 + random() * 0.40))
}
for _ in 0..<200 {
    let a = random() * 2 * .pi, r = sqrt(random())
    dot(512 + cos(a) * r * 286, 254 + sin(a) * r * 76, 0.8 + random() * 2.3, color(0xc6adff, 0.27 + random() * 0.48))
}

func orbit(_ t: CGFloat) -> CGPoint {
    let radius = 243 * pow(1 - t, 1.10) + 5
    let phase = t * .pi * 9.05 - 0.53
    return CGPoint(x: 512 + radius * cos(phase), y: 270 + t * 490 - radius * 0.19 * sin(phase))
}

for _ in 0..<1380 {
    let t = pow(random(), 1.4)
    let radius = 242 * pow(1 - t, 1.13)
    let phase = random() * 2 * .pi
    let scale = sqrt(random())
    let x = 512 + scale * radius * cos(phase)
    let y = 270 + t * 487 - scale * radius * sin(phase) * 0.20
    dot(x, y, 0.9 + random() * 2.3, color(random() > 0.24 ? 0xcfb6ff : 0xf9e4bd, 0.34 + random() * 0.52))
}

let bright = CGMutablePath(), dim = CGMutablePath()
var previous = orbit(0)
for i in 1...375 {
    let t = CGFloat(i) / 375
    let point = orbit(t)
    let ribbon = sin(t * .pi * 9.05 - 0.53) > 0 ? bright : dim
    ribbon.move(to: previous); ribbon.addLine(to: point)
    previous = point
}
ctx.setLineCap(.round)
for (path, main) in [(dim, false), (bright, true)] {
    for (width, opacity) in [(36.0, 0.045), (22.0, 0.10), (11.0, 0.32), (4.8, 0.88)] {
        ctx.setLineWidth(width)
        ctx.setStrokeColor(color(0xf3dcff, opacity * (main ? 1 : 0.48)))
        ctx.addPath(path); ctx.strokePath()
    }
}
for (i, t) in [0.06, 0.115, 0.18, 0.26, 0.325, 0.39, 0.475, 0.55, 0.62, 0.71, 0.775, 0.862].enumerated() {
    let p = orbit(t), r = CGFloat(i % 3 == 0 ? 11 : 8)
    halo(p, r * 3.1, r * 3.1, [color(0xffd388, 0.58), color(0xd8914b, 0)])
    dot(p.x, p.y, r, color(0xf8c778))
    dot(p.x - r * 0.24, p.y + r * 0.24, r * 0.43, color(0xfff0c8))
}

let starCenter = CGPoint(x: 512, y: 789)
halo(starCenter, 138, 132, [color(0xffe7ff, 0.78), color(0xc9a1ff, 0.27), color(0xa26cf5, 0)])
halo(starCenter, 150, 8, [color(0xfff0ff, 0.77), color(0xcb9fff, 0)])
halo(starCenter, 7, 124, [color(0xfff0ff, 0.71), color(0xcb9fff, 0)])
for i in 0..<10 {
    let angle = CGFloat(i) * .pi / 5 + .pi / 2
    let r: CGFloat = i.isMultiple(of: 2) ? 68 : 28
    let p = CGPoint(x: starCenter.x + r * cos(angle), y: starCenter.y + r * sin(angle))
    if i == 0 { ctx.move(to: p) } else { ctx.addLine(to: p) }
}
ctx.closePath()
ctx.setFillColor(color(0xfff4fe)); ctx.fillPath()
ctx.restoreGState()

ctx.addPath(CGPath(roundedRect: plate.insetBy(dx: 2, dy: 2), cornerWidth: 202, cornerHeight: 202, transform: nil))
ctx.setLineWidth(3.5); ctx.setStrokeColor(color(0xa78cdd, 0.44)); ctx.strokePath()

let image = NSBitmapImageRep(cgImage: ctx.makeImage()!)
try image.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
