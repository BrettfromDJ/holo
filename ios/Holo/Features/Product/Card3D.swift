import SceneKit
import SwiftUI
import UIKit

/// The card page's hero card in real 3D (the owner's "feel like a video game", Dec 2026): the card
/// with a little thickness, its picture on the front with a holo foil that moves as it turns, the
/// real card back, floating in the hero's light with a few faint embers drifting up. Drag sideways to spin it
/// (it coasts and settles face up or face down), tap to flip it (a burst of sparks). The page shows
/// the flat picture until the 3D card is ready, then swaps it in place (no lag opening the page). Drawn by SceneKit, which stops while a sheet covers the page, when the
/// page is gone, and moves nothing with Reduce Motion.
struct Card3DView: UIViewRepresentable {
    var product: Product?
    /// The stand's light, from the card's own colours.
    var glow: Color
    /// Sealed products and slabs stand flat, as pictured (no card back, no foil).
    var isCard: Bool
    var foil: Bool
    /// Called once the card is drawn and ready (the page shows a flat picture until then).
    var onReady: () -> Void = {}
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> SCNView {
        let view = context.coordinator.makeView(still: reduceMotion)
        return view
    }

    func updateUIView(_ view: SCNView, context: Context) {
        let c = context.coordinator
        c.setGlow(UIColor(glow))
        c.onReady = onReady
        c.setProduct(product, isCard: isCard, foil: foil)
    }

    static func dismantleUIView(_ view: SCNView, coordinator: Coordinator) {
        coordinator.stop()
    }

    // MARK: - The scene

    @MainActor
    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        private let scene = SCNScene()
        private weak var view: Card3DSCNView?
        /// Bobs up and down; holds the card.
        private let floatNode = SCNNode()
        /// Spins by hand.
        private let spin = SCNNode()
        private let front = SCNNode()
        private let back = SCNNode()
        private let body = SCNNode()
        private let stand = SCNNode()
        private let ring = SCNNode()
        private let pool = SCNNode()
        private let beam = SCNNode()
        private let standLight = SCNNode()
        private var embers: SCNParticleSystem?
        private var still = false
        private var loadedURL: URL?
        private var loadTask: Task<Void, Never>?
        private var glowColor: UIColor = .orange
        private var introDone = false
        var onReady: () -> Void = {}
        /// The card's turn, in radians (multiples of π rest face up or down).
        private var turn: Float = 0
        private var tilt: Float = 0

        // The card's size in scene units (a real card's 63 × 88 mm shape).
        private let w: CGFloat = 2.5
        private var h: CGFloat { w * 900 / 650 }
        private let depth: CGFloat = 0.015

        func makeView(still: Bool) -> SCNView {
            self.still = still
            let v = Card3DSCNView(frame: .zero, options: nil)
            v.coordinator = self
            v.scene = scene
            v.backgroundColor = .clear
            v.isOpaque = false
            v.antialiasingMode = .multisampling2X
            v.preferredFramesPerSecond = 60
            v.rendersContinuously = false
            v.isPlaying = false
            // Hidden until the card's pictures and shaders are ready, so opening the page never waits on it.
            v.alpha = 0
            v.isAccessibilityElement = true
            v.accessibilityLabel = "The card in 3D. Swipe sideways to spin it, tap to flip it."
            v.accessibilityTraits = .button
            view = v
            build()
            let pan = UIPanGestureRecognizer(target: self, action: #selector(panned(_:)))
            pan.delegate = self
            v.addGestureRecognizer(pan)
            v.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(tapped)))
            NotificationCenter.default.addObserver(self, selector: #selector(refresh), name: .sheetCoverChanged, object: nil)
            return v
        }

        func stop() {
            loadTask?.cancel()
            view?.isPlaying = false
            scene.isPaused = true
            NotificationCenter.default.removeObserver(self)
        }

        /// Plays only while the page is on screen and nothing covers it.
        @objc func refresh() {
            guard let view else { return }
            let run = view.window != nil && !SheetCover.shared.isOpen
            view.isPlaying = run
            // Also freeze the scene itself (the float, sway and embers), so nothing under a
            // sheet keeps stepping and asking for frames.
            scene.isPaused = !run
        }

        private func build() {
            let camera = SCNCamera()
            camera.fieldOfView = 30
            camera.zNear = 0.1
            camera.zFar = 100
            let cam = SCNNode()
            cam.camera = camera
            cam.position = SCNVector3(0, 0.25, 7.2)
            cam.look(at: SCNVector3(0, 0, 0))
            scene.rootNode.addChildNode(cam)

            let ambient = SCNNode()
            ambient.light = SCNLight()
            ambient.light?.type = .ambient
            ambient.light?.intensity = 550
            scene.rootNode.addChildNode(ambient)
            let key = SCNNode()
            key.light = SCNLight()
            key.light?.type = .directional
            key.light?.intensity = 1100
            key.light?.color = UIColor(red: 1, green: 0.88, blue: 0.75, alpha: 1)
            key.position = SCNVector3(-3, 4, 6)
            key.look(at: SCNVector3(0, 0, 0))
            scene.rootNode.addChildNode(key)
            standLight.light = SCNLight()
            standLight.light?.type = .omni
            standLight.light?.intensity = 900
            standLight.light?.attenuationEndDistance = 12
            standLight.position = SCNVector3(0, Float(-h / 2 - 0.4), 1.2)
            // (No stand or stand light: removed, the owner's call.)

            // The card: a gold-edged body, the picture in front, the Corodex back behind.
            scene.rootNode.addChildNode(floatNode)
            floatNode.addChildNode(spin)
            let path = UIBezierPath(roundedRect: CGRect(x: -w / 2, y: -h / 2, width: w, height: h), cornerRadius: 0.12)
            let shape = SCNShape(path: path, extrusionDepth: depth)
            let edge = SCNMaterial()
            edge.lightingModel = .physicallyBased
            edge.diffuse.contents = UIColor(white: 0.86, alpha: 1)
            edge.metalness.contents = 0.0
            edge.roughness.contents = 0.6
            shape.materials = [edge]
            body.geometry = shape
            spin.addChildNode(body)

            let frontPlane = SCNPlane(width: w, height: h)
            frontPlane.materials = [Self.faceMaterial(nil, foil: false)]
            front.geometry = frontPlane
            front.position = SCNVector3(0, 0, Float(depth / 2 + 0.002))
            spin.addChildNode(front)

            let backPlane = SCNPlane(width: w, height: h)
            backPlane.materials = [Self.faceMaterial(nil, foil: false)]
            back.geometry = backPlane
            back.eulerAngles.y = .pi
            back.position = SCNVector3(0, 0, Float(-depth / 2 - 0.002))
            spin.addChildNode(back)

            // The stand: a dark disc, a glowing rim, a pool of light and a soft beam behind.
            stand.position = SCNVector3(0, Float(-h / 2 - 0.55), 0)
            // The stand, its rim and its glows were removed (the owner's call): the card floats on the hero's light.
            let disc = SCNCylinder(radius: 1.6, height: 0.16)
            let metal = SCNMaterial()
            metal.lightingModel = .physicallyBased
            metal.diffuse.contents = UIColor(red: 0.1, green: 0.08, blue: 0.09, alpha: 1)
            metal.metalness.contents = 0.8
            metal.roughness.contents = 0.35
            disc.materials = [metal]
            stand.addChildNode(SCNNode(geometry: disc))
            ring.geometry = SCNTorus(ringRadius: 1.6, pipeRadius: 0.025)
            ring.position = SCNVector3(0, 0.085, 0)
            stand.addChildNode(ring)
            pool.geometry = SCNPlane(width: 4.2, height: 4.2)
            pool.eulerAngles.x = -.pi / 2
            pool.position = SCNVector3(0, 0.09, 0)
            stand.addChildNode(pool)
            beam.geometry = SCNPlane(width: 3.4, height: 5.5)
            beam.position = SCNVector3(0, 2.4, -0.6)
            stand.addChildNode(beam)
            setGlow(glowColor, force: true)

            if !still {
                // A slow float and sway.
                let up = SCNAction.moveBy(x: 0, y: 0.07, z: 0, duration: 1.9)
                up.timingMode = .easeInEaseOut
                floatNode.runAction(.repeatForever(.sequence([up, up.reversed()])))
                let sway = SCNAction.rotateBy(x: 0, y: 0.06, z: 0, duration: 3.9)
                sway.timingMode = .easeInEaseOut
                floatNode.runAction(.repeatForever(.sequence([sway, sway.reversed()])))
                // The ring breathes.
                let dim = SCNAction.fadeOpacity(to: 0.6, duration: 1.3)
                dim.timingMode = .easeInEaseOut
                let lit = SCNAction.fadeOpacity(to: 1, duration: 1.3)
                lit.timingMode = .easeInEaseOut
                ring.runAction(.repeatForever(.sequence([dim, lit])))
            }
        }

        /// The stand's colours follow the card's hue.
        func setGlow(_ color: UIColor, force: Bool = false) {
            guard force || color != glowColor else { return }
            glowColor = color
            if !still {
                embers.map { scene.removeParticleSystem($0) }
                let e = Self.emberSystem(color)
                e.emitterShape = SCNBox(width: 4.4, height: 0.1, length: 2.4, chamferRadius: 0)
                let at = SCNMatrix4MakeTranslation(0, Float(-h / 2), 0)
                scene.addParticleSystem(e, transform: at)
                embers = e
            }
        }

        /// Loads the product's picture onto the front (once per picture).
        func setProduct(_ product: Product?, isCard: Bool, foil: Bool) {
            let url = product?.imageURL ?? product?.smallTCGplayerURL
            body.isHidden = !isCard
            back.isHidden = !isCard
            guard url != loadedURL else { return }
            loadedURL = url
            loadTask?.cancel()
            guard let url else { return }
            loadTask = Task { [weak self] in
                let large = product?.largeImageURLs.first
                var image: UIImage?
                if let large { image = await ImageCache.shared.load(large, maxPixel: 1100) }
                if image == nil { image = await ImageCache.shared.load(url, maxPixel: 1100) }
                guard let image, !Task.isCancelled else { return }
                // The rounded pictures are drawn off the main thread.
                let faces: (UIImage, UIImage?) = await Task.detached(priority: .userInitiated) {
                    (isCard ? Self.rounded(image) : image, isCard ? Self.cardBack : nil)
                }.value
                guard let self, !Task.isCancelled else { return }
                self.front.geometry?.materials = [Self.faceMaterial(faces.0, foil: foil && isCard)]
                if let backFace = faces.1 { self.back.geometry?.materials = [Self.faceMaterial(backFace, foil: false)] }
                if !isCard {
                    // A sealed product stands at its own shape.
                    let aspect = image.size.width / max(image.size.height, 1)
                    let height = self.h * 1.02
                    (self.front.geometry as? SCNPlane)?.width = min(height * aspect, self.w * 1.35)
                    (self.front.geometry as? SCNPlane)?.height = min(height, self.w * 1.35 / max(aspect, 0.01))
                }
                self.reveal()
            }
        }

        /// Compiles the card's shaders and uploads its pictures in the background, then shows it
        /// in one step (the flat picture under it goes at the same moment, so nothing jumps).
        private func reveal() {
            guard let view else { return }
            view.prepare([spin]) { [weak self] _ in
                Task { @MainActor in
                    guard let self, let view = self.view else { return }
                    view.alpha = 1
                    self.introDone = true
                    self.refresh()
                    self.onReady()
                }
            }
        }

        // MARK: Touch

        func gestureRecognizerShouldBegin(_ g: UIGestureRecognizer) -> Bool {
            // Sideways drags spin the card; up and down still scroll the page.
            guard let pan = g as? UIPanGestureRecognizer else { return true }
            let v = pan.velocity(in: pan.view)
            return abs(v.x) > abs(v.y)
        }

        @objc private func panned(_ g: UIPanGestureRecognizer) {
            guard let view else { return }
            switch g.state {
            case .began:
                spin.removeAllActions()
                view.isPlaying = true
            case .changed:
                let d = g.translation(in: view)
                g.setTranslation(.zero, in: view)
                turn += Float(d.x) * 0.012
                tilt = max(-0.45, min(0.45, tilt + Float(d.y) * 0.006))
                spin.eulerAngles = SCNVector3(tilt, turn, 0)
            case .ended, .cancelled:
                let vel = Float(g.velocity(in: view).x) * 0.012
                let coast = turn + vel * 0.25
                let rest = (coast / .pi).rounded() * .pi
                if abs(vel) > 6 { burst() }
                settle(to: rest, duration: abs(vel) > 6 ? 0.9 : 0.5)
            default: break
            }
        }

        @objc private func tapped() {
            Haptics.tap()
            let rest = (turn / .pi).rounded() * .pi + .pi
            burst()
            settle(to: rest, duration: still ? 0.25 : 0.75)
        }

        private func settle(to rest: Float, duration: Double) {
            turn = rest
            tilt = 0
            SCNTransaction.begin()
            SCNTransaction.animationDuration = duration
            SCNTransaction.animationTimingFunction = CAMediaTimingFunction(controlPoints: 0.2, 0.9, 0.3, 1)
            spin.eulerAngles = SCNVector3(0, rest, 0)
            SCNTransaction.commit()
        }

        /// Sparks fly off the card.
        private func burst() {
            guard !still else { return }
            let s = SCNParticleSystem()
            s.birthRate = 1800
            s.emissionDuration = 0.05
            s.loops = false
            s.particleLifeSpan = 1.1
            s.particleLifeSpanVariation = 0.4
            s.particleVelocity = 2.6
            s.particleVelocityVariation = 1.6
            s.spreadingAngle = 180
            s.acceleration = SCNVector3(0, -3, 0)
            s.particleSize = 0.05
            s.particleSizeVariation = 0.03
            s.particleImage = Self.sparkImage
            s.particleColor = UIColor(red: 1, green: 0.85, blue: 0.5, alpha: 1)
            s.blendMode = .additive
            s.isLightingEnabled = false
            s.emitterShape = SCNPlane(width: w, height: h)
            s.propertyControllers = [.opacity: Self.fadeOut]
            floatNode.addParticleSystem(s)
        }

        // MARK: Materials and pictures

        private static func faceMaterial(_ image: UIImage?, foil: Bool) -> SCNMaterial {
            let m = SCNMaterial()
            m.lightingModel = .constant
            m.diffuse.contents = image ?? UIColor.clear
            m.transparencyMode = .aOne
            m.isDoubleSided = false
            if foil {
                m.shaderModifiers = [.surface: foilShader]
            }
            return m
        }

        /// A rainbow sheen over the art window, following the card's turn (no glare: the owner's call).
        private static let foilShader = """
        float3 n = _surface.normal;
        float2 uv = _surface.diffuseTexcoord;
        float art = smoothstep(0.08, 0.12, uv.x) * smoothstep(0.92, 0.88, uv.x) * smoothstep(0.09, 0.12, uv.y) * smoothstep(0.52, 0.49, uv.y);
        float band = uv.x * 0.9 - uv.y * 0.7 + n.x * 2.2 + n.y * 1.6;
        float3 rainbow = clamp(abs(fract(float3(band, band + 0.6667, band + 0.3333)) * 6.0 - 3.0) - 1.0, 0.0, 1.0);
        float sheen = 0.5 + 0.5 * sin(band * 9.0);
        float m = art * 0.55 + 0.1;
        _surface.diffuse.rgb = _surface.diffuse.rgb + rainbow * sheen * m * 0.5 * _surface.diffuse.a;
        """

        private static func glowMaterial(_ color: UIColor, alpha: CGFloat, light: Bool = false) -> SCNMaterial {
            let m = SCNMaterial()
            m.lightingModel = .constant
            m.diffuse.contents = radial(color, size: 128)
            m.transparency = alpha
            m.blendMode = .add
            m.writesToDepthBuffer = false
            m.isDoubleSided = true
            return m
        }

        private static func radial(_ color: UIColor, size: CGFloat) -> UIImage {
            UIGraphicsImageRenderer(size: CGSize(width: size, height: size)).image { ctx in
                let colors = [color.cgColor, color.withAlphaComponent(0).cgColor] as CFArray
                guard let g = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0, 1]) else { return }
                let c = CGPoint(x: size / 2, y: size / 2)
                ctx.cgContext.drawRadialGradient(g, startCenter: c, startRadius: 0, endCenter: c, endRadius: size / 2, options: [])
            }
        }

        private static let sparkImage: UIImage = radial(.white, size: 32)

        private static let fadeOut: SCNParticlePropertyController = {
            let a = CAKeyframeAnimation()
            a.values = [1, 1, 0]
            a.keyTimes = [0, 0.5, 1]
            return SCNParticlePropertyController(animation: a)
        }()

        private static let fadeInOut: SCNParticlePropertyController = {
            let a = CAKeyframeAnimation()
            a.values = [0, 1, 1, 0]
            a.keyTimes = [0, 0.15, 0.75, 1]
            return SCNParticlePropertyController(animation: a)
        }()

        private static func emberSystem(_ color: UIColor) -> SCNParticleSystem {
            let s = SCNParticleSystem()
            s.birthRate = 4
            s.loops = true
            s.particleLifeSpan = 6
            s.particleLifeSpanVariation = 2
            s.particleVelocity = 0.25
            s.particleVelocityVariation = 0.1
            s.emittingDirection = SCNVector3(0, 1, 0)
            s.spreadingAngle = 12
            s.particleSize = 0.025
            s.particleSizeVariation = 0.01
            s.particleImage = sparkImage
            s.particleColor = color.withAlphaComponent(0.45)
            s.blendMode = .additive
            s.isLightingEnabled = false
            s.propertyControllers = [.opacity: fadeInOut]
            return s
        }

        /// The picture with a real card's rounded corners (so the scan's square corners don't show).
        nonisolated static func rounded(_ image: UIImage) -> UIImage {
            let size = CGSize(width: 650, height: 900)
            let format = UIGraphicsImageRendererFormat()
            format.scale = min(2, max(1, image.size.width * image.scale / 650))
            format.opaque = false
            return UIGraphicsImageRenderer(size: size, format: format).image { _ in
                UIBezierPath(roundedRect: CGRect(origin: .zero, size: size), cornerRadius: 650 * 0.048).addClip()
                image.draw(in: CGRect(origin: .zero, size: size))
            }
        }

        /// The real card back (the asset the pull reveal uses), rounded once per launch.
        nonisolated static let cardBack: UIImage? = UIImage(named: "CardBack").map(rounded)

        /// Corodex's own card back (unused: the real back is used now): a gold border, deep blue rings and the name in a dark oval.
        private static func backImage() -> UIImage {
            let size = CGSize(width: 650, height: 900)
            let format = UIGraphicsImageRendererFormat()
            format.scale = 1
            format.opaque = false
            return UIGraphicsImageRenderer(size: size, format: format).image { ctx in
                let cg = ctx.cgContext
                UIBezierPath(roundedRect: CGRect(origin: .zero, size: size), cornerRadius: 650 * 0.048).addClip()
                UIColor(red: 0.91, green: 0.76, blue: 0.29, alpha: 1).setFill()
                cg.fill(CGRect(origin: .zero, size: size))
                let inner = CGRect(x: 26, y: 26, width: 598, height: 848)
                cg.saveGState()
                UIBezierPath(roundedRect: inner, cornerRadius: 18).addClip()
                let colors = [UIColor(red: 0.11, green: 0.16, blue: 0.56, alpha: 1).cgColor, UIColor(red: 0.04, green: 0.06, blue: 0.23, alpha: 1).cgColor] as CFArray
                if let g = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0, 1]) {
                    cg.drawLinearGradient(g, start: .zero, end: CGPoint(x: 650, y: 900), options: [])
                }
                for i in 0..<14 {
                    UIColor(red: 0.62, green: 0.69, blue: 1, alpha: 0.05 + 0.02 * CGFloat(i % 3)).setStroke()
                    let r = CGFloat(40 + i * 34)
                    let ringPath = UIBezierPath(ovalIn: CGRect(x: 325 - r, y: 450 - r, width: r * 2, height: r * 2))
                    ringPath.lineWidth = 18
                    ringPath.stroke()
                }
                cg.restoreGState()
                let oval = UIBezierPath(ovalIn: CGRect(x: 115, y: 320, width: 420, height: 260))
                UIColor(red: 0.035, green: 0.04, blue: 0.055, alpha: 1).setFill()
                oval.fill()
                UIColor(red: 0.62, green: 0.69, blue: 1, alpha: 1).setStroke()
                oval.lineWidth = 6
                oval.stroke()
                let text = NSAttributedString(string: "Corodex", attributes: [
                    .font: UIFont(name: "Inter-ExtraBold", size: 74) ?? UIFont.systemFont(ofSize: 74, weight: .heavy),
                    .foregroundColor: UIColor.white,
                ])
                let t = text.size()
                text.draw(at: CGPoint(x: 325 - t.width / 2, y: 450 - t.height / 2))
            }
        }
    }
}

/// Tells its coordinator when it joins or leaves the screen (it only draws while shown).
final class Card3DSCNView: SCNView {
    weak var coordinator: Card3DView.Coordinator?

    override func didMoveToWindow() {
        super.didMoveToWindow()
        coordinator?.refresh()
    }
}
