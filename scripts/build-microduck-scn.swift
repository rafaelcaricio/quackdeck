#!/usr/bin/env swift

import Foundation
import SceneKit
import simd

// Generates ios/QuackDeck/Resources/MicroduckReal.scn directly from
// pollen-robotics/microduck_rl robot_walk.xml and its STL meshes (CC BY-NC-SA 4.0).
// No ribbon cable is present or included.

struct MeshAsset {
    let name: String
    let file: String
    let scale: SIMD3<Double>
}

struct MaterialAsset {
    let name: String
    let rgba: SIMD4<Double>
    let specular: Double
    let shininess: Double
}

struct GeomSpec {
    let name: String?
    let className: String?
    let type: String?
    let meshName: String?
    let materialName: String?
    let rgba: SIMD4<Double>?
    let pos: SIMD3<Double>
    let quat: simd_quatd
    let contype: Int?
    let conaffinity: Int?
    let group: Int?
}

struct JointSpec {
    let name: String
    let type: String
    let axis: SIMD3<Double>
}

final class BodySpec {
    let name: String
    let pos: SIMD3<Double>
    let quat: simd_quatd
    var joints: [JointSpec] = []
    var geoms: [GeomSpec] = []
    var children: [BodySpec] = []

    init(name: String, pos: SIMD3<Double>, quat: simd_quatd) {
        self.name = name
        self.pos = pos
        self.quat = quat
    }
}

struct DefaultProps {
    var className: String?
    var contype: Int?
    var conaffinity: Int?
    var group: Int?
    var material: String?
    var rgba: SIMD4<Double>?
    var type: String?
}

final class MJCFParser: NSObject, XMLParserDelegate {
    var meshes: [String: MeshAsset] = [:]
    var materials: [String: MaterialAsset] = [:]
    var worldBodyChildren: [BodySpec] = []

    private var defaultStack: [DefaultProps] = [DefaultProps()]
    private var bodyStack: [BodySpec] = []
    private var inWorldbody = false
    private var inAsset = false

    func parse(url: URL) throws {
        guard let parser = XMLParser(contentsOf: url) else {
            throw NSError(domain: "MJCFParser", code: 1, userInfo: [NSLocalizedDescriptionKey: "Failed to open \(url.path)"])
        }
        parser.delegate = self
        guard parser.parse() else {
            throw parser.parserError ?? NSError(domain: "MJCFParser", code: 2, userInfo: [NSLocalizedDescriptionKey: "XML parse error"])
        }
    }

    private func parseVec3(_ s: String?, default def: SIMD3<Double>) -> SIMD3<Double> {
        guard let s else { return def }
        let parts = s.split(whereSeparator: { $0.isWhitespace }).compactMap { Double($0) }
        guard parts.count >= 3 else { return def }
        return SIMD3<Double>(parts[0], parts[1], parts[2])
    }

    private func parseVec4(_ s: String?) -> SIMD4<Double>? {
        guard let s else { return nil }
        let parts = s.split(whereSeparator: { $0.isWhitespace }).compactMap { Double($0) }
        guard parts.count >= 4 else { return nil }
        return SIMD4<Double>(parts[0], parts[1], parts[2], parts[3])
    }

    private func parseQuatWXYZ(_ s: String?) -> simd_quatd {
        guard let v = parseVec4(s) else { return simd_quatd(ix: 0, iy: 0, iz: 0, r: 1) }
        // MJCF stores quaternions as (w, x, y, z)
        return simd_normalize(simd_quatd(ix: v[1], iy: v[2], iz: v[3], r: v[0]))
    }

    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?, qualifiedName qName: String?, attributes: [String: String] = [:]) {
        switch elementName {
        case "asset":
            inAsset = true
        case "worldbody":
            inWorldbody = true
        case "default":
            var inherited = defaultStack.last ?? DefaultProps()
            if let cls = attributes["class"] {
                inherited.className = cls
            }
            defaultStack.append(inherited)
        case "mesh" where inAsset:
            if let file = attributes["file"] {
                let derivedName = attributes["name"] ?? URL(fileURLWithPath: file).deletingPathExtension().lastPathComponent
                let scale = parseVec3(attributes["scale"], default: SIMD3<Double>(1, 1, 1))
                meshes[derivedName] = MeshAsset(name: derivedName, file: file, scale: scale)
            }
        case "material" where inAsset:
            if let name = attributes["name"] {
                let rgba = parseVec4(attributes["rgba"]) ?? SIMD4<Double>(0.8, 0.8, 0.8, 1.0)
                let specular = Double(attributes["specular"] ?? "0.3") ?? 0.3
                let shininess = Double(attributes["shininess"] ?? "0.5") ?? 0.5
                materials[name] = MaterialAsset(name: name, rgba: rgba, specular: specular, shininess: shininess)
            }
        case "body" where inWorldbody:
            let name = attributes["name"] ?? "body"
            let pos = parseVec3(attributes["pos"], default: SIMD3<Double>(0, 0, 0))
            let quat = parseQuatWXYZ(attributes["quat"])
            let body = BodySpec(name: name, pos: pos, quat: quat)
            if let parent = bodyStack.last {
                parent.children.append(body)
            } else {
                worldBodyChildren.append(body)
            }
            bodyStack.append(body)
        case "joint" where inWorldbody && !bodyStack.isEmpty:
            let type = attributes["type"] ?? "hinge"
            if let name = attributes["name"], type != "free" {
                let axis = simd_normalize(parseVec3(attributes["axis"], default: SIMD3<Double>(0, 0, 1)))
                bodyStack.last?.joints.append(JointSpec(name: name, type: type, axis: axis))
            }
        case "geom":
            if !inWorldbody && !defaultStack.isEmpty {
                var cur = defaultStack[defaultStack.count - 1]
                if let v = attributes["contype"].flatMap(Int.init) { cur.contype = v }
                if let v = attributes["conaffinity"].flatMap(Int.init) { cur.conaffinity = v }
                if let v = attributes["group"].flatMap(Int.init) { cur.group = v }
                if let v = attributes["material"] { cur.material = v }
                if let v = parseVec4(attributes["rgba"]) { cur.rgba = v }
                if let v = attributes["type"] { cur.type = v }
                defaultStack[defaultStack.count - 1] = cur
            } else if inWorldbody, let body = bodyStack.last {
                let cls = attributes["class"]
                let def = defaultStack.last ?? DefaultProps()
                let pos = parseVec3(attributes["pos"], default: SIMD3<Double>(0, 0, 0))
                let quat = parseQuatWXYZ(attributes["quat"])
                let geom = GeomSpec(
                    name: attributes["name"],
                    className: cls ?? def.className,
                    type: attributes["type"] ?? def.type,
                    meshName: attributes["mesh"],
                    materialName: attributes["material"] ?? def.material,
                    rgba: parseVec4(attributes["rgba"]) ?? def.rgba,
                    pos: pos,
                    quat: quat,
                    contype: attributes["contype"].flatMap(Int.init) ?? def.contype,
                    conaffinity: attributes["conaffinity"].flatMap(Int.init) ?? def.conaffinity,
                    group: attributes["group"].flatMap(Int.init) ?? def.group
                )
                body.geoms.append(geom)
            }
        default:
            break
        }
    }

    func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName qName: String?) {
        switch elementName {
        case "asset":
            inAsset = false
        case "worldbody":
            inWorldbody = false
        case "default":
            if defaultStack.count > 1 {
                defaultStack.removeLast()
            }
        case "body" where inWorldbody:
            if !bodyStack.isEmpty {
                bodyStack.removeLast()
            }
        default:
            break
        }
    }
}

struct QuantKey: Hashable {
    let x: Int32
    let y: Int32
    let z: Int32

    init(_ v: SIMD3<Float>, scale: Float) {
        self.x = Int32((v.x * scale).rounded())
        self.y = Int32((v.y * scale).rounded())
        self.z = Int32((v.z * scale).rounded())
    }
}

struct VertexKey: Hashable {
    let pos: QuantKey
    let norm: QuantKey
}

struct Triangle {
    var v0: SIMD3<Float>
    var v1: SIMD3<Float>
    var v2: SIMD3<Float>
    var fn: SIMD3<Float>
}

func loadSTLMeshes(url: URL, scale: SIMD3<Double>) throws -> [Triangle] {
    let data = try Data(contentsOf: url)
    guard data.count >= 84 else {
        throw NSError(domain: "STL", code: 1, userInfo: [NSLocalizedDescriptionKey: "STL too short: \(url.lastPathComponent)"])
    }

    let triCount = data.withUnsafeBytes { raw -> Int in
        let ptr = raw.baseAddress!.advanced(by: 80)
        return Int(ptr.loadUnaligned(as: UInt32.self).littleEndian)
    }

    let expectedSize = 84 + triCount * 50
    guard data.count == expectedSize || data.count == expectedSize + 1 else {
        throw NSError(domain: "STL", code: 2, userInfo: [NSLocalizedDescriptionKey: "Unexpected STL byte size in \(url.lastPathComponent): \(data.count) vs \(expectedSize)"])
    }

    let s = SIMD3<Float>(Float(scale.x), Float(scale.y), Float(scale.z))
    var tris: [Triangle] = []
    tris.reserveCapacity(triCount)

    data.withUnsafeBytes { raw in
        let base = raw.baseAddress!
        for i in 0..<triCount {
            let off = 84 + i * 50
            func readVec3(_ byteOffset: Int) -> SIMD3<Float> {
                let p = base.advanced(by: byteOffset)
                let x = Float(bitPattern: p.loadUnaligned(as: UInt32.self).littleEndian)
                let y = Float(bitPattern: p.advanced(by: 4).loadUnaligned(as: UInt32.self).littleEndian)
                let z = Float(bitPattern: p.advanced(by: 8).loadUnaligned(as: UInt32.self).littleEndian)
                return SIMD3<Float>(x, y, z) * s
            }
            let v0 = readVec3(off + 12)
            let v1 = readVec3(off + 24)
            let v2 = readVec3(off + 36)
            let e1 = v1 - v0
            let e2 = v2 - v0
            let crossV = simd_cross(e1, e2)
            let len = simd_length(crossV)
            if len > 1e-10 {
                tris.append(Triangle(v0: v0, v1: v1, v2: v2, fn: crossV / len))
            }
        }
    }
    return tris
}

func buildCreasedGeometry(from tris: [Triangle], creaseDegrees: Float = 36.0) -> (geometry: SCNGeometry, localVerts: [SIMD3<Float>]) {
    let cosThreshold = cos(creaseDegrees * .pi / 180.0)
    let weldScale: Float = 10_000.0 // 0.1 mm

    // Map quantized position -> list of (triIndex, faceNormal, angleWeight)
    var incident: [QuantKey: [(triIdx: Int, corner: Int, fn: SIMD3<Float>, weight: Float)]] = [:]
    incident.reserveCapacity(tris.count)

    func cornerAngle(_ a: SIMD3<Float>, _ b: SIMD3<Float>, _ c: SIMD3<Float>) -> Float {
        let ab = simd_normalize(b - a)
        let ac = simd_normalize(c - a)
        let d = max(-1.0 as Float, min(1.0 as Float, simd_dot(ab, ac)))
        return max(0.01, acos(d))
    }

    for (idx, t) in tris.enumerated() {
        let w0 = cornerAngle(t.v0, t.v1, t.v2)
        let w1 = cornerAngle(t.v1, t.v2, t.v0)
        let w2 = cornerAngle(t.v2, t.v0, t.v1)
        incident[QuantKey(t.v0, scale: weldScale), default: []].append((idx, 0, t.fn, w0))
        incident[QuantKey(t.v1, scale: weldScale), default: []].append((idx, 1, t.fn, w1))
        incident[QuantKey(t.v2, scale: weldScale), default: []].append((idx, 2, t.fn, w2))
    }

    var uniqueVerts: [SIMD3<Float>] = []
    var uniqueNorms: [SIMD3<Float>] = []
    var vertMap: [VertexKey: UInt32] = [:]
    var indices: [UInt32] = []
    indices.reserveCapacity(tris.count * 3)

    let normScale: Float = 100.0

    for t in tris {
        let corners = [t.v0, t.v1, t.v2]
        for cornerPos in corners {
            let pKey = QuantKey(cornerPos, scale: weldScale)
            var accum = SIMD3<Float>(repeating: 0)
            if let list = incident[pKey] {
                for item in list {
                    if simd_dot(t.fn, item.fn) >= cosThreshold {
                        accum += item.fn * item.weight
                    }
                }
            }
            let len = simd_length(accum)
            let smoothed = len > 1e-6 ? (accum / len) : t.fn
            let nKey = QuantKey(smoothed, scale: normScale)
            let vKey = VertexKey(pos: pKey, norm: nKey)
            if let existing = vertMap[vKey] {
                indices.append(existing)
            } else {
                let newIdx = UInt32(uniqueVerts.count)
                vertMap[vKey] = newIdx
                uniqueVerts.append(cornerPos)
                uniqueNorms.append(smoothed)
                indices.append(newIdx)
            }
        }
    }

    let posData = uniqueVerts.withUnsafeBytes { Data($0) }
    let normData = uniqueNorms.withUnsafeBytes { Data($0) }

    let posSource = SCNGeometrySource(
        data: posData,
        semantic: .vertex,
        vectorCount: uniqueVerts.count,
        usesFloatComponents: true,
        componentsPerVector: 3,
        bytesPerComponent: MemoryLayout<Float>.size,
        dataOffset: 0,
        dataStride: MemoryLayout<SIMD3<Float>>.stride
    )
    let normSource = SCNGeometrySource(
        data: normData,
        semantic: .normal,
        vectorCount: uniqueNorms.count,
        usesFloatComponents: true,
        componentsPerVector: 3,
        bytesPerComponent: MemoryLayout<Float>.size,
        dataOffset: 0,
        dataStride: MemoryLayout<SIMD3<Float>>.stride
    )

    let element: SCNGeometryElement
    if uniqueVerts.count <= Int(UInt16.max) {
        let shortIndices = indices.map { UInt16($0) }
        let idxData = shortIndices.withUnsafeBytes { Data($0) }
        element = SCNGeometryElement(
            data: idxData,
            primitiveType: .triangles,
            primitiveCount: tris.count,
            bytesPerIndex: MemoryLayout<UInt16>.size
        )
    } else {
        let idxData = indices.withUnsafeBytes { Data($0) }
        element = SCNGeometryElement(
            data: idxData,
            primitiveType: .triangles,
            primitiveCount: tris.count,
            bytesPerIndex: MemoryLayout<UInt32>.size
        )
    }

    let geometry = SCNGeometry(sources: [posSource, normSource], elements: [element])
    return (geometry, uniqueVerts)
}

func makeSimdQuatf(_ q: simd_quatd) -> simd_quatf {
    let n = simd_normalize(q)
    return simd_quatf(ix: Float(n.imag.x), iy: Float(n.imag.y), iz: Float(n.imag.z), r: Float(n.real))
}

// MARK: - Main Execution

let cliArgs = Array(CommandLine.arguments.dropFirst())
let rawRobotDir = cliArgs.first ?? ProcessInfo.processInfo.environment["MICRODUCK_RL_ROBOT_DIR"]
guard let robotDirPath = rawRobotDir, !robotDirPath.isEmpty else {
    fputs("Usage: swift -O scripts/build-microduck-scn.swift <path-to-microduck-robot-dir> [output.scn]\n", stderr)
    exit(1)
}

let robotDirURL = URL(fileURLWithPath: robotDirPath, isDirectory: true)
let robotXMLURL = robotDirURL.appendingPathComponent("robot_walk.xml")
let assetsDir = robotDirURL.appendingPathComponent("assets", isDirectory: true)
let defaultOutputURL = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent()
    .deletingLastPathComponent()
    .appendingPathComponent("ios/QuackDeck/Resources/MicroduckReal.scn")
let outputURL = cliArgs.count >= 2 ? URL(fileURLWithPath: cliArgs[1]) : defaultOutputURL

let parser = MJCFParser()
try parser.parse(url: robotXMLURL)

print("Parsed \(parser.meshes.count) mesh assets, \(parser.materials.count) materials, \(parser.worldBodyChildren.count) root bodies.")

// Standing DEFAULT_POSITION from pollen-robotics/microduck duck-control/src/model.rs
let defaultJointPositions: [String: Double] = [
    "left_hip_yaw": 0.0,
    "left_hip_roll": -0.0873,
    "left_hip_pitch": -0.4579,
    "left_knee": -0.0049,
    "left_ankle": 0.4530,
    "neck_pitch": 0.3491,
    "head_pitch": 0.3491,
    "head_yaw": 0.0,
    "head_roll": 0.0,
    "mouth": 0.0,
    "right_hip_yaw": 0.0,
    "right_hip_roll": 0.0873,
    "right_hip_pitch": 0.4579,
    "right_knee": 0.0049,
    "right_ankle": -0.4530,
]

// Exact 15 xl330 document-order mapping to servo IDs (validated against body name)
let orderedServoMapping: [(id: UInt8, expectedBody: String, jointName: String)] = [
    (20, "trunk_base", "left_hip_yaw"),
    (10, "trunk_base", "right_hip_yaw"),
    (21, "yaw2roll", "left_hip_roll"),
    (23, "upper_leg_left", "left_knee"),
    (22, "upper_leg_left", "left_hip_pitch"),
    (24, "leg", "left_ankle"),
    (30, "neck", "neck_pitch"),
    (31, "neck", "head_pitch"),
    (32, "yaw_roll_motion", "head_yaw"),
    (34, "jaw_soft", "mouth"),
    (33, "jaw_soft", "head_roll"),
    (11, "bearing_roll", "right_hip_roll"),
    (13, "upper_leg_right", "right_knee"),
    (12, "upper_leg_right", "right_hip_pitch"),
    (14, "leg_2", "right_ankle"),
]

let innerMeshes: Set<String> = [
    "np_f970",
    "power_support",
    "banana_pcb_locker",
    "motor_support",
    "pcb__raspberry_pi_zero_2_w",
    "elec_rpi_robot_hat_pcb",
    "speaker",
    "seeed_bearing__configuration__22x16x4",
    "seeed_bearing__configuration_default",
]

var geometryCache: [String: (geometry: SCNGeometry, localVerts: [SIMD3<Float>])] = [:]

func cachedGeometry(for meshName: String) throws -> (geometry: SCNGeometry, localVerts: [SIMD3<Float>]) {
    if let hit = geometryCache[meshName] {
        return hit
    }
    guard let asset = parser.meshes[meshName] else {
        throw NSError(domain: "Builder", code: 10, userInfo: [NSLocalizedDescriptionKey: "Missing mesh asset '\(meshName)'"])
    }
    let stlURL = assetsDir.appendingPathComponent(asset.file)
    let tris = try loadSTLMeshes(url: stlURL, scale: asset.scale)
    let built = buildCreasedGeometry(from: tris, creaseDegrees: 36.0)
    geometryCache[meshName] = built
    return built
}

let scene = SCNScene()
let containerNode = SCNNode()
containerNode.name = "microduck_root"
scene.rootNode.addChildNode(containerNode)

// Convert MJCF (+X fwd, +Y left, +Z up) -> SceneKit (+Z fwd, +X left, +Y up)
let orientNode = SCNNode()
orientNode.name = "mjcf_to_scenekit"
let mjcfRot = simd_quatd(angle: -.pi / 2.0, axis: SIMD3<Double>(0, 1, 0))
    * simd_quatd(angle: -.pi / 2.0, axis: SIMD3<Double>(1, 0, 0))
orientNode.simdOrientation = makeSimdQuatf(mjcfRot)
containerNode.addChildNode(orientNode)

var xl330Index = 0
var seenGeoms: Set<String> = []
var innerCount: [String: Int] = [:]
var shellCount: [String: Int] = [:]
var allVertWorldTargets: [(node: SCNNode, verts: [SIMD3<Float>])] = []
var totalGeomsPlaced = 0

func makeMaterial(for geom: GeomSpec, isServo: Bool) -> SCNMaterial {
    let mat = SCNMaterial()
    mat.lightingModel = .physicallyBased
    mat.isDoubleSided = false

    let rgba: SIMD4<Double>
    if let explicit = geom.rgba {
        rgba = explicit
    } else if let matName = geom.materialName, let matAsset = parser.materials[matName] {
        rgba = matAsset.rgba
    } else {
        rgba = SIMD4<Double>(0.85, 0.85, 0.88, 1.0)
    }

    let color = NSColor(
        calibratedRed: CGFloat(rgba[0]),
        green: CGFloat(rgba[1]),
        blue: CGFloat(rgba[2]),
        alpha: CGFloat(rgba[3])
    )
    mat.diffuse.contents = color
    if isServo {
        mat.roughness.contents = NSNumber(value: 0.42)
        mat.metalness.contents = NSNumber(value: 0.12)
    } else {
        mat.roughness.contents = NSNumber(value: 0.55)
        mat.metalness.contents = NSNumber(value: 0.08)
    }
    return mat
}

func buildNodeTree(from body: BodySpec, parent: SCNNode) throws {
    let node = SCNNode()
    node.name = "body_\(body.name)"
    node.simdPosition = SIMD3<Float>(Float(body.pos.x), Float(body.pos.y), Float(body.pos.z))

    var orientation = body.quat
    for joint in body.joints {
        let angle = defaultJointPositions[joint.name] ?? 0.0
        if abs(angle) > 1e-9 {
            orientation = orientation * simd_quatd(angle: angle, axis: joint.axis)
        }
    }
    node.simdOrientation = makeSimdQuatf(orientation)
    parent.addChildNode(node)

    for geom in body.geoms {
        guard let meshName = geom.meshName else { continue }

        // Never include any ribbon cable if any variant ever appeared
        if meshName.localizedCaseInsensitiveContains("ribbon") || meshName.localizedCaseInsensitiveContains("cable") {
            continue
        }

        // Skip collision-only geoms (keep only visual geoms; robot_walk.xml sets class="visual" or contype=0/conaffinity=0)
        if geom.className == "collision" || ((geom.contype ?? 0) != 0 && (geom.conaffinity ?? 0) != 0) {
            continue
        }

        // Deduplicate identical (body, mesh, pos, quat) pairs
        let dedupKey = String(
            format: "%@|%@|%.4f,%.4f,%.4f|%.4f,%.4f,%.4f,%.4f",
            body.name, meshName,
            geom.pos.x, geom.pos.y, geom.pos.z,
            geom.quat.imag.x, geom.quat.imag.y, geom.quat.imag.z, geom.quat.real
        )
        if !seenGeoms.insert(dedupKey).inserted {
            continue
        }

        let built = try cachedGeometry(for: meshName)
        let clonedGeometry = built.geometry.copy() as! SCNGeometry
        let isServo = (meshName == "xl330")
        clonedGeometry.materials = [makeMaterial(for: geom, isServo: isServo)]

        let geomNode = SCNNode(geometry: clonedGeometry)
        geomNode.simdPosition = SIMD3<Float>(Float(geom.pos.x), Float(geom.pos.y), Float(geom.pos.z))
        geomNode.simdOrientation = makeSimdQuatf(geom.quat)

        if isServo {
            guard xl330Index < orderedServoMapping.count else {
                throw NSError(domain: "Builder", code: 20, userInfo: [NSLocalizedDescriptionKey: "Found more than 15 xl330 geoms!"])
            }
            let expected = orderedServoMapping[xl330Index]
            guard body.name == expected.expectedBody else {
                throw NSError(
                    domain: "Builder",
                    code: 21,
                    userInfo: [NSLocalizedDescriptionKey: "Servo #\(xl330Index) expected body '\(expected.expectedBody)', got '\(body.name)'"]
                )
            }
            geomNode.name = "servo_\(expected.id)"
            xl330Index += 1
        } else if innerMeshes.contains(meshName) {
            let n = (innerCount[meshName] ?? 0) + 1
            innerCount[meshName] = n
            geomNode.name = n == 1 ? "inner_\(meshName)" : "inner_\(meshName)_\(n)"
        } else {
            let n = (shellCount[meshName] ?? 0) + 1
            shellCount[meshName] = n
            geomNode.name = n == 1 ? "shell_\(meshName)" : "shell_\(meshName)_\(n)"
        }

        node.addChildNode(geomNode)
        allVertWorldTargets.append((geomNode, built.localVerts))
        totalGeomsPlaced += 1
    }

    for child in body.children {
        try buildNodeTree(from: child, parent: node)
    }
}

for rootBody in parser.worldBodyChildren {
    try buildNodeTree(from: rootBody, parent: orientNode)
}

guard xl330Index == 15 else {
    throw NSError(domain: "Builder", code: 22, userInfo: [NSLocalizedDescriptionKey: "Expected 15 xl330 servos, found \(xl330Index)"])
}

// Compute exact world bounding box to center X/Z and rest feet at Y = 0
var minV = SIMD3<Float>(repeating: .greatestFiniteMagnitude)
var maxV = SIMD3<Float>(repeating: -.greatestFiniteMagnitude)

for (node, verts) in allVertWorldTargets {
    let m = node.simdWorldTransform
    for v in verts {
        let w4 = m * SIMD4<Float>(v.x, v.y, v.z, 1.0)
        let w = SIMD3<Float>(w4.x, w4.y, w4.z)
        minV = simd_min(minV, w)
        maxV = simd_max(maxV, w)
    }
}

let centerX = (minV.x + maxV.x) * 0.5
let centerZ = (minV.z + maxV.z) * 0.5
containerNode.simdPosition = SIMD3<Float>(-centerX, -minV.y, -centerZ)

// Verify world positions of key servos after grounding
print(String(format: "Grounded bounds: X[%.4f..%.4f] Y[0..%.4f] Z[%.4f..%.4f] (H=%.1f mm)",
             minV.x - centerX, maxV.x - centerX, maxV.y - minV.y, minV.z - centerZ, maxV.z - centerZ,
             (maxV.y - minV.y) * 1000.0))

for id in [10, 13, 14, 20, 23, 24, 30, 31, 34] {
    if let n = scene.rootNode.childNode(withName: "servo_\(id)", recursively: true) {
        let p = n.simdWorldPosition
        print(String(format: "  servo_%d -> (x=%+.4f, y=%+.4f, z=%+.4f)", id, p.x, p.y, p.z))
    }
}

for part in ["shell_face_part", "shell_jaw", "shell_foot_left", "shell_foot_right", "shell_top_head_shell"] {
    if let n = scene.rootNode.childNode(withName: part, recursively: true),
       let built = geometryCache[String(part.dropFirst("shell_".count))] {
        let m = n.simdWorldTransform
        var avg = SIMD3<Float>(repeating: 0)
        for v in built.localVerts {
            let w = m * SIMD4<Float>(v.x, v.y, v.z, 1.0)
            avg += SIMD3<Float>(w.x, w.y, w.z)
        }
        avg /= Float(max(1, built.localVerts.count))
        print(String(format: "  %@ center -> (x=%+.4f, y=%+.4f, z=%+.4f)", part, avg.x, avg.y, avg.z))
    }
}

try FileManager.default.createDirectory(at: outputURL.deletingLastPathComponent(), withIntermediateDirectories: true)
let ok = scene.write(to: outputURL, options: nil, delegate: nil, progressHandler: nil)
guard ok else {
    throw NSError(domain: "Builder", code: 30, userInfo: [NSLocalizedDescriptionKey: "SCNScene.write failed for \(outputURL.path)"])
}

let attrs = try FileManager.default.attributesOfItem(atPath: outputURL.path)
let bytes = (attrs[.size] as? NSNumber)?.intValue ?? 0
print(String(format: "Wrote %@ (%.2f MB, %d visual geoms, %d unique STL meshes, 15 servo nodes)",
             outputURL.path, Double(bytes) / (1024.0 * 1024.0), totalGeomsPlaced, geometryCache.count))
