import AppKit
import SwiftUI

private struct Random {
    var state: UInt64 = 21591
    mutating func next() -> CGFloat {
        state = state &* 2862933555777941757 &+ 3037000493
        return CGFloat((state >> 32) & 0xFFFFFF) / 16777216
    }
    mutating func between(_ low: CGFloat, _ high: CGFloat) -> CGFloat { low + (high - low) * next() }
}

struct TreeFrame {
    var time: CGFloat
    var angle: CGFloat
    var spread: CGFloat
}

struct PhotoPlacement {
    let slot: Int
    let point: CGPoint
    let width: CGFloat
    let tilt: CGFloat
    let depth: CGFloat

    func contains(_ location: CGPoint) -> Bool {
        let x = location.x - point.x, y = location.y - point.y
        return abs(x * cos(tilt) + y * sin(tilt)) < width * 0.55
            && abs(-x * sin(tilt) + y * cos(tilt)) < width * 0.63
    }
}

func bundledCards() -> [CGImage] {
    let palettes: [[UInt32]] = [
        [0x292454, 0xb8788b, 0x283a46, 0xd7ad79],
        [0x152d3a, 0x658e83, 0x113f42, 0xe5d7ae],
        [0x4b2532, 0xdca174, 0x4c353c, 0xfde0a1],
        [0x33316a, 0x9e88c6, 0x474677, 0xfbd9d9],
        [0x20342e, 0x9caa73, 0x385643, 0xf4de9c],
        [0x172947, 0x6b9db9, 0x244c68, 0xe9f6ef]
    ]
    return palettes.enumerated().compactMap { index, palette -> CGImage? in
        guard let ctx = bitmap(144, 144) else { return nil }
        ctx.drawLinearGradient(gradient([ink(palette[0]), ink(palette[1])]), start: CGPoint(x: 0, y: 144), end: .zero, options: [])
        let moon = CGPoint(x: CGFloat(40 + (index * 23) % 82), y: 103)
        haze(gradient([ink(palette[3], 0.57), ink(palette[3], 0)]), ctx, moon, 33, 33)
        ctx.setFillColor(ink(palette[3]))
        ctx.fillEllipse(in: CGRect(x: moon.x - 10, y: moon.y - 10, width: 20, height: 20))
        var random = Random(state: UInt64(index + 101))
        for _ in 0..<28 {
            let r = random.between(0.5, 1.3)
            ctx.setFillColor(ink(0xffecd6, random.between(0.3, 0.8)))
            ctx.fillEllipse(in: CGRect(x: random.between(0, 144), y: random.between(44, 144), width: r * 2, height: r * 2))
        }
        for row in 0..<3 {
            ctx.setFillColor(ink(palette[row == 0 ? 2 : 0], CGFloat(0.48 + Double(row) * 0.22)))
            ctx.move(to: .zero)
            for k in 0...8 {
                ctx.addLine(to: CGPoint(x: k * 18, y: (3 - row) * 15 + Int(random.between(0, CGFloat(24 - row * 5)))))
            }
            ctx.addLine(to: CGPoint(x: 144, y: 0)); ctx.closePath(); ctx.fillPath()
        }
        for k in 0..<6 {
            let x = CGFloat(10 + k * 24) + random.between(-7, 7)
            let height = random.between(15, 43)
            ctx.setFillColor(ink(palette[0]))
            for layer in 0..<3 {
                let y = CGFloat(layer) * height * 0.18
                ctx.move(to: CGPoint(x: x - height * 0.27, y: y))
                ctx.addLine(to: CGPoint(x: x, y: y + height * 0.60))
                ctx.addLine(to: CGPoint(x: x + height * 0.27, y: y))
                ctx.closePath(); ctx.fillPath()
            }
        }
        return ctx.makeImage()
    }
}

struct TreeScene {
    private struct Vector {
        let x: CGFloat, y: CGFloat, z: CGFloat
        init(_ radius: CGFloat, _ angle: CGFloat, _ y: CGFloat) {
            self.init(x: radius * cos(angle), y: y, z: radius * sin(angle))
        }
        init(x: CGFloat, y: CGFloat, z: CGFloat) { self.x = x; self.y = y; self.z = z }
    }
    private struct Body {
        let tree: Vector, cloud: Vector, seed: CGFloat, size: CGFloat, kind: Int
    }
    private struct Screen {
        let xy: CGPoint, depth: CGFloat, scale: CGFloat
    }
    private struct CameraAngle {
        let x: CGFloat, z: CGFloat, height: CGFloat, center: CGFloat, floor: CGFloat
        init(_ size: CGSize, _ angle: CGFloat) {
            x = cos(angle); z = sin(angle)
            height = min(size.height * 0.71, size.width * 0.89)
            center = size.width * 0.50
            floor = size.height * 0.81
        }
        func project(_ p: Vector) -> Screen {
            let xRotated = p.x * x - p.z * z
            let depth = p.x * z + p.z * x
            let scale = 1 / (1 - depth * 0.32)
            return Screen(xy: CGPoint(x: center + xRotated * height * scale,
                                       y: floor - (p.y - depth * 0.20) * height * scale),
                          depth: depth, scale: scale)
        }
    }

    private var dust: [Body] = []
    private var ribbon: [Body] = []
    private var ground: [Body] = []
    private var decorations: [Body] = []
    private var cards: [Body] = []
    private let sky = gradient([ink(0x060610), ink(0x0b0b1d), ink(0x05050e)])
    private let nebula = gradient([ink(0x664875, 0.32), ink(0x392452, 0.26), ink(0x1e103b, 0)])
    private let earth = gradient([ink(0x7a69b0, 0.28), ink(0x55366c, 0.16), ink(0x312b60, 0)])
    private let glow = gradient([ink(0xfff1ff, 0.68), ink(0xb795ff, 0.21), ink(0x986ae5, 0)])
    private let goldGlow = gradient([ink(0xffedc0, 0.52), ink(0xfcc275, 0.20), ink(0xfcc275, 0)])
    private let coolStar = gradient([ink(0xfaefff, 0.89), ink(0xc2a9ff, 0.35), ink(0x916ade, 0)])
    private let ornaments = [
        gradient([ink(0xffedb7), ink(0xae7c2a), ink(0x38241d)]),
        gradient([ink(0xffb9a8), ink(0xaf3741), ink(0x3c152d)]),
        gradient([ink(0xe9deff), ink(0x8878be), ink(0x251a48)])
    ]

    init() {
        var rng = Random()
        func cloud() -> Vector {
            let a = rng.between(0, 2 * .pi)
            let r = sqrt(rng.next()) * 0.86
            let y = 0.49 + (rng.next() - 0.5) * (1.36 - r * 0.31)
            return Vector(r, a, y)
        }
        func radius(at h: CGFloat) -> CGFloat { 0.37 * pow(1 - h, 1.03) + 0.008 }
        for index in 0..<4550 {
            let y = pow(rng.next(), 1.61) * 0.966 + 0.008
            let r = radius(at: y) * rng.between(0.35, 1.06)
            dust.append(Body(tree: Vector(r, rng.between(0, 2 * .pi), y), cloud: cloud(),
                             seed: rng.between(0, 2 * .pi), size: rng.between(0.00055, 0.00210), kind: index % 4))
        }
        for index in 0..<1170 {
            let t = CGFloat(index) / 1169
            let y = 0.045 + t * 0.928
            let theta = t * 12.1 * .pi
            ribbon.append(Body(tree: Vector(radius(at: y) * rng.between(0.96, 1.07), theta + rng.between(-0.058, 0.058), y + rng.between(-0.006, 0.006)),
                               cloud: cloud(), seed: rng.between(0, 6.28), size: rng.between(0.0008, 0.00248), kind: index % 4))
        }
        for index in 0..<1550 {
            let a = rng.between(0, 2 * .pi)
            let radius = sqrt(rng.between(0.025, 1)) * 0.77
            let y = rng.between(-0.022, 0.026)
            ground.append(Body(tree: Vector(radius, a, y), cloud: Vector(radius, a, y),
                               seed: rng.between(0, 6.28), size: rng.between(0.00045, 0.0023), kind: index % 4))
        }
        for index in 0..<72 {
            let y = 0.043 + pow(rng.next(), 1.49) * 0.84
            let original = Vector(radius(at: y) * rng.between(0.81, 1.11), rng.between(0, 6.28), y)
            decorations.append(Body(tree: original, cloud: cloud(), seed: rng.between(0, 6.28),
                                    size: rng.between(0.008, 0.018), kind: index % 5 == 0 ? 1 : (index % 4 == 0 ? 2 : 0)))
        }
        for index in 0..<15 {
            let angle = CGFloat(index) * 2.39996
            decorations.append(Body(tree: Vector(rng.between(0.14, 0.38), angle, rng.between(0.005, 0.058)),
                                    cloud: cloud(), seed: rng.between(0, 6.28), size: rng.between(0.014, 0.025), kind: 3 + index % 3))
        }
        for index in 0..<33 {
            let t = CGFloat(index) / 32
            let y = 0.075 + t * 0.79
            let angle = CGFloat(index) * 2.39996
            cards.append(Body(tree: Vector(radius(at: y) * 1.06 + 0.022, angle, y), cloud: cloud(),
                              seed: rng.between(0, 6.28), size: rng.between(0.047, 0.067), kind: index))
        }
    }

    private func position(_ body: Body, _ frame: TreeFrame) -> Vector {
        let s = frame.spread
        let sway = sin(frame.time * 0.66 + body.seed) * 0.038 * s
        return Vector(x: body.tree.x + (body.cloud.x - body.tree.x) * s + sway,
                      y: body.tree.y + (body.cloud.y - body.tree.y) * s + sway * 0.68,
                      z: body.tree.z + (body.cloud.z - body.tree.z) * s + sway * 0.7)
    }

    func photoPlacements(_ size: CGSize, _ frame: TreeFrame) -> [PhotoPlacement] {
        let camera = CameraAngle(size, frame.angle)
        return cards.map { card in
            let p = camera.project(position(card, frame))
            let scale = (p.depth < -0.015 ? 0.82 + 0.18 * frame.spread : 1.0)
            return PhotoPlacement(slot: card.kind, point: p.xy, width: camera.height * card.size * p.scale * scale,
                                  tilt: sin(card.seed + frame.time * 0.48 * frame.spread) * (0.17 + frame.spread * 0.20),
                                  depth: p.depth)
        }.sorted { $0.depth < $1.depth }
    }

    func draw(_ ctx: CGContext, _ size: CGSize, _ frame: TreeFrame, photos: [CGImage]) {
        let camera = CameraAngle(size, frame.angle)
        let center = CGPoint(x: camera.center, y: camera.floor - camera.height * 0.44)
        ctx.drawLinearGradient(sky, start: .zero, end: CGPoint(x: size.width * 0.82, y: size.height), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        haze(nebula, ctx, center, size.width * 0.49, size.height * 0.53)
        haze(earth, ctx, CGPoint(x: camera.center, y: camera.floor + camera.height * 0.024), camera.height * 0.78, camera.height * 0.13)
        drawDistantStars(ctx, size, frame.time)
        drawDust(ground, ctx, camera, TreeFrame(time: frame.time, angle: frame.angle, spread: 0), strength: 0.89)
        let photosOnScreen = photoPlacements(size, frame)
        let props = decorations.map { ($0, camera.project(position($0, frame))) }.sorted { $0.1.depth < $1.1.depth }

        func propsAndCards(front: Bool) {
            for (prop, p) in props where (p.depth > 0) == front {
                if prop.kind >= 3 { drawGift(ctx, p, prop, camera.height) }
                else { drawBauble(ctx, p, prop, camera.height) }
            }
            guard !photos.isEmpty else { return }
            for card in photosOnScreen where (card.depth > -0.018) == front {
                let image = photos[card.slot % photos.count]
                ctx.saveGState()
                ctx.setAlpha(front ? 1 : 0.76 + 0.20 * frame.spread)
                drawPhoto(ctx, image, card)
                ctx.restoreGState()
            }
        }

        propsAndCards(front: false)
        drawDust(dust, ctx, camera, frame, strength: 0.88)
        drawRibbon(ctx, camera, frame)
        drawDust(ribbon, ctx, camera, frame, strength: 1.31)
        propsAndCards(front: true)

        let star = camera.project(Vector(x: 0, y: 1.014, z: 0)).xy
        drawStar(ctx, star, camera.height * 0.047, frame)
    }

    private func drawRibbon(_ ctx: CGContext, _ camera: CameraAngle, _ frame: TreeFrame) {
        let brilliance = pow(1 - frame.spread, 3)
        guard brilliance > 0.015 else { return }
        let front = CGMutablePath(), back = CGMutablePath()
        var last: Screen?
        for index in 0...480 {
            let t = CGFloat(index) / 480
            let y = 0.045 + t * 0.928
            let radius = 0.37 * pow(1 - y, 1.03) + 0.008
            let p = camera.project(Vector(radius, t * 12.1 * .pi, y))
            if let last {
                let path = p.depth >= 0 ? front : back
                path.move(to: last.xy)
                path.addLine(to: p.xy)
            }
            last = p
        }
        ctx.saveGState()
        ctx.setBlendMode(.screen)
        ctx.setLineCap(.round)
        ctx.setStrokeColor(ink(0xb5a0fa, brilliance * 0.21))
        ctx.setLineWidth(max(1.0, camera.height * 0.004))
        ctx.addPath(back); ctx.strokePath()
        ctx.setStrokeColor(ink(0xc6a1f9, brilliance * 0.18))
        ctx.setLineWidth(max(2.5, camera.height * 0.011))
        ctx.addPath(front); ctx.strokePath()
        ctx.setStrokeColor(ink(0xf5e2ff, brilliance * 0.61))
        ctx.setLineWidth(max(0.8, camera.height * 0.0029))
        ctx.addPath(front); ctx.strokePath()
        ctx.restoreGState()
    }

    private func drawDistantStars(_ ctx: CGContext, _ size: CGSize, _ time: CGFloat) {
        var rng = Random(state: 18490)
        for _ in 0..<230 {
            let x = rng.next() * size.width, y = rng.next() * size.height
            let r = rng.between(0.18, 1.0)
            let alpha = 0.12 + rng.next() * 0.44
            ctx.setFillColor(ink(0xd7cfff, alpha * (0.75 + 0.25 * sin(time * 0.7 + x))))
            ctx.fillEllipse(in: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2))
        }
    }

    private func drawDust(_ particles: [Body], _ ctx: CGContext, _ camera: CameraAngle, _ frame: TreeFrame, strength: CGFloat) {
        let paths = (0..<12).map { _ in CGMutablePath() }
        ctx.saveGState()
        ctx.setBlendMode(.screen)
        for (index, dot) in particles.enumerated() {
            let p = camera.project(position(dot, frame))
            let pulse = 0.5 + 0.5 * sin(frame.time * (1.6 + dot.size * 350) + dot.seed)
            let tier = min(2, Int(pulse * 3))
            let r = max(0.31, dot.size * camera.height * p.scale * (0.72 + pulse * 0.36) * (0.92 + strength * 0.10))
            let xy = p.xy
            paths[dot.kind * 3 + tier].addEllipse(in: CGRect(x: xy.x - r, y: xy.y - r, width: r * 2, height: r * 2))
            if index.isMultiple(of: 24), pulse > 0.49 {
                let radius = r * (3.4 + pulse * 1.9)
                haze(dot.kind == 3 ? goldGlow : glow, ctx, xy, radius, radius)
                if index.isMultiple(of: 144) && r > 0.8 {
                    haze(glow, ctx, xy, radius * 1.55, r * 0.46)
                    haze(glow, ctx, xy, r * 0.46, radius * 1.55)
                }
            }
        }
        let colors: [UInt32] = [0xf9eaff, 0xbfa8ff, 0xd8deff, 0xffe3ae]
        for kind in 0..<4 {
            for tier in 0..<3 {
                ctx.setFillColor(ink(colors[kind], min(0.94, strength * (0.17 + CGFloat(tier) * 0.24))))
                ctx.addPath(paths[kind * 3 + tier]); ctx.fillPath()
            }
        }
        ctx.restoreGState()
    }

    private func drawBauble(_ ctx: CGContext, _ p: Screen, _ prop: Body, _ height: CGFloat) {
        let r = height * p.scale * prop.size
        let xy = p.xy
        ctx.saveGState()
        ctx.setFillColor(ink(0xe4bf80))
        ctx.fill(CGRect(x: xy.x - r * 0.26, y: xy.y - r * 1.18, width: r * 0.52, height: r * 0.44))
        ctx.addEllipse(in: CGRect(x: xy.x - r, y: xy.y - r, width: 2 * r, height: 2 * r)); ctx.clip()
        ctx.drawRadialGradient(ornaments[prop.kind], startCenter: CGPoint(x: xy.x - r * 0.39, y: xy.y - r * 0.50), startRadius: 0,
                               endCenter: xy, endRadius: r * 1.03, options: .drawsAfterEndLocation)
        ctx.restoreGState()
    }

    private func drawGift(_ ctx: CGContext, _ p: Screen, _ prop: Body, _ height: CGFloat) {
        let r = height * p.scale * prop.size
        let xy = p.xy
        let colors: [[UInt32]] = [[0x472638, 0xa85256], [0x1d4a49, 0x438680], [0x745024, 0xc39147]]
        let tone = colors[prop.kind - 3]
        ctx.saveGState()
        ctx.translateBy(x: xy.x, y: xy.y)
        ctx.rotate(by: sin(prop.seed) * 0.18)
        ctx.setFillColor(ink(tone[0]))
        ctx.fill(CGRect(x: -r * 1.17, y: -r * 0.62, width: r * 2.34, height: r * 1.32))
        ctx.setFillColor(ink(tone[1]))
        ctx.fill(CGRect(x: -r * 1.26, y: -r * 0.74, width: r * 2.52, height: r * 0.47))
        ctx.setFillColor(ink(0xe8bb6d))
        ctx.fill(CGRect(x: -r * 0.15, y: -r * 0.74, width: r * 0.30, height: r * 1.44))
        ctx.fill(CGRect(x: -r * 1.26, y: -r * 0.31, width: r * 2.52, height: r * 0.15))
        ctx.setStrokeColor(ink(0xf3ca82))
        ctx.setLineWidth(max(0.6, r * 0.075))
        let bowCenter = CGPoint(x: 0, y: -r * 0.75)
        for sign in [-1.0, 1.0] {
            ctx.move(to: bowCenter)
            ctx.addCurve(to: bowCenter, control1: CGPoint(x: sign * r * 1.32, y: -r * 1.96),
                         control2: CGPoint(x: sign * r * 1.20, y: -r * 0.72))
            ctx.strokePath()
        }
        ctx.restoreGState()
    }

    private func drawPhoto(_ ctx: CGContext, _ image: CGImage, _ card: PhotoPlacement) {
        let w = card.width, h = w * 1.17
        ctx.saveGState()
        ctx.translateBy(x: card.point.x, y: card.point.y)
        ctx.rotate(by: card.tilt)
        ctx.setFillColor(ink(0x0c081a, 0.77))
        ctx.fill(CGRect(x: -w * 0.52, y: -h * 0.48, width: w * 1.08, height: h * 1.06))
        ctx.setFillColor(ink(0xf5e8d7))
        ctx.fill(CGRect(x: -w / 2, y: -h / 2, width: w, height: h))
        let inside = w * 0.87
        let rect = CGRect(x: -inside / 2, y: -h / 2 + w * 0.06, width: inside, height: inside)
        ctx.clip(to: rect)
        let scale = max(inside / CGFloat(image.width), inside / CGFloat(image.height))
        let renderW = CGFloat(image.width) * scale, renderH = CGFloat(image.height) * scale
        ctx.translateBy(x: rect.midX, y: rect.midY)
        ctx.scaleBy(x: 1, y: -1)
        ctx.draw(image, in: CGRect(x: -renderW / 2, y: -renderH / 2, width: renderW, height: renderH))
        ctx.restoreGState()
    }

    private func drawStar(_ ctx: CGContext, _ xy: CGPoint, _ radius: CGFloat, _ frame: TreeFrame) {
        let shimmer = 0.86 + 0.14 * sin(frame.time * 2.6)
        ctx.saveGState()
        ctx.setBlendMode(.screen)
        ctx.setAlpha(shimmer)
        haze(coolStar, ctx, xy, radius * 3.8, radius * 3.8)
        haze(coolStar, ctx, xy, radius * 4.8, radius * 0.20)
        haze(coolStar, ctx, xy, radius * 0.17, radius * 4.1)
        ctx.setBlendMode(.normal)
        ctx.setAlpha(0.95)
        let points = (0..<10).map { index -> CGPoint in
            let angle = CGFloat(index) * .pi / 5 - .pi / 2
            let r = radius * (index.isMultiple(of: 2) ? 1 : 0.43)
            return CGPoint(x: xy.x + cos(angle) * r, y: xy.y + sin(angle) * r)
        }
        ctx.addLines(between: points); ctx.closePath()
        ctx.setFillColor(ink(0xfff6ff)); ctx.fillPath()
        ctx.restoreGState()
    }

    func drawSpotlight(_ context: CGContext, _ size: CGSize, photo: CGImage) {
        context.setFillColor(ink(0x000000, 0.75))
        context.fill(CGRect(origin: .zero, size: size))
        let scale = min(size.width * 0.70 / CGFloat(photo.width), size.height * 0.73 / CGFloat(photo.height))
        let width = CGFloat(photo.width) * scale
        let height = CGFloat(photo.height) * scale
        let rect = CGRect(x: (size.width - width) / 2, y: (size.height - height) / 2 - 10, width: width, height: height)
        let paper = CGRect(x: rect.minX - 10, y: rect.minY - 10, width: width + 20, height: height + 40)
        context.saveGState()
        context.setShadow(offset: .zero, blur: 35, color: ink(0xcab1fa, 0.43))
        context.setFillColor(ink(0xfaefe3))
        context.fill(paper)
        context.restoreGState()
        context.saveGState()
        context.translateBy(x: rect.minX, y: rect.maxY)
        context.scaleBy(x: 1, y: -1)
        context.draw(photo, in: CGRect(origin: .zero, size: rect.size))
        context.restoreGState()
    }

    func png(_ size: CGSize, _ frame: TreeFrame, photos: [CGImage]) -> Data? {
        guard let ctx = bitmap(Int(size.width), Int(size.height)) else { return nil }
        ctx.translateBy(x: 0, y: size.height); ctx.scaleBy(x: 1, y: -1)
        draw(ctx, size, frame, photos: photos)
        guard let image = ctx.makeImage() else { return nil }
        return NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])
    }
}

private func bitmap(_ width: Int, _ height: Int) -> CGContext? {
    CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
              space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
}

private func ink(_ hex: UInt32, _ alpha: CGFloat = 1) -> CGColor {
    CGColor(red: CGFloat((hex >> 16) & 255) / 255, green: CGFloat((hex >> 8) & 255) / 255,
            blue: CGFloat(hex & 255) / 255, alpha: alpha)
}

private func gradient(_ colors: [CGColor]) -> CGGradient {
    CGGradient(colorsSpace: nil, colors: colors as CFArray, locations: nil)!
}

private func haze(_ gradient: CGGradient, _ ctx: CGContext, _ center: CGPoint, _ width: CGFloat, _ height: CGFloat) {
    ctx.saveGState()
    ctx.translateBy(x: center.x, y: center.y); ctx.scaleBy(x: width, y: height)
    ctx.drawRadialGradient(gradient, startCenter: .zero, startRadius: 0, endCenter: .zero, endRadius: 1, options: [])
    ctx.restoreGState()
}
