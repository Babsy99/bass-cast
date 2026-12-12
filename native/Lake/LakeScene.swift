import SceneKit
import AppKit
import BassCastCore

@inline(__always) func scn(_ p: V3) -> SCNVector3 { SCNVector3(CGFloat(p.x), CGFloat(p.y), CGFloat(p.z)) }
@inline(__always) func v3(_ p: SCNVector3) -> V3 { V3(Double(p.x), Double(p.y), Double(p.z)) }

private func mat(_ c: NSColor, emission: NSColor? = nil, lit: SCNMaterial.LightingModel = .blinn) -> SCNMaterial {
    let m = SCNMaterial()
    m.diffuse.contents = c
    m.lightingModel = lit
    if let emission { m.emission.contents = emission }
    return m
}

private func rgb(_ r: Double, _ g: Double, _ b: Double, _ a: Double = 1) -> NSColor {
    NSColor(calibratedRed: r, green: g, blue: b, alpha: a)
}

/// Builds and animates the lake from primitives only (no third-party assets).
final class LakeScene {
    let scene = SCNScene()
    let camera = SCNNode()
    private let session: GameSession
    private let boatNode = SCNNode()
    private var rodSegments: [SCNNode] = []
    private let lineNode = SCNNode()
    private let lineGeom = SCNCylinder(radius: 0.012, height: 1)
    private let lureNode = SCNNode()
    private var fishNodes: [SCNNode] = []
    private let heldFish = SCNNode()
    private var arcDots: [SCNNode] = []
    private var arcUntil = 0.0
    private var camPos = SCNVector3(0, 5, 8)
    private var camLook = SCNVector3(0, 0, -12)
    private var boilClock = 0.0
    private var lastSurge = 1.0
    private let rodSegCount = 12

    init(session: GameSession) {
        self.session = session
        build()
    }

    // MARK: build

    private func build() {
        let sky = rgb(0.66, 0.78, 0.88)
        scene.background.contents = sky
        scene.fogStartDistance = 70
        scene.fogEndDistance = 190
        scene.fogColor = sky

        let amb = SCNNode(); amb.light = SCNLight(); amb.light!.type = .ambient; amb.light!.intensity = 420
        scene.rootNode.addChildNode(amb)
        let sun = SCNNode(); sun.light = SCNLight(); sun.light!.type = .directional; sun.light!.intensity = 950
        sun.light!.castsShadow = true; sun.light!.shadowMode = .deferred; sun.light!.shadowColor = NSColor(white: 0, alpha: 0.35)
        sun.eulerAngles = SCNVector3(-0.95, 0.7, 0)
        scene.rootNode.addChildNode(sun)

        let map = session.map
        buildBottom(map)
        buildWater(map)
        buildShore(map)
        buildWeedBed(map.structure(.weedBed), map)
        buildDock(map.structure(.dock))
        buildDropOff(map.structure(.dropOff))
        buildTimber(map.structure(.timber), map)
        buildBoat()
        buildRodLineLure()
        buildFish()

        let cam = SCNCamera(); cam.fieldOfView = 58; cam.zNear = 0.1; cam.zFar = 400
        camera.camera = cam
        scene.rootNode.addChildNode(camera)
        update(dt: 1)
    }

    private func buildWater(_ m: LakeMap) {
        let w = SCNPlane(width: CGFloat(m.maxX - m.minX), height: CGFloat(m.maxZ - m.minZ))
        let wm = mat(rgb(0.13, 0.33, 0.40), lit: .blinn)
        wm.specular.contents = NSColor(white: 0.9, alpha: 1)
        wm.shininess = 0.85
        wm.transparency = 0.72
        wm.isDoubleSided = true
        w.firstMaterial = wm
        let n = SCNNode(geometry: w)
        n.eulerAngles.x = -.pi / 2
        n.position = SCNVector3(CGFloat((m.minX + m.maxX) / 2), 0, CGFloat((m.minZ + m.maxZ) / 2))
        n.renderingOrder = 10
        scene.rootNode.addChildNode(n)
    }

    private func buildBottom(_ m: LakeMap) {
        let step = 2.0
        let nx = Int((m.maxX - m.minX) / step) + 1, nz = Int((m.maxZ - m.minZ) / step) + 1
        var verts: [SCNVector3] = [], norms: [SCNVector3] = [], cols: [Float] = []
        func h(_ x: Double, _ z: Double) -> Double { -m.depth(x: x, z: z) }
        for j in 0..<nz { for i in 0..<nx {
            let x = m.minX + Double(i) * step, z = m.minZ + Double(j) * step
            verts.append(SCNVector3(CGFloat(x), CGFloat(h(x, z)), CGFloat(z)))
            let dx = h(x + 0.5, z) - h(x - 0.5, z), dz = h(x, z + 0.5) - h(x, z - 0.5)
            let nrm = V3(-dx, 1, -dz).normalized
            norms.append(scn(nrm))
            let d = clamp(m.depth(x: x, z: z) / 8.5, 0, 1)
            cols += [Float(0.62 - 0.48 * d), Float(0.56 - 0.38 * d), Float(0.38 - 0.24 * d)]
        } }
        var idx: [UInt32] = []
        for j in 0..<(nz - 1) { for i in 0..<(nx - 1) {
            let a = UInt32(j * nx + i), b = a + 1, c = a + UInt32(nx), d = c + 1
            idx += [a, c, b, b, c, d]
        } }
        let colData = cols.withUnsafeBufferPointer { Data(buffer: $0) }
        let colSrc = SCNGeometrySource(data: colData, semantic: .color, vectorCount: verts.count, usesFloatComponents: true,
                                       componentsPerVector: 3, bytesPerComponent: 4, dataOffset: 0, dataStride: 12)
        let g = SCNGeometry(sources: [SCNGeometrySource(vertices: verts), SCNGeometrySource(normals: norms), colSrc],
                            elements: [SCNGeometryElement(indices: idx, primitiveType: .triangles)])
        g.firstMaterial = mat(.white, lit: .lambert)
        scene.rootNode.addChildNode(SCNNode(geometry: g))
    }

    private func buildShore(_ m: LakeMap) {
        let grass = mat(rgb(0.30, 0.42, 0.22), lit: .lambert)
        let band = 60.0
        let cx = (m.minX + m.maxX) / 2, w = m.maxX - m.minX + 2 * band
        let pieces: [(Double, Double, Double, Double)] = [   // center x, center z, size x, size z
            (cx, m.minZ - band / 2, w, band), (cx, m.maxZ + band / 2, w, band),
            (m.minX - band / 2, (m.minZ + m.maxZ) / 2, band, m.maxZ - m.minZ), (m.maxX + band / 2, (m.minZ + m.maxZ) / 2, band, m.maxZ - m.minZ),
        ]
        for p in pieces {
            let b = SCNBox(width: CGFloat(p.2), height: 1.6, length: CGFloat(p.3), chamferRadius: 0)
            b.firstMaterial = grass
            let n = SCNNode(geometry: b); n.position = SCNVector3(CGFloat(p.0), 0.1, CGFloat(p.1))
            scene.rootNode.addChildNode(n)
        }
        var rng = SeededRNG(seed: 3)
        let leaf = [mat(rgb(0.13, 0.30, 0.16), lit: .lambert), mat(rgb(0.18, 0.36, 0.18), lit: .lambert), mat(rgb(0.10, 0.25, 0.14), lit: .lambert)]
        let bark = mat(rgb(0.33, 0.24, 0.16), lit: .lambert)
        for _ in 0..<110 {
            let side = Int(rng.range(0, 4))
            let off = rng.range(2.5, 22)
            var x = 0.0, z = 0.0
            switch side {
            case 0: x = rng.range(m.minX - 20, m.maxX + 20); z = m.minZ - off
            case 1: x = rng.range(m.minX - 20, m.maxX + 20); z = m.maxZ + off
            case 2: x = m.minX - off; z = rng.range(m.minZ, m.maxZ)
            default: x = m.maxX + off; z = rng.range(m.minZ, m.maxZ)
            }
            if side == 3 && abs(z - m.structure(.dock).center.z) < 5 { continue }   // keep the dock's shore clear
            let hgt = rng.range(5, 11)
            let tree = SCNNode()
            let trunk = SCNNode(geometry: SCNCylinder(radius: 0.22, height: CGFloat(hgt * 0.35)))
            trunk.geometry!.firstMaterial = bark
            trunk.position.y = CGFloat(hgt * 0.175)
            let cone = SCNCone(topRadius: 0, bottomRadius: CGFloat(hgt * 0.24), height: CGFloat(hgt * 0.8))
            cone.firstMaterial = leaf[Int(rng.range(0, 3))]
            let crown = SCNNode(geometry: cone); crown.position.y = CGFloat(hgt * 0.62)
            tree.addChildNode(trunk); tree.addChildNode(crown)
            tree.position = SCNVector3(CGFloat(x), 0.9, CGFloat(z))
            scene.rootNode.addChildNode(tree)
        }
    }

    private func label(_ text: String, at p: V3) {
        let t = SCNText(string: text, extrusionDepth: 0.02)
        t.font = NSFont.systemFont(ofSize: 1.0, weight: .bold)
        t.flatness = 0.05
        t.firstMaterial = mat(.white, emission: NSColor(white: 0.85, alpha: 1), lit: .constant)
        let n = SCNNode(geometry: t)
        let (mn, mx) = t.boundingBox
        n.pivot = SCNMatrix4MakeTranslation((mx.x - mn.x) / 2 + mn.x, mn.y, 0)
        n.scale = SCNVector3(0.55, 0.55, 0.55)
        n.position = scn(p)
        n.constraints = [SCNBillboardConstraint()]
        scene.rootNode.addChildNode(n)
    }

    private func buildWeedBed(_ s: LakeStructure, _ m: LakeMap) {
        var rng = SeededRNG(seed: 11)
        let greens = [mat(rgb(0.22, 0.45, 0.14), lit: .lambert), mat(rgb(0.30, 0.52, 0.18), lit: .lambert), mat(rgb(0.16, 0.38, 0.12), lit: .lambert)]
        for _ in 0..<140 {
            let a = rng.range(0, 2 * .pi), r = s.radius * rng.unit().squareRoot()
            let x = s.center.x + cos(a) * r, z = s.center.z + sin(a) * r * 0.7
            let d = m.depth(x: x, z: z)
            let h = d + rng.range(-0.3, 0.55)
            let c = SCNCylinder(radius: CGFloat(rng.range(0.035, 0.07)), height: CGFloat(h))
            c.firstMaterial = greens[Int(rng.range(0, 3))]
            let n = SCNNode(geometry: c)
            n.position = SCNVector3(CGFloat(x), CGFloat(-d + h / 2), CGFloat(z))
            n.eulerAngles = SCNVector3(CGFloat(rng.range(-0.15, 0.15)), 0, CGFloat(rng.range(-0.15, 0.15)))
            scene.rootNode.addChildNode(n)
        }
        let padMat = mat(rgb(0.26, 0.50, 0.20), lit: .lambert)
        for _ in 0..<45 {
            let a = rng.range(0, 2 * .pi), r = s.radius * 0.9 * rng.unit().squareRoot()
            let pad = SCNCylinder(radius: CGFloat(rng.range(0.25, 0.45)), height: 0.02)
            pad.firstMaterial = padMat
            let n = SCNNode(geometry: pad)
            n.position = SCNVector3(CGFloat(s.center.x + cos(a) * r), 0.03, CGFloat(s.center.z + sin(a) * r * 0.7))
            scene.rootNode.addChildNode(n)
        }
        label("WEED BED", at: s.center + V3(0, 3.2, 0))
    }

    private func buildDock(_ s: LakeStructure) {
        let wood = mat(rgb(0.50, 0.37, 0.24), lit: .lambert)
        let dark = mat(rgb(0.30, 0.22, 0.15), lit: .lambert)
        let start = s.center.x - 1, end = session.map.maxX + 2
        let deck = SCNBox(width: CGFloat(end - start), height: 0.22, length: 2.6, chamferRadius: 0.02)
        deck.firstMaterial = wood
        let dn = SCNNode(geometry: deck); dn.position = SCNVector3(CGFloat((start + end) / 2), 0.75, CGFloat(s.center.z))
        dn.castsShadow = true
        scene.rootNode.addChildNode(dn)
        var x = start + 0.3
        while x < end {
            for dz in [-1.15, 1.15] {
                let p = SCNNode(geometry: SCNCylinder(radius: 0.13, height: 4.5))
                p.geometry!.firstMaterial = dark
                p.position = SCNVector3(CGFloat(x), -1.4, CGFloat(s.center.z + dz))
                scene.rootNode.addChildNode(p)
            }
            x += 3.5
        }
        label("DOCK", at: V3(s.center.x + 2, 3.2, s.center.z))
    }

    private func buildDropOff(_ s: LakeStructure) {
        let white = mat(.white, lit: .blinn), red = mat(rgb(0.85, 0.18, 0.14), lit: .blinn)
        for x in [-9.0, 9.0] {
            let b = SCNNode()
            let body = SCNNode(geometry: SCNCylinder(radius: 0.28, height: 0.9)); body.geometry!.firstMaterial = white
            let band = SCNNode(geometry: SCNCylinder(radius: 0.29, height: 0.25)); band.geometry!.firstMaterial = red
            band.position.y = 0.2
            b.addChildNode(body); b.addChildNode(band)
            b.position = SCNVector3(CGFloat(x), 0.3, CGFloat(s.center.z))
            b.runAction(.repeatForever(.sequence([.moveBy(x: 0, y: 0.06, z: 0, duration: 1.6), .moveBy(x: 0, y: -0.06, z: 0, duration: 1.6)])))
            scene.rootNode.addChildNode(b)
        }
        label("DROP-OFF  3 m to 8.5 m", at: s.center + V3(0, 2.6, 0))
    }

    private func buildTimber(_ s: LakeStructure, _ m: LakeMap) {
        var rng = SeededRNG(seed: 21)
        let woodMat = mat(rgb(0.27, 0.23, 0.19), lit: .lambert)
        for i in 0..<8 {
            let a = rng.range(0, 2 * .pi), r = s.radius * rng.unit()
            let x = s.center.x + cos(a) * r, z = s.center.z + sin(a) * r
            let d = m.depth(x: x, z: z)
            let len = d / cos(0.5) + (i < 5 ? rng.range(0.4, 1.4) : -1.0)   // most poke out of the water
            let c = SCNCylinder(radius: CGFloat(rng.range(0.12, 0.26)), height: CGFloat(len))
            c.firstMaterial = woodMat
            let n = SCNNode(geometry: c)
            let tilt = rng.range(0.25, 0.6), yaw = rng.range(0, 2 * .pi)
            n.pivot = SCNMatrix4MakeTranslation(0, CGFloat(-len / 2), 0)   // rotate about the base
            n.position = SCNVector3(CGFloat(x), CGFloat(-d), CGFloat(z))
            n.eulerAngles = SCNVector3(CGFloat(tilt), CGFloat(yaw), 0)
            scene.rootNode.addChildNode(n)
            if i < 5 {
                let br = SCNNode(geometry: SCNCylinder(radius: 0.06, height: 1.4)); br.geometry!.firstMaterial = woodMat
                br.position = SCNVector3(0, CGFloat(len * 0.35), 0); br.eulerAngles = SCNVector3(0, 0, 0.9)
                n.addChildNode(br)
            }
        }
        label("SUBMERGED TIMBER", at: s.center + V3(0, 3.2, 0))
    }

    private func buildBoat() {
        let hullMat = mat(rgb(0.92, 0.92, 0.94)), stripe = mat(rgb(0.70, 0.10, 0.12)), carpet = mat(rgb(0.25, 0.30, 0.40), lit: .lambert)
        let black = mat(rgb(0.08, 0.08, 0.09)), seat = mat(rgb(0.12, 0.13, 0.15))
        let hull = SCNNode(geometry: SCNBox(width: 2.2, height: 0.75, length: 5.6, chamferRadius: 0.22)); hull.geometry!.firstMaterial = hullMat
        hull.position.y = 0.15
        let bow = SCNNode(geometry: SCNPyramid(width: 2.2, height: 1.5, length: 0.75)); bow.geometry!.firstMaterial = hullMat
        bow.eulerAngles.x = -.pi / 2; bow.position = SCNVector3(0, 0.15, -2.75)
        let band = SCNNode(geometry: SCNBox(width: 2.24, height: 0.14, length: 5.3, chamferRadius: 0.05)); band.geometry!.firstMaterial = stripe
        band.position.y = 0.3
        let deck = SCNNode(geometry: SCNBox(width: 1.9, height: 0.05, length: 5.2, chamferRadius: 0)); deck.geometry!.firstMaterial = carpet
        deck.position.y = 0.55
        let console = SCNNode(geometry: SCNBox(width: 0.6, height: 0.8, length: 0.55, chamferRadius: 0.06)); console.geometry!.firstMaterial = hullMat
        console.position = SCNVector3(0.55, 0.95, 0.5)
        let s1 = SCNNode(geometry: SCNCylinder(radius: 0.25, height: 0.12)); s1.geometry!.firstMaterial = seat; s1.position = SCNVector3(-0.4, 1.0, 1.2)
        let well = SCNNode(geometry: SCNBox(width: 1.2, height: 0.08, length: 0.8, chamferRadius: 0.03)); well.geometry!.firstMaterial = mat(rgb(0.55, 0.57, 0.6))
        well.position = SCNVector3(0, 0.6, 2.1)
        let outboard = SCNNode(geometry: SCNBox(width: 0.55, height: 1.1, length: 0.6, chamferRadius: 0.12)); outboard.geometry!.firstMaterial = black
        outboard.position = SCNVector3(0, 0.6, 3.1)
        let tmShaft = SCNNode(geometry: SCNCylinder(radius: 0.03, height: 1.6)); tmShaft.geometry!.firstMaterial = black
        tmShaft.position = SCNVector3(-0.55, 0.1, -2.8)
        let tmHead = SCNNode(geometry: SCNBox(width: 0.18, height: 0.22, length: 0.3, chamferRadius: 0.04)); tmHead.geometry!.firstMaterial = black
        tmHead.position = SCNVector3(-0.55, 0.95, -2.8)
        // angler standing on the front deck
        let body = SCNNode(geometry: SCNCapsule(capRadius: 0.22, height: 1.2)); body.geometry!.firstMaterial = mat(rgb(0.25, 0.38, 0.30))
        body.position = SCNVector3(0, 1.2, -1.5)
        let head = SCNNode(geometry: SCNSphere(radius: 0.15)); head.geometry!.firstMaterial = mat(rgb(0.80, 0.64, 0.50))
        head.position = SCNVector3(0, 1.95, -1.5)
        let cap = SCNNode(geometry: SCNCylinder(radius: 0.16, height: 0.08)); cap.geometry!.firstMaterial = stripe
        cap.position = SCNVector3(0, 2.07, -1.5)
        for n in [hull, bow, band, deck, console, s1, well, outboard, tmShaft, tmHead, body, head, cap] { n.castsShadow = true; boatNode.addChildNode(n) }
        scene.rootNode.addChildNode(boatNode)
    }

    private func buildRodLineLure() {
        let rodMat = mat(rgb(0.10, 0.10, 0.12))
        for i in 0..<rodSegCount {
            let r = 0.028 - 0.016 * Double(i) / Double(rodSegCount)
            let c = SCNCylinder(radius: CGFloat(r), height: CGFloat(session.config.fight.rodLength / Double(rodSegCount)))
            c.firstMaterial = rodMat
            let n = SCNNode(geometry: c)
            rodSegments.append(n); scene.rootNode.addChildNode(n)
        }
        lineGeom.firstMaterial = mat(rgb(0.95, 0.95, 0.85), emission: rgb(0.6, 0.6, 0.5), lit: .constant)
        lineNode.geometry = lineGeom
        scene.rootNode.addChildNode(lineNode)
        let lure = SCNNode(geometry: SCNSphere(radius: 0.16)); lure.geometry!.firstMaterial = mat(rgb(1, 0.35, 0.1), emission: rgb(0.5, 0.12, 0))
        lureNode.addChildNode(lure)
        scene.rootNode.addChildNode(lureNode)
        let dotMat = mat(rgb(1, 0.85, 0.3), emission: rgb(0.8, 0.6, 0.1), lit: .constant)
        for _ in 0..<28 {
            let d = SCNNode(geometry: SCNSphere(radius: 0.09)); d.geometry!.firstMaterial = dotMat
            d.isHidden = true
            arcDots.append(d); scene.rootNode.addChildNode(d)
        }
    }

    private func makeFishNode(scale s: Double) -> SCNNode {
        let n = SCNNode()
        let body = SCNNode(geometry: SCNSphere(radius: 0.3)); body.geometry!.firstMaterial = mat(rgb(0.24, 0.32, 0.16), emission: rgb(0.05, 0.08, 0.03))
        body.scale = SCNVector3(0.42, 0.55, 1.3)
        let belly = SCNNode(geometry: SCNSphere(radius: 0.27)); belly.geometry!.firstMaterial = mat(rgb(0.85, 0.85, 0.7))
        belly.scale = SCNVector3(0.36, 0.38, 1.15); belly.position = SCNVector3(0, -0.05, 0)
        let tail = SCNNode(geometry: SCNPyramid(width: 0.04, height: 0.32, length: 0.36)); tail.geometry!.firstMaterial = body.geometry!.firstMaterial
        tail.eulerAngles.x = .pi / 2; tail.position = SCNVector3(0, -0.0, 0.62)
        let stripe = SCNNode(geometry: SCNBox(width: 0.27, height: 0.05, length: 0.7, chamferRadius: 0.02)); stripe.geometry!.firstMaterial = mat(rgb(0.10, 0.14, 0.08))
        stripe.position = SCNVector3(0, 0.02, 0)
        for c in [body, belly, tail, stripe] { n.addChildNode(c) }
        n.scale = SCNVector3(CGFloat(s), CGFloat(s), CGFloat(s))
        return n
    }

    private func buildFish() {
        for b in session.fish {
            let n = makeFishNode(scale: 0.7 + 0.18 * b.weightLb)
            n.isHidden = true
            fishNodes.append(n); scene.rootNode.addChildNode(n)
        }
        heldFish.isHidden = true
        scene.rootNode.addChildNode(heldFish)
    }

    // MARK: events and per-frame update

    func handle(events: [GameEvent]) {
        for e in events {
            switch e {
            case .cast:
                if let f = session.flight {
                    for (i, d) in arcDots.enumerated() {
                        d.position = scn(f.position(at: Double(i + 1) / Double(arcDots.count + 1)))
                        d.isHidden = false; d.opacity = 1
                    }
                    arcUntil = session.t + f.duration + 2.5
                }
            case .splash(let p): splash(at: p, size: 1)
            case .hookset: splash(at: session.lure, size: 1.4)
            case .landed(let id, _):
                heldFish.childNodes.forEach { $0.removeFromParentNode() }
                let fishN = makeFishNode(scale: 0.8 + 0.2 * session.fish[id].weightLb)
                fishN.eulerAngles = SCNVector3(0, CGFloat.pi / 2, 0.3)
                heldFish.addChildNode(fishN)
                heldFish.isHidden = false
            case .brokeOff, .shookOff: splash(at: session.lure, size: 1.2)
            default: break
            }
        }
    }

    private func splash(at p: V3, size: Double) {
        let pos = SCNVector3(CGFloat(p.x), 0.03, CGFloat(p.z))
        let ring = SCNNode(geometry: SCNTorus(ringRadius: 0.3, pipeRadius: 0.04))
        ring.geometry!.firstMaterial = mat(NSColor(white: 1, alpha: 0.9), emission: NSColor(white: 0.7, alpha: 1), lit: .constant)
        ring.position = pos
        scene.rootNode.addChildNode(ring)
        ring.runAction(.sequence([.group([.scale(to: CGFloat(5 * size), duration: 1.4), .fadeOut(duration: 1.4)]), .removeFromParentNode()]))
        let ps = SCNParticleSystem()
        ps.birthRate = CGFloat(500 * size); ps.emissionDuration = 0.08; ps.loops = false
        ps.particleLifeSpan = 0.9; ps.particleSize = 0.07; ps.particleColor = NSColor(white: 0.95, alpha: 1)
        ps.particleVelocity = CGFloat(3.2 * size); ps.particleVelocityVariation = 1.5
        ps.spreadingAngle = 35; ps.emittingDirection = SCNVector3(0, 1, 0)
        ps.acceleration = SCNVector3(0, -9.8, 0)
        let pn = SCNNode(); pn.position = pos
        pn.addParticleSystem(ps)
        scene.rootNode.addChildNode(pn)
        pn.runAction(.sequence([.wait(duration: 1.5), .removeFromParentNode()]))
    }

    func update(dt: Double) {
        let s = session
        boatNode.position = scn(s.boatPos)
        boatNode.eulerAngles.y = CGFloat(-s.boatHeading)
        let fwd = headingVector(s.boatHeading)
        let right = V3(-fwd.z, 0, fwd.x)

        // rod: butt in the angler's hands, bends toward the line under load
        let butt = s.boatPos + fwd * 1.15 + right * 0.25 + V3(0, 1.35, 0)
        let pitch = clamp(s.input.pitch, -0.3, 1.75)
        var aimHeading = s.boatHeading
        if s.phase == .windup || s.phase == .ready { aimHeading += 0 }
        if s.lureInWater || s.phase == .lureFlight { aimHeading = atan2(s.lure.x - butt.x, -(s.lure.z - butt.z)) }
        let aimF = headingVector(aimHeading)
        let d0 = (aimF * cos(pitch) + V3(0, sin(pitch), 0)).normalized
        let toLure = (s.lure - butt).normalized
        let bend = s.lureInWater ? s.rodBend : 0
        let seg = s.config.fight.rodLength / Double(rodSegCount)
        var p = butt
        for (i, node) in rodSegments.enumerated() {
            let u = Double(i) / Double(rodSegCount - 1)
            let w = clamp(bend * 1.1 * u * u, 0, 0.95)
            let dir = (d0 * (1 - w) + toLure * w).normalized
            let q = p + dir * seg
            node.position = scn((p + q) * 0.5)
            node.look(at: scn(q), up: SCNVector3(0, 1, 0), localFront: SCNVector3(0, 1, 0))
            p = q
        }
        let tip = p

        // line and lure
        let showLine = s.phase != .ready && s.phase != .landed && s.phase != .lost
        lineNode.isHidden = !showLine
        if showLine {
            let a = tip, b = s.lure
            let len = max((b - a).length, 0.01)
            lineGeom.height = CGFloat(len)
            lineNode.position = scn((a + b) * 0.5)
            lineNode.look(at: scn(b), up: SCNVector3(0, 1, 0), localFront: SCNVector3(0, 1, 0))
        }
        lureNode.isHidden = s.phase == .ready || s.phase == .landed || s.phase == .lost || s.phase == .windup
        lureNode.position = scn(s.lure)
        if s.t > arcUntil { arcDots.forEach { $0.isHidden = true } }

        // fish: only the ones a player could see (following, striking, hooked)
        for (i, b) in s.fish.enumerated() {
            let n = fishNodes[i]
            let visible = b.state == .following || b.state == .striking || b.state == .hooked
            n.isHidden = !visible
            if visible {
                n.position = scn(b.pos)
                let target = b.state == .hooked ? s.rodTip : s.lure
                let flat = V3(target.x, b.pos.y, target.z)
                if flat.flatDistance(to: b.pos) > 0.05 { n.look(at: scn(flat), up: SCNVector3(0, 1, 0), localFront: SCNVector3(0, 0, -1)) }
            }
        }
        // surface boils during the fight
        if s.phase == .fight, let f = s.fight {
            boilClock += dt
            if (f.surge > 1.5 && lastSurge <= 1.5) || boilClock > 1.1 { boilClock = 0; splash(at: s.lure, size: f.surge > 1.5 ? 0.9 : 0.4) }
            lastSurge = f.surge
        }
        heldFish.isHidden = s.phase != .landed
        heldFish.position = scn(s.boatPos + fwd * 0.6 + right * 0.6 + V3(0, 1.55, 0))
        heldFish.eulerAngles.y = CGFloat(-s.boatHeading)

        // camera: behind and above the angler, looking out toward the lure
        let desired = s.boatPos - fwd * 7.5 + right * 1.6 + V3(0, 4.4, 0)
        var look = s.boatPos + fwd * 16
        if s.lureInWater || s.phase == .lureFlight {
            let l = s.phase == .lureFlight ? (s.flight?.to ?? s.lure) : s.lure
            look = s.boatPos + (V3(l.x, 0, l.z) - s.boatPos) * 0.7
        }
        let k = CGFloat(min(1, dt * 2.5))
        camPos = SCNVector3(camPos.x + (CGFloat(desired.x) - camPos.x) * k, camPos.y + (CGFloat(desired.y) - camPos.y) * k, camPos.z + (CGFloat(desired.z) - camPos.z) * k)
        camLook = SCNVector3(camLook.x + (CGFloat(look.x) - camLook.x) * k, camLook.y + (CGFloat(look.y) - camLook.y) * k, camLook.z + (CGFloat(look.z) - camLook.z) * k)
        camera.position = camPos
        camera.look(at: camLook)
    }
}
