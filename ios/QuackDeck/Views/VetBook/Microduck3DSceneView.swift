import SceneKit
import SwiftUI
import UIKit

struct Microduck3DSceneView: UIViewRepresentable {
    let motorColors: [UInt8: UIColor]
    let selectedJointId: UInt8
    let projection: XRayProjectionMode
    let cameraResetTrigger: Int
    let onSelectJoint: (UInt8) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onSelectJoint: onSelectJoint)
    }

    func makeUIView(context: Context) -> SCNView {
        let scnView = SCNView(frame: .zero)
        scnView.backgroundColor = .clear
        scnView.antialiasingMode = .multisampling4X
        scnView.autoenablesDefaultLighting = false
        scnView.allowsCameraControl = true
        scnView.isJitteringEnabled = true

        context.coordinator.configure(scnView: scnView)
        context.coordinator.lastProjection = projection
        context.coordinator.lastResetTrigger = cameraResetTrigger
        context.coordinator.applyCameraPreset(projection, animated: false)
        context.coordinator.applyVisualState(
            motorColors: motorColors,
            selectedJointId: selectedJointId
        )
        return scnView
    }

    func updateUIView(_ scnView: SCNView, context: Context) {
        let coordinator = context.coordinator
        coordinator.onSelectJoint = onSelectJoint

        let projectionChanged = (coordinator.lastProjection != projection)
        let resetTriggered = (coordinator.lastResetTrigger != cameraResetTrigger)
        if projectionChanged || resetTriggered {
            coordinator.lastProjection = projection
            coordinator.lastResetTrigger = cameraResetTrigger
            coordinator.applyCameraPreset(projection, animated: true)
        }

        coordinator.applyVisualState(
            motorColors: motorColors,
            selectedJointId: selectedJointId
        )
    }

    @MainActor
    final class Coordinator: NSObject {
        var onSelectJoint: (UInt8) -> Void
        var lastProjection: XRayProjectionMode = .iso3D
        var lastResetTrigger: Int = 0

        private weak var scnView: SCNView?
        private var cameraNode: SCNNode?
        private var servoNodes: [UInt8: SCNNode] = [:]

        private var lastSelectedJointId: UInt8?
        private var lastAppliedColors: [UInt8: UIColor] = [:]

        private static let robotCenter = SCNVector3(0, 0.142, 0)

        init(onSelectJoint: @escaping (UInt8) -> Void) {
            self.onSelectJoint = onSelectJoint
        }

        func configure(scnView: SCNView) {
            self.scnView = scnView
            let scene = Self.loadMicroduckScene()
            scnView.scene = scene

            // Index and isolate per-node materials so color changes never leak across servos or views.
            indexNodes(in: scene.rootNode)
            addStudioRig(to: scene)

            let camNode = SCNNode()
            camNode.name = "xray_camera"
            let cam = SCNCamera()
            cam.fieldOfView = 34.0
            cam.zNear = 0.02
            cam.zFar = 10.0
            cam.wantsHDR = false
            camNode.camera = cam
            scene.rootNode.addChildNode(camNode)
            scnView.pointOfView = camNode
            self.cameraNode = camNode

            let controller = scnView.defaultCameraController
            controller.interactionMode = .orbitTurntable
            controller.automaticTarget = false
            controller.target = Self.robotCenter
            controller.inertiaEnabled = true
            controller.minimumVerticalAngle = -65
            controller.maximumVerticalAngle = 78

            let tap = UITapGestureRecognizer(target: self, action: #selector(handleTap(_:)))
            tap.cancelsTouchesInView = false
            tap.requiresExclusiveTouchType = false
            scnView.addGestureRecognizer(tap)
        }

        private static func loadMicroduckScene() -> SCNScene {
            if let url = Bundle.main.url(forResource: "MicroduckReal", withExtension: "scn"),
               let scene = try? SCNScene(url: url, options: nil) {
                return scene
            }
            if let url = Bundle(for: Coordinator.self).url(forResource: "MicroduckReal", withExtension: "scn"),
               let scene = try? SCNScene(url: url, options: nil) {
                return scene
            }
            return SCNScene()
        }

        private func indexNodes(in root: SCNNode) {
            root.enumerateChildNodes { node, _ in
                guard let name = node.name else { return }
                if let geom = node.geometry {
                    let cloned = geom.copy() as! SCNGeometry
                    if let mats = cloned.materials as [SCNMaterial]? {
                        cloned.materials = mats.map { $0.copy() as! SCNMaterial }
                    }
                    node.geometry = cloned
                }

                if name.hasPrefix("servo_"),
                   let rawId = UInt8(name.dropFirst("servo_".count)) {
                    servoNodes[rawId] = node
                    node.renderingOrder = 2
                    if let mat = node.geometry?.firstMaterial {
                        mat.lightingModel = .blinn
                        mat.specular.contents = UIColor(white: 0.22, alpha: 1.0)
                        mat.shininess = 18.0
                        mat.writesToDepthBuffer = true
                        mat.readsFromDepthBuffer = true
                    }
                } else if name.hasPrefix("inner_") {
                    node.renderingOrder = 10
                    if let mat = node.geometry?.firstMaterial {
                        mat.lightingModel = .lambert
                        mat.diffuse.contents = UIColor(red: 0.22, green: 0.28, blue: 0.38, alpha: 1.0)
                        mat.emission.contents = UIColor.black
                        mat.emission.intensity = 0.0
                        mat.transparency = 0.10
                        mat.writesToDepthBuffer = false
                        mat.readsFromDepthBuffer = true
                    }
                } else if name.hasPrefix("shell_") {
                    node.renderingOrder = 20
                    if let mat = node.geometry?.firstMaterial {
                        mat.lightingModel = .lambert
                        mat.diffuse.contents = UIColor(red: 0.24, green: 0.58, blue: 0.74, alpha: 1.0)
                        mat.emission.contents = UIColor(red: 0.14, green: 0.46, blue: 0.62, alpha: 1.0)
                        mat.emission.intensity = 0.22
                        mat.transparency = 0.15
                        mat.writesToDepthBuffer = false
                        mat.readsFromDepthBuffer = true
                        mat.cullMode = .back
                    }
                }
            }
        }

        private func addStudioRig(to scene: SCNScene) {
            let lookTarget = SCNNode()
            lookTarget.position = Self.robotCenter
            scene.rootNode.addChildNode(lookTarget)

            // Key light (calibrated studio softbox for Blinn/Lambert)
            let keyNode = SCNNode()
            keyNode.position = SCNVector3(0.95, 1.45, 1.25)
            let keyLight = SCNLight()
            keyLight.type = .omni
            keyLight.intensity = 680
            keyLight.color = UIColor(red: 1.0, green: 0.99, blue: 0.97, alpha: 1.0)
            keyNode.light = keyLight
            scene.rootNode.addChildNode(keyNode)

            // Fill light (cool studio bounce)
            let fillNode = SCNNode()
            fillNode.position = SCNVector3(-1.25, 0.75, 0.95)
            let fillLight = SCNLight()
            fillLight.type = .omni
            fillLight.intensity = 300
            fillLight.color = UIColor(red: 0.78, green: 0.91, blue: 1.0, alpha: 1.0)
            fillNode.light = fillLight
            scene.rootNode.addChildNode(fillNode)

            // Rim backlight (defines silhouette edges cleanly)
            let rimNode = SCNNode()
            rimNode.position = SCNVector3(0.0, 1.15, -1.35)
            let rimLight = SCNLight()
            rimLight.type = .omni
            rimLight.intensity = 400
            rimLight.color = UIColor(red: 0.30, green: 0.92, blue: 0.90, alpha: 1.0)
            rimNode.light = rimLight
            scene.rootNode.addChildNode(rimNode)

            // Ambient fill
            let ambientNode = SCNNode()
            let ambient = SCNLight()
            ambient.type = .ambient
            ambient.intensity = 220
            ambient.color = UIColor(red: 0.30, green: 0.35, blue: 0.44, alpha: 1.0)
            ambientNode.light = ambient
            scene.rootNode.addChildNode(ambientNode)

            // Grounding turntable reticle rings at Y = 0
            addTurntableRings(to: scene.rootNode)
        }

        private func addTurntableRings(to root: SCNNode) {
            let group = SCNNode()
            group.name = "xray_turntable"
            group.position = SCNVector3(0, 0.0005, 0)

            for (radius, alpha, pipe) in [(0.072, 0.26, 0.0009), (0.098, 0.14, 0.0007)] as [(CGFloat, CGFloat, CGFloat)] {
                let ring = SCNTorus(ringRadius: radius, pipeRadius: pipe)
                ring.ringSegmentCount = 64
                let mat = SCNMaterial()
                mat.lightingModel = .constant
                mat.diffuse.contents = UIColor(red: 0.18, green: 0.94, blue: 0.90, alpha: alpha)
                mat.writesToDepthBuffer = true
                ring.materials = [mat]
                let n = SCNNode(geometry: ring)
                group.addChildNode(n)
            }
            root.addChildNode(group)
        }

        func applyCameraPreset(_ projection: XRayProjectionMode, animated: Bool) {
            guard let scnView else { return }
            guard let pov = scnView.pointOfView ?? cameraNode else { return }
            if scnView.pointOfView == nil {
                scnView.pointOfView = pov
            }

            let d: Float = 0.52
            let target = Self.robotCenter
            let camPos: SCNVector3

            switch projection {
            case .front:
                camPos = SCNVector3(0.0, 0.145, 0.51)
            case .side:
                // Left-to-right profile looking from -X so the beak (+Z) faces right.
                camPos = SCNVector3(-0.51, 0.145, 0.0)
            case .iso3D, .quad:
                let az: Float = 26.0 * .pi / 180.0
                let el: Float = 10.0 * .pi / 180.0
                camPos = SCNVector3(
                    d * cos(el) * sin(az),
                    target.y + d * sin(el),
                    d * cos(el) * cos(az)
                )
            }

            let temp = SCNNode()
            temp.position = camPos
            temp.look(at: target, up: SCNVector3(0, 1, 0), localFront: SCNVector3(0, 0, -1))
            let targetTransform = temp.simdTransform

            let controller = scnView.defaultCameraController
            controller.stopInertia()
            controller.pointOfView = pov
            controller.automaticTarget = false
            controller.target = target

            SCNTransaction.begin()
            SCNTransaction.animationDuration = animated ? 0.38 : 0.0
            SCNTransaction.animationTimingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            pov.simdTransform = targetTransform
            pov.camera?.fieldOfView = 34.0
            if let cameraNode, pov !== cameraNode {
                cameraNode.simdTransform = targetTransform
                cameraNode.camera?.fieldOfView = 34.0
            }
            SCNTransaction.commit()
        }

        func applyVisualState(
            motorColors: [UInt8: UIColor],
            selectedJointId: UInt8
        ) {
            let selectionChanged = (lastSelectedJointId != selectedJointId)

            for (jointId, node) in servoNodes {
                let isSelected = (jointId == selectedJointId)
                let newColor = motorColors[jointId] ?? UIColor(red: 0.18, green: 0.94, blue: 0.90, alpha: 1.0)
                let prevColor = lastAppliedColors[jointId]
                let needsColorUpdate = selectionChanged || prevColor?.description != newColor.description

                if needsColorUpdate, let mat = node.geometry?.firstMaterial {
                    lastAppliedColors[jointId] = newColor
                    mat.diffuse.contents = newColor
                    mat.emission.contents = newColor
                    mat.emission.intensity = isSelected ? 0.42 : 0.14
                    mat.transparency = 1.0
                    node.renderingOrder = isSelected ? 3 : 2
                }

                if selectionChanged {
                    node.removeAction(forKey: "selectedPulse")
                    node.scale = SCNVector3(1, 1, 1)
                    if isSelected {
                        let up = SCNAction.scale(to: 1.08, duration: 0.45)
                        up.timingMode = .easeInEaseOut
                        let down = SCNAction.scale(to: 1.0, duration: 0.45)
                        down.timingMode = .easeInEaseOut
                        node.runAction(.repeatForever(.sequence([up, down])), forKey: "selectedPulse")
                    }
                }
            }

            if selectionChanged {
                lastSelectedJointId = selectedJointId
            }
        }

        @objc func handleTap(_ recognizer: UITapGestureRecognizer) {
            guard recognizer.state == .ended, let scnView else { return }
            let location = recognizer.location(in: scnView)

            // First try direct 3D ray hit through translucent X-Ray shell
            let hits = scnView.hitTest(location, options: [
                .searchMode: SCNHitTestSearchMode.all.rawValue,
                .ignoreHiddenNodes: true,
            ])

            for hit in hits {
                var current: SCNNode? = hit.node
                while let n = current {
                    if let name = n.name,
                       name.hasPrefix("servo_"),
                       let jointId = UInt8(name.dropFirst("servo_".count)) {
                        onSelectJoint(jointId)
                        return
                    }
                    current = n.parent
                }
            }

            // Fallback: find nearest projected servo center within generous finger radius
            var bestId: UInt8?
            var bestDistSq: CGFloat = 28.0 * 28.0
            for (jointId, node) in servoNodes {
                let worldPos = node.presentation.worldPosition
                let projected = scnView.projectPoint(worldPos)
                guard projected.z < 1.0 else { continue }
                let dx = CGFloat(projected.x) - location.x
                let dy = CGFloat(projected.y) - location.y
                let distSq = dx * dx + dy * dy
                if distSq < bestDistSq {
                    bestDistSq = distSq
                    bestId = jointId
                }
            }
            if let bestId {
                onSelectJoint(bestId)
            }
        }
    }
}
