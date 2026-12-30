import CoreGraphics
import CoreImage
import CoreText
import Foundation
import Vision

// MARK: - Solver Report & Output Types

public enum ArtboardRule: String, Codable, Sendable {
    case R1
    case R2
    case R3
    case R4
}

public struct ArtboardSolverChange: Codable, Sendable, Equatable {
    public let rule: ArtboardRule
    public let nodeId: String
    public let action: String
    public let detail: String
    public let dx: Double?
    public let dy: Double?
    public let fromValue: String?
    public let toValue: String?

    public init(
        rule: ArtboardRule,
        nodeId: String,
        action: String,
        detail: String,
        dx: Double? = nil,
        dy: Double? = nil,
        fromValue: String? = nil,
        toValue: String? = nil
    ) {
        self.rule = rule
        self.nodeId = nodeId
        self.action = action
        self.detail = detail
        self.dx = dx
        self.dy = dy
        self.fromValue = fromValue
        self.toValue = toValue
    }
}

public struct ArtboardSolverViolation: Codable, Sendable, Equatable {
    public let rule: ArtboardRule
    public let nodeId: String
    public let message: String

    public init(rule: ArtboardRule, nodeId: String, message: String) {
        self.rule = rule
        self.nodeId = nodeId
        self.message = message
    }
}

public struct ArtboardProtectedFaceZone: Sendable, Equatable {
    public let canvasRect: CGRect
    public let photoLabel: String
    public let asset: String
    public let kind: ArtboardFaceKind
    public let isMinor: Bool

    public init(
        canvasRect: CGRect,
        photoLabel: String,
        asset: String,
        kind: ArtboardFaceKind,
        isMinor: Bool
    ) {
        self.canvasRect = canvasRect
        self.photoLabel = photoLabel
        self.asset = asset
        self.kind = kind
        self.isMinor = isMinor
    }
}

public struct ArtboardSolverResult: Sendable {
    public let document: ArtboardDocument
    public let exportScale: Double
    public let changes: [ArtboardSolverChange]
    public let unresolvedViolations: [ArtboardSolverViolation]
    public let fontFallbacks: [String]
    public let protectedFaceCount: Int
    public let protectedFaceZones: [ArtboardProtectedFaceZone]
    public let redrawRecommended: Bool
    /// Keyed by flattened node path key (e.g. "0" or "2.3") or photo.id -> crop rect in source pixelSize space.
    public let photoCrops: [String: CGRect]

    public var isClean: Bool { unresolvedViolations.isEmpty }
}

// MARK: - Deterministic Physics Solver (R1 - R4)

public enum ArtboardConstraintSolver {
    /// Optional Vision detector for real device photos when pre-annotated face boxes are not provided.
    public static func detectFacesWithVision(cgImage: CGImage) -> [ArtboardFaceBox] {
        var results: [ArtboardFaceBox] = []
        let handler = VNImageRequestHandler(cgImage: cgImage, orientation: .up, options: [:])

        let faceRequest = VNDetectFaceRectanglesRequest()
        let animalRequest = VNRecognizeAnimalsRequest()
        try? handler.perform([faceRequest, animalRequest])

        func clampedVisionBox(_ bb: CGRect) -> [Double]? {
            let x0 = max(0.0, min(1.0, Double(bb.origin.x)))
            let x1 = max(x0, min(1.0, Double(bb.origin.x + bb.size.width)))
            let rawTopY = Double(1.0 - bb.origin.y - bb.size.height)
            let y0 = max(0.0, min(1.0, rawTopY))
            let y1 = max(y0, min(1.0, rawTopY + Double(bb.size.height)))
            let w = x1 - x0
            let h = y1 - y0
            guard w >= 0.01 && h >= 0.01 else { return nil }
            return [x0, y0, w, h]
        }

        if let faceObs = faceRequest.results {
            for obs in faceObs {
                guard let box = clampedVisionBox(obs.boundingBox) else { continue }
                let isMinor = box[2] < 0.06 && box[3] < 0.06
                results.append(ArtboardFaceBox(
                    box: box,
                    kind: .human,
                    minor: isMinor ? true : nil,
                    note: "Vision face"
                ))
            }
        }
        if let animalObs = animalRequest.results {
            for obs in animalObs {
                guard let box = clampedVisionBox(obs.boundingBox) else { continue }
                results.append(ArtboardFaceBox(
                    box: box,
                    kind: .pet,
                    minor: nil,
                    note: "Vision pet"
                ))
            }
        }
        return results
    }

    /// Runs deterministic R1 -> R3 -> R2 -> R4 physics passes (up to 3 convergence iterations).
    public static func solve(
        document inputDoc: ArtboardDocument,
        assets: [String: ArtboardAssetMeta],
        imageProvider: ((String) -> CGImage?)? = nil,
        bindContext: ArtboardBindContext = .empty,
        initialExportScale: Double = 1.0,
        allowPlaceholderFallback: Bool = true,
        allowAutoBadge: Bool = true
    ) -> ArtboardSolverResult {
        var doc = inputDoc
        var exportScale = max(0.9, initialExportScale)
        var allChanges: [ArtboardSolverChange] = []
        var unresolved: [ArtboardSolverViolation] = []
        var fontFallbacksSet = Set<String>()
        var redrawRecommended = false
        var latestPhotoCrops: [String: CGRect] = [:]
        var latestProtectedZones: [ProtectedFaceZone] = []

        for _ in 0..<3 {
            let changeCountBefore = allChanges.count
            unresolved = []

            // Flatten current document tree with index paths into doc.nodes
            let flat = flattenDocument(doc)

            // ---- R1: Safe photo slots, aspect-preserving crop, no upscaling, faces inside mask/clip
            let r1 = runR1Pass(
                doc: &doc,
                flat: flat,
                assets: assets,
                imageProvider: imageProvider,
                allowPlaceholderFallback: allowPlaceholderFallback,
                exportScale: &exportScale,
                changes: &allChanges,
                violations: &unresolved
            )
            latestPhotoCrops = r1.crops
            latestProtectedZones = r1.protectedZones

            // Strip orphaned topScrim/bottomScrim over exposed light paper AFTER R1 finishes (safe against index drift)
            stripOrphanedEdgeScrimsOnLightPaper(doc: &doc, changes: &allChanges)

            // Re-flatten after any R1 mutation
            let flatAfterR1 = flattenDocument(doc)

            // ---- R3: Core Text true measurement & overflow/glyph fallback repair
            runR3Pass(
                doc: &doc,
                flat: flatAfterR1,
                protectedZones: r1.protectedZones,
                bindContext: bindContext,
                changes: &allChanges,
                violations: &unresolved,
                fontFallbacks: &fontFallbacksSet,
                redrawRecommended: &redrawRecommended
            )

            // Re-flatten after R3
            let flatAfterR3 = flattenDocument(doc)

            // ---- R2: Face & pet safe-box avoidance (SAT collision + 8-dir minimal translation / scale)
            runR2Pass(
                doc: &doc,
                flat: flatAfterR3,
                protectedZones: r1.protectedZones,
                changes: &allChanges,
                violations: &unresolved,
                redrawRecommended: &redrawRecommended
            )

            // Re-flatten after R2
            let flatAfterR2 = flattenDocument(doc)

            // ---- R4: OKLCH / WCAG contrast floor (4.5:1 body, 3.0:1 headline/large)
            runR4Pass(
                doc: &doc,
                flat: flatAfterR2,
                assets: assets,
                photoCrops: latestPhotoCrops,
                imageProvider: imageProvider,
                allowAutoBadge: allowAutoBadge,
                changes: &allChanges,
                violations: &unresolved
            )

            if allChanges.count == changeCountBefore {
                break
            }
        }

        let publicProtectedZones: [ArtboardProtectedFaceZone] = latestProtectedZones.compactMap { zone in
            guard let bbox = polygonBoundingBox(zone.polygon), bbox.width > 1, bbox.height > 1 else {
                return nil
            }
            return ArtboardProtectedFaceZone(
                canvasRect: bbox,
                photoLabel: zone.photoLabel,
                asset: zone.asset,
                kind: zone.kind,
                isMinor: zone.isMinor
            )
        }

        return ArtboardSolverResult(
            document: doc,
            exportScale: exportScale,
            changes: allChanges,
            unresolvedViolations: unresolved,
            fontFallbacks: Array(fontFallbacksSet).sorted(),
            protectedFaceCount: latestProtectedZones.count,
            protectedFaceZones: publicProtectedZones,
            redrawRecommended: redrawRecommended,
            photoCrops: latestPhotoCrops
        )
    }

    // MARK: - Shared Deterministic Crop Computation (Used by Both Solver & Native Renderer)

    /// Resolves the actual drawn image rect inside `window`.
    /// For `.fitWhole`, fits the full source photo cleanly inside `window` via aspect-fit (zero cropping).
    public static func resolvedPhotoDrawWindow(
        photo: ArtboardPhotoNode,
        asset: ArtboardAssetMeta,
        window: CGRect
    ) -> CGRect {
        guard photo.cropIntent == .fitWhole else { return window }
        let pw = max(1.0, asset.cgPixelSize.width)
        let ph = max(1.0, asset.cgPixelSize.height)
        let fitScale = min(window.width / pw, window.height / ph)
        let drawW = pw * fitScale
        let drawH = ph * fitScale
        return CGRect(
            x: window.minX + (window.width - drawW) * 0.5,
            y: window.minY + (window.height - drawH) * 0.5,
            width: drawW,
            height: drawH
        )
    }

    public static func computeCropRect(
        photo: ArtboardPhotoNode,
        asset: ArtboardAssetMeta
    ) -> (crop: CGRect, facesOverflowed: Bool) {
        let W = Double(asset.cgPixelSize.width)
        let H = Double(asset.cgPixelSize.height)
        if photo.cropIntent == .fitWhole {
            return (CGRect(x: 0, y: 0, width: W, height: H), false)
        }
        let (win, _) = ArtboardMaskGeometry.photoWindow(for: photo)
        let aspect = max(0.05, Double(win.width / max(1, win.height)))

        var cw: Double
        var ch: Double
        if W / H > aspect {
            ch = H
            cw = H * aspect
        } else {
            cw = W
            ch = W / aspect
        }
        let zoom = max(1.0, min(4.0, photo.zoom ?? 1.0))
        cw /= zoom
        ch /= zoom

        let majorFaces = asset.faces.filter { !$0.isMinor }
        var unionBox: CGRect?
        var facesOverflowed = false
        var center = CGPoint(x: W * 0.5, y: H * 0.5)

        if photo.cropIntent == .keepAllFaces && !majorFaces.isEmpty {
            var minX = Double.greatestFiniteMagnitude
            var minY = Double.greatestFiniteMagnitude
            var maxX = -Double.greatestFiniteMagnitude
            var maxY = -Double.greatestFiniteMagnitude
            var rawMinY = Double.greatestFiniteMagnitude
            var rawMaxY = -Double.greatestFiniteMagnitude
            for f in majorFaces {
                let r = f.normalizedRect
                let fx = Double(r.minX) * W
                let fy = Double(r.minY) * H
                let fw = Double(r.width) * W
                let fh = Double(r.height) * H
                // Physiological asymmetric protection: hair crown (+0.38 fh), chin/neck/collarbone (+0.52 fh), sides (+0.22 fw)
                minX = min(minX, fx - 0.22 * fw)
                minY = min(minY, fy - 0.38 * fh)
                maxX = max(maxX, fx + 1.22 * fw)
                maxY = max(maxY, fy + 1.52 * fh)
                rawMinY = min(rawMinY, fy)
                rawMaxY = max(rawMaxY, fy + fh)
            }
            let u0x = max(0, minX)
            let u0y = max(0, minY)
            let u1x = min(W, maxX)
            let u1y = min(H, maxY)
            let u = CGRect(x: u0x, y: u0y, width: max(1, u1x - u0x), height: max(1, u1y - u0y))
            unionBox = u
            if Double(u.width) > cw + 0.5 || Double(u.height) > ch + 0.5 {
                facesOverflowed = true
            }
            let rawFaceMidY = (rawMinY + rawMaxY) * 0.5
            let rawFaceSpanH = max(1.0, rawMaxY - rawMinY)
            // When vertical headroom is comfortable, place face visual center at golden upper-third (0.395 from top)
            // instead of mechanical 0.50 passport centering.
            if rawFaceSpanH <= ch * 0.55 && Double(u.height) <= ch * 0.92 {
                let goldenCenterY = rawFaceMidY + (0.50 - 0.395) * ch
                center = CGPoint(x: u.midX, y: goldenCenterY)
            } else {
                center = CGPoint(x: u.midX, y: u.midY)
            }
        } else if (photo.cropIntent == .salientCenter || photo.cropIntent == .keepAllFaces),
                  let firstSalient = asset.salient.first
        {
            let r = firstSalient.normalizedRect
            center = CGPoint(
                x: (Double(r.minX) + Double(r.width) * 0.5) * W,
                y: (Double(r.minY) + Double(r.height) * 0.5) * H
            )
        }

        if let focus = photo.focus {
            center = CGPoint(x: min(1.0, max(0.0, focus.x)) * W, y: min(1.0, max(0.0, focus.y)) * H)
        }

        var cx = min(max(Double(center.x) - cw * 0.5, 0), max(0, W - cw))
        var cy = min(max(Double(center.y) - ch * 0.5, 0), max(0, H - ch))

        if let u = unionBox {
            if Double(u.minX) < cx { cx = Double(u.minX) }
            if Double(u.maxX) > cx + cw { cx = Double(u.maxX) - cw }
            // Check bottom chin margin first, then hair crown top margin second so crown protection wins if tight
            if Double(u.maxY) > cy + ch { cy = Double(u.maxY) - ch }
            if Double(u.minY) < cy { cy = Double(u.minY) }
            cx = min(max(cx, 0), max(0, W - cw))
            cy = min(max(cy, 0), max(0, H - ch))
        }

        return (CGRect(x: cx, y: cy, width: cw, height: ch), facesOverflowed)
    }

    // MARK: - Internal Tree Flattening & Geometry Helpers

    struct FlattenedItem {
        let node: ArtboardNode
        let path: [Int] // Index path into doc.nodes (empty if inside symbol expansion)
        let transform: CGAffineTransform
        let opacity: Double
        let inSymbol: String?
        let currentColor: String?
        let z: Int
        let clips: [[[CGPoint]]] // Canvas-space polygons from ancestor group.clip
    }

    struct ProtectedFaceZone {
        let z: Int
        let polygon: [CGPoint]
        let photoLabel: String
        let asset: String
        let isMinor: Bool
        let kind: ArtboardFaceKind
    }

    private static func pathKey(_ path: [Int]) -> String {
        path.map(String.init).joined(separator: ".")
    }

    private static func ownTransform(for node: ArtboardNode) -> CGAffineTransform {
        switch node {
        case .group(let g):
            let tx = CGFloat(g.x ?? 0)
            let ty = CGFloat(g.y ?? 0)
            let rad = CGFloat((g.rotate ?? 0) * .pi / 180.0)
            let sc = CGFloat(g.scale ?? 1.0)
            return CGAffineTransform.identity
                .translatedBy(x: tx, y: ty)
                .rotated(by: rad)
                .scaledBy(x: sc, y: sc)
        case .use(let u):
            let rad = CGFloat((u.rotate ?? 0) * .pi / 180.0)
            let sc = CGFloat(u.scale ?? 1.0)
            return CGAffineTransform.identity
                .translatedBy(x: CGFloat(u.x), y: CGFloat(u.y))
                .rotated(by: rad)
                .scaledBy(x: sc, y: sc)
        default:
            let deg = node.rotate
            guard abs(deg) > 1e-6 else { return .identity }
            let box: CGRect
            if case .text(let t) = node {
                box = CGRect(x: t.x, y: t.y, width: t.w, height: t.h)
            } else {
                box = leafLocalBBox(for: node)
            }
            let cx = box.midX
            let cy = box.midY
            let rad = CGFloat(deg * .pi / 180.0)
            return CGAffineTransform.identity
                .translatedBy(x: cx, y: cy)
                .rotated(by: rad)
                .translatedBy(x: -cx, y: -cy)
        }
    }

    static func leafLocalBBox(for node: ArtboardNode) -> CGRect {
        switch node {
        case .rect(let r):
            return CGRect(x: r.x, y: r.y, width: r.w, height: r.h)
        case .photo(let p):
            return CGRect(x: p.x, y: p.y, width: p.w, height: p.h)
        case .text(let t):
            let px = t.badge != nil ? (t.badge?.padX ?? 16) : 0
            let py = t.badge != nil ? (t.badge?.padY ?? 8) : 0
            return CGRect(x: t.x - px, y: t.y - py, width: t.w + 2 * px, height: t.h + 2 * py)
        case .ellipse(let e):
            return CGRect(x: e.cx - e.rx, y: e.cy - e.ry, width: 2 * e.rx, height: 2 * e.ry)
        case .line(let l):
            let sw = (l.strokeWidth ?? 1) * 0.5
            let x0 = min(l.x1, l.x2)
            let x1 = max(l.x1, l.x2)
            let y0 = min(l.y1, l.y2)
            let y1 = max(l.y1, l.y2)
            return CGRect(x: x0 - sw, y: y0 - sw, width: max(1, x1 - x0 + 2 * sw), height: max(1, y1 - y0 + 2 * sw))
        case .path(let p):
            guard let parsed = try? ArtboardSVGPathParser.parse(p.d), !parsed.points.isEmpty else {
                return .zero
            }
            let sw = (p.stroke != nil && p.stroke != "none") ? (p.strokeWidth ?? 0) * 0.5 : 0
            let xs = parsed.points.map(\.x)
            let ys = parsed.points.map(\.y)
            let minX = (xs.min() ?? 0) - CGFloat(sw)
            let maxX = (xs.max() ?? 0) + CGFloat(sw)
            let minY = (ys.min() ?? 0) - CGFloat(sw)
            let maxY = (ys.max() ?? 0) + CGFloat(sw)
            return CGRect(x: minX, y: minY, width: max(1, maxX - minX), height: max(1, maxY - minY))
        case .group, .use:
            return .zero
        }
    }

    private static func flattenDocument(_ doc: ArtboardDocument) -> [FlattenedItem] {
        var out: [FlattenedItem] = []

        func walk(
            nodes: [ArtboardNode],
            parentPath: [Int],
            parentTransform: CGAffineTransform,
            parentOpacity: Double,
            inSymbol: String?,
            currentColor: String?,
            clips: [[[CGPoint]]]
        ) {
            for (idx, node) in nodes.enumerated() {
                let myPath = inSymbol == nil ? (parentPath + [idx]) : parentPath
                let local = ownTransform(for: node)
                let combined = local.concatenating(parentTransform)
                let op = parentOpacity * node.opacity

                switch node {
                case .group(let g):
                    var nextClips = clips
                    if let clipD = g.clip, let parsed = try? ArtboardSVGPathParser.parse(clipD) {
                        let mappedPolys = parsed.polygons.map { poly in
                            poly.map { $0.applying(combined) }
                        }
                        if !mappedPolys.isEmpty {
                            nextClips.append(mappedPolys)
                        }
                    }
                    walk(
                        nodes: g.children,
                        parentPath: myPath,
                        parentTransform: combined,
                        parentOpacity: op,
                        inSymbol: inSymbol,
                        currentColor: currentColor,
                        clips: nextClips
                    )
                case .use(let u):
                    if let sym = doc.designSystem.symbols?[u.symbol] {
                        walk(
                            nodes: [sym],
                            parentPath: myPath,
                            parentTransform: combined,
                            parentOpacity: op,
                            inSymbol: u.symbol,
                            currentColor: u.color ?? currentColor,
                            clips: clips
                        )
                    }
                default:
                    out.append(FlattenedItem(
                        node: node,
                        path: myPath,
                        transform: combined,
                        opacity: op,
                        inSymbol: inSymbol,
                        currentColor: currentColor,
                        z: out.count,
                        clips: clips
                    ))
                }
            }
        }

        walk(
            nodes: doc.nodes,
            parentPath: [],
            parentTransform: .identity,
            parentOpacity: 1.0,
            inSymbol: nil,
            currentColor: nil,
            clips: []
        )
        return out
    }

    private static func mutateNode(
        in nodes: inout [ArtboardNode],
        at path: [Int],
        body: (inout ArtboardNode) -> Void
    ) {
        guard let first = path.first, nodes.indices.contains(first) else { return }
        if path.count == 1 {
            body(&nodes[first])
            return
        }
        if case .group(var g) = nodes[first] {
            mutateNode(in: &g.children, at: Array(path.dropFirst()), body: body)
            nodes[first] = .group(g)
        }
    }

    private static func nodeAt(in nodes: [ArtboardNode], path: [Int]) -> ArtboardNode? {
        guard let first = path.first, nodes.indices.contains(first) else { return nil }
        if path.count == 1 { return nodes[first] }
        if case .group(let g) = nodes[first] {
            return nodeAt(in: g.children, path: Array(path.dropFirst()))
        }
        return nil
    }

    // MARK: - R1 Pass: Photo Safety, Crop, Upscale Cap & Face Zone Construction

    private static func runR1Pass(
        doc: inout ArtboardDocument,
        flat: [FlattenedItem],
        assets: [String: ArtboardAssetMeta],
        imageProvider: ((String) -> CGImage?)?,
        allowPlaceholderFallback: Bool,
        exportScale: inout Double,
        changes: inout [ArtboardSolverChange],
        violations: inout [ArtboardSolverViolation]
    ) -> (crops: [String: CGRect], protectedZones: [ProtectedFaceZone]) {
        var crops: [String: CGRect] = [:]
        var protectedZones: [ProtectedFaceZone] = []

        for item in flat {
            guard case .photo(var photo) = item.node else { continue }
            let label = photo.id ?? photo.asset

            guard let asset = assets[photo.asset] else {
                if allowPlaceholderFallback {
                    // Built-in showcase fallback: safe placeholder without crashing
                    changes.append(ArtboardSolverChange(
                        rule: .R1,
                        nodeId: label,
                        action: "missingAssetFallback",
                        detail: "Asset '\(photo.asset)' not found; safe placeholder fallback enabled"
                    ))
                } else {
                    violations.append(ArtboardSolverViolation(
                        rule: .R1,
                        nodeId: label,
                        message: "Missing photo asset '\(photo.asset)' in strict personal render mode"
                    ))
                }
                continue
            }

            if !allowPlaceholderFallback {
                let resolvedImage: CGImage? = if let provider = imageProvider {
                    provider(asset.file)
                } else {
                    ArtboardBuiltInLibrary.loadCGImage(for: asset.file)
                }
                guard let resolvedImage, resolvedImage.width > 0, resolvedImage.height > 0 else {
                    violations.append(ArtboardSolverViolation(
                        rule: .R1,
                        nodeId: label,
                        message: "Photo asset '\(photo.asset)' failed to decode pixel data in strict mode"
                    ))
                    continue
                }
            }

            var (crop, facesOverflowed) = computeCropRect(photo: photo, asset: asset)

            // Full-bleed diffused atmospheric backdrop (`role == .decor` + `atmosphericBlurRadius > 1`):
            // verified decodable above, intentionally soft-blurred edge-to-edge without upscale shrink or face protection zones.
            if photo.role == .decor && (photo.grade?.atmosphericBlurRadius ?? 0) > 1.0 {
                crops[pathKey(item.path)] = crop
                if let pid = photo.id { crops[pid] = crop }
                continue
            }

            // If zoom prevented holding all faces, drop zoom to 1.0 first
            if facesOverflowed && (photo.zoom ?? 1.0) > 1.0 {
                let prevZoom = photo.zoom ?? 1.0
                photo.zoom = 1.0
                mutateNode(in: &doc.nodes, at: item.path) { $0 = .photo(photo) }
                changes.append(ArtboardSolverChange(
                    rule: .R1,
                    nodeId: label,
                    action: "zoomReset",
                    detail: "Reset zoom from \(String(format: "%.2f", prevZoom)) to 1.0 to fit all faces",
                    fromValue: String(format: "%.2f", prevZoom),
                    toValue: "1.00"
                ))
                (crop, facesOverflowed) = computeCropRect(photo: photo, asset: asset)
            }

            // If still cannot hold all faces at zoom=1, reshape slot height to match face union aspect
            if facesOverflowed {
                let W = Double(asset.cgPixelSize.width)
                let H = Double(asset.cgPixelSize.height)
                let majorFaces = asset.faces.filter { !$0.isMinor }
                if !majorFaces.isEmpty {
                    let xs0 = majorFaces.map { Double($0.normalizedRect.minX) * W - 0.15 * Double($0.normalizedRect.width) * W }.min() ?? 0
                    let ys0 = majorFaces.map { Double($0.normalizedRect.minY) * H - 0.15 * Double($0.normalizedRect.height) * H }.min() ?? 0
                    let xs1 = majorFaces.map { Double($0.normalizedRect.maxX) * W + 0.15 * Double($0.normalizedRect.width) * W }.max() ?? W
                    let ys1 = majorFaces.map { Double($0.normalizedRect.maxY) * H + 0.15 * Double($0.normalizedRect.height) * H }.max() ?? H
                    let uw = max(1, min(W, xs1) - max(0, xs0))
                    let uh = max(1, min(H, ys1) - max(0, ys0))
                    let (curWin, curMask) = ArtboardMaskGeometry.photoWindow(for: photo)
                    let verticalChrome = max(0, photo.h - Double(curWin.height))
                    let horizontalChrome = max(0, photo.w - Double(curWin.width))
                    let targetWinW = max(1, Double(curWin.width))
                    let photoNaturalAR = W / max(1.0, H)
                    // Clamp target aspect between natural photo aspect and face-union aspect so we NEVER slice horizontally
                    // when fitting vertical face spans (at natural photo aspect, crop = full 100% image -> 100% face coverage!).
                    let safeFitAR: Double = {
                        let unionAR = uw / max(1.0, uh)
                        if doubleTargetNeedsFullFrame(uWidth: uw, uHeight: uh, imgW: W, imgH: H, unionAR: unionAR) {
                            return photoNaturalAR
                        }
                        return unionAR
                    }()
                    let targetWinH = targetWinW / max(0.25, safeFitAR)
                    let minOuterH = max(60, verticalChrome + 40)
                    let oldH = photo.h
                    let oldW = photo.w
                    let oldMaxY = photo.y + oldH

                    // Guard against expanding downward into a sibling photo stacked directly below
                    // (which would otherwise cause an unsolvable R2 face-overlap violation between stacked photos!).
                    var maxNonOverlappingBottom = doc.canvas.height
                    for sibling in flat where sibling.path != item.path {
                        if case .photo(let other) = sibling.node,
                           other.matte == nil || other.matte == ArtboardMatteMode.none,
                           !(other.role == .decor && (other.grade?.atmosphericBlurRadius ?? 0) > 1.0)
                        {
                            let hOverlap = min(photo.x + photo.w, other.x + other.w) - max(photo.x, other.x)
                            if hOverlap > 8.0 && other.y >= oldMaxY - 6.0 {
                                maxNonOverlappingBottom = min(maxNonOverlappingBottom, other.y - 10.0)
                            }
                        }
                    }

                    let desiredOuterH = max(minOuterH, targetWinH + verticalChrome)
                    let maxSafeOuterH = max(minOuterH, min(doc.canvas.height, maxNonOverlappingBottom) - photo.y)
                    if desiredOuterH > maxSafeOuterH + 0.5 {
                        // Clamp height cleanly inside canvas/above sibling photo and narrow width to photoNaturalAR
                        // so computeCropRect retains 100% of the source photo (guaranteed 100% face coverage, 0 sibling collision!).
                        let safeWinH = max(40.0, maxSafeOuterH - verticalChrome)
                        let neededWinW = max(60.0, min(targetWinW, safeWinH * photoNaturalAR))
                        let newOuterW = max(80.0, min(oldW, neededWinW + horizontalChrome))
                        let oldCenterX = photo.x + oldW * 0.5
                        photo.h = maxSafeOuterH
                        photo.w = newOuterW
                        photo.x = oldCenterX - newOuterW * 0.5
                    } else {
                        photo.h = desiredOuterH
                    }
                    let newH = photo.h
                    mutateNode(in: &doc.nodes, at: item.path) { $0 = .photo(photo) }
                    if curMask.shape == .polaroid || curMask.shape == .stampNotch {
                        let dyBottom = (photo.y + photo.h) - oldMaxY
                        if abs(dyBottom) > 0.5 {
                            for idx in doc.nodes.indices {
                                if case .text(var t) = doc.nodes[idx],
                                   t.x >= photo.x - 12 && (t.x + t.w) <= (photo.x + photo.w + 12) &&
                                   t.y >= oldMaxY - 126 && t.y <= oldMaxY + 8
                                {
                                    t.y += dyBottom
                                    doc.nodes[idx] = .text(t)
                                }
                            }
                        }
                    }
                    changes.append(ArtboardSolverChange(
                        rule: .R1,
                        nodeId: label,
                        action: "slotReshaped",
                        detail: "Reshaped slot from \(Int(oldW))x\(Int(oldH)) to \(Int(photo.w))x\(Int(newH)) to contain all faces without overlapping siblings",
                        fromValue: "\(Int(oldW))x\(Int(oldH))",
                        toValue: "\(Int(photo.w))x\(Int(newH))"
                    ))
                    (crop, _) = computeCropRect(photo: photo, asset: asset)
                }
            }

            // Check upscale ratio against originalPixelSize (allow up to 1.35x so WeChat-compressed
            // 720-800px photos remain crisp editorial plates instead of shrinking into tiny stamps)
            var (win, mask) = ArtboardMaskGeometry.photoWindow(for: photo)
            var effectiveWin = resolvedPhotoDrawWindow(photo: photo, asset: asset, window: win)
            let PW = Double(asset.cgPixelSize.width)
            let PH = Double(asset.cgPixelSize.height)
            let OW = Double(asset.cgOriginalPixelSize.width)
            let maxAllowedUpscale = 1.35
            var scaleRatio = (Double(effectiveWin.width) / max(1, Double(crop.width))) * (PW / max(1, OW)) * exportScale

            if scaleRatio > maxAllowedUpscale + 0.0001 {
                let reducedExport = max(0.9, exportScale * (maxAllowedUpscale / scaleRatio))
                if reducedExport < exportScale - 1e-4 {
                    changes.append(ArtboardSolverChange(
                        rule: .R1,
                        nodeId: label,
                        action: "exportScaleClamped",
                        detail: "Clamped exportScale to keep upscale within 1.35x",
                        fromValue: String(format: "%.2f", exportScale),
                        toValue: String(format: "%.2f", reducedExport)
                    ))
                    exportScale = reducedExport
                    scaleRatio = (Double(effectiveWin.width) / max(1, Double(crop.width))) * (PW / max(1, OW)) * exportScale
                }
                if scaleRatio > maxAllowedUpscale + 0.0001 {
                    let shrink = maxAllowedUpscale / scaleRatio
                    let oldX = photo.x
                    let oldY = photo.y
                    let oldW = photo.w
                    let oldH = photo.h
                    let oldMaxY = oldY + oldH
                    let cx = oldX + oldW * 0.5
                    let cy = oldY + oldH * 0.5
                    photo.w = oldW * shrink
                    photo.h = oldH * shrink
                    photo.x = cx - photo.w * 0.5
                    photo.y = cy - photo.h * 0.5
                    mutateNode(in: &doc.nodes, at: item.path) { $0 = .photo(photo) }

                    // Keep companion Polaroid washi tape & bottom-chin labels attached when a low-res photo shrinks
                    let newMaxY = photo.y + photo.h
                    for idx in doc.nodes.indices {
                        switch doc.nodes[idx] {
                        case .use(var u) where u.symbol == "tape":
                            if abs(u.x - cx) <= 28 && abs(u.y - (oldY + 4)) <= 28 {
                                u.y = photo.y + 4
                                doc.nodes[idx] = .use(u)
                            }
                        case .text(var t):
                            if t.x >= oldX - 12 && (t.x + t.w) <= (oldX + oldW + 12) &&
                                t.y >= oldMaxY - 126 && t.y <= oldMaxY + 8
                            {
                                let relX = (t.x - oldX) * shrink
                                t.x = photo.x + relX
                                t.w = max(84, t.w * shrink)
                                t.y += (newMaxY - oldMaxY)
                                doc.nodes[idx] = .text(t)
                            }
                        default:
                            break
                        }
                    }

                    changes.append(ArtboardSolverChange(
                        rule: .R1,
                        nodeId: label,
                        action: "slotShrunk",
                        detail: "Shrunk slot by \(String(format: "%.2f", shrink)) to avoid pixel upscaling",
                        fromValue: "\(Int(oldW))x\(Int(oldH))",
                        toValue: "\(Int(photo.w))x\(Int(photo.h))"
                    ))
                    (win, mask) = ArtboardMaskGeometry.photoWindow(for: photo)
                    effectiveWin = resolvedPhotoDrawWindow(photo: photo, asset: asset, window: win)
                    (crop, _) = computeCropRect(photo: photo, asset: asset)
                }
            }

            // Verify mask & group.clip safety for non-minor faces; relax zoom if needed
            let inset = ArtboardMaskGeometry.safeInset(for: mask)
            var maskAttempts = 0
            while maskAttempts < 10 {
                let s = Double(win.width) / max(1, Double(crop.width))
                var maskBroken = false
                for f in asset.faces where !f.isMinor {
                    let r = f.normalizedRect
                    let fx = Double(r.minX) * PW
                    let fy = Double(r.minY) * PH
                    let fw = Double(r.width) * PW
                    let fh = Double(r.height) * PH
                    let lx = Double(win.minX) + (fx - Double(crop.minX)) * s
                    let ly = Double(win.minY) + (fy - Double(crop.minY)) * s
                    let lw = fw * s
                    let lh = fh * s

                    let corners = [
                        CGPoint(x: lx, y: ly),
                        CGPoint(x: lx + lw, y: ly),
                        CGPoint(x: lx, y: ly + lh),
                        CGPoint(x: lx + lw, y: ly + lh),
                    ]
                    if mask.shape == .circle {
                        let ecx = Double(win.midX)
                        let ecy = Double(win.midY)
                        let erx = max(1, Double(win.width) * 0.5)
                        let ery = max(1, Double(win.height) * 0.5)
                        for pt in corners {
                            let dx = (Double(pt.x) - ecx) / erx
                            let dy = (Double(pt.y) - ecy) / ery
                            if dx * dx + dy * dy > 1.001 {
                                maskBroken = true
                                break
                            }
                        }
                    } else if inset > 0 {
                        if lx < Double(win.minX) + inset - 0.5 ||
                            ly < Double(win.minY) + inset - 0.5 ||
                            lx + lw > Double(win.maxX) - inset + 0.5 ||
                            ly + lh > Double(win.maxY) - inset + 0.5
                        {
                            maskBroken = true
                        }
                    }
                    if !maskBroken && !item.clips.isEmpty {
                        for cpolys in item.clips {
                            let mappedCorners = corners.map { $0.applying(item.transform) }
                            let allIn = mappedCorners.allSatisfy { pt in
                                cpolys.contains { pointInPolygon(pt, $0) }
                            }
                            if !allIn {
                                maskBroken = true
                                break
                            }
                        }
                    }
                    if maskBroken { break }
                }

                if !maskBroken { break }
                let curZoom = photo.zoom ?? 1.0
                if curZoom > 1.05 {
                    photo.zoom = max(1.0, curZoom - 0.1)
                    mutateNode(in: &doc.nodes, at: item.path) { $0 = .photo(photo) }
                    changes.append(ArtboardSolverChange(
                        rule: .R1,
                        nodeId: label,
                        action: "maskZoomRelaxed",
                        detail: "Reduced zoom to \(String(format: "%.2f", photo.zoom ?? 1.0)) to keep face inside mask/clip"
                    ))
                    (crop, _) = computeCropRect(photo: photo, asset: asset)
                    maskAttempts += 1
                } else {
                    break
                }
            }

            // Final per-face coverage audit inside the active mask (blocks circle/special masks from silently clipping faces!)
            let nonMinorFaces = asset.faces.filter { !$0.isMinor }
            if !nonMinorFaces.isEmpty {
                let requiresAllFaces = (photo.cropIntent == .keepAllFaces)
                func minimumFaceCoverage(win: CGRect, mask: ArtboardMaskGeometry.ResolvedMask, crop: CGRect) -> Double {
                    let s = Double(win.width) / max(1, Double(crop.width))
                    let maskPoly = maskInteriorPolygon(for: mask, in: win)
                    var minCov = 1.0
                    for f in nonMinorFaces {
                        let r = f.normalizedRect
                        let fx0 = max(0.0, min(PW, Double(r.minX) * PW))
                        let fy0 = max(0.0, min(PH, Double(r.minY) * PH))
                        let fx1 = max(fx0, min(PW, Double(r.maxX) * PW))
                        let fy1 = max(fy0, min(PH, Double(r.maxY) * PH))
                        let fw = fx1 - fx0
                        let fh = fy1 - fy0
                        guard fw > 1.0 && fh > 1.0 else { continue }
                        let lx = Double(win.minX) + (fx0 - Double(crop.minX)) * s
                        let ly = Double(win.minY) + (fy0 - Double(crop.minY)) * s
                        let lw = fw * s
                        let lh = fh * s
                        let faceArea = max(1e-6, lw * lh)
                        let rawFacePoly = rectCorners(CGRect(x: lx, y: ly, width: lw, height: lh))
                        let inWinPoly = clipConvexPolygon(subject: rawFacePoly, clipper: rectCorners(win))
                        let inWinArea = polygonArea(inWinPoly)

                        // For non-keepAllFaces detail crops (e.g. salientCenter with explicit focus), only audit faces
                        // that actually enter the crop window, comparing mask survival against the in-window area.
                        if !requiresAllFaces && inWinArea < faceArea * 0.05 {
                            continue
                        }
                        let denominator = requiresAllFaces ? faceArea : max(1e-6, inWinArea)

                        var clippedPoly = inWinPoly
                        if let maskPoly {
                            clippedPoly = clipConvexPolygon(subject: clippedPoly, clipper: maskPoly)
                        }
                        if !item.clips.isEmpty, clippedPoly.count >= 3 {
                            let canvasFace = clippedPoly.map { $0.applying(item.transform) }
                            let inv = item.transform.inverted()
                            var bestClipArea = 0.0
                            for cpolys in item.clips {
                                for cpoly in cpolys {
                                    let inter = clipConvexPolygon(subject: canvasFace, clipper: cpoly)
                                    let localInter = inter.map { $0.applying(inv) }
                                    bestClipArea = max(bestClipArea, polygonArea(localInter))
                                }
                            }
                            minCov = min(minCov, bestClipArea / denominator)
                        } else {
                            minCov = min(minCov, polygonArea(clippedPoly) / denominator)
                        }
                    }
                    return minCov
                }

                var minCoverage = minimumFaceCoverage(win: win, mask: mask, crop: crop)
                if minCoverage < 0.95 && mask.shape != .rect {
                    let oldShape = mask.shape
                    photo.mask = ArtboardPhotoMask(shape: .rect)
                    mutateNode(in: &doc.nodes, at: item.path) { $0 = .photo(photo) }
                    (win, mask) = ArtboardMaskGeometry.photoWindow(for: photo)
                    (crop, _) = computeCropRect(photo: photo, asset: asset)
                    changes.append(ArtboardSolverChange(
                        rule: .R1,
                        nodeId: label,
                        action: "maskDowngradedToSafeRect",
                        detail: "Mask '\(oldShape.rawValue)' clipped protected face/pet (coverage \(Int((minCoverage * 100).rounded()))%); downgraded to full safe rectangle",
                        fromValue: oldShape.rawValue,
                        toValue: ArtboardMaskShape.rect.rawValue
                    ))
                    minCoverage = minimumFaceCoverage(win: win, mask: mask, crop: crop)
                }

                if minCoverage < 0.90 {
                    violations.append(ArtboardSolverViolation(
                        rule: .R1,
                        nodeId: label,
                        message: "Protected face/pet box coverage dropped to \(Int((minCoverage * 100).rounded()))% inside final mask"
                    ))
                }
            }

            // Record final crop keyed by pathKey AND photo.id (if present)
            crops[pathKey(item.path)] = crop
            if let pid = photo.id {
                crops[pid] = crop
            }

            // Build canvas-space protected face safe zones for R2
            let drawWin = resolvedPhotoDrawWindow(photo: photo, asset: asset, window: win)
            let s = Double(drawWin.width) / max(1, Double(crop.width))
            for f in asset.faces {
                let r = f.normalizedRect
                let fx = Double(r.minX) * PW
                let fy = Double(r.minY) * PH
                let fw = Double(r.width) * PW
                let fh = Double(r.height) * PH
                let ix0 = max(fx, Double(crop.minX))
                let iy0 = max(fy, Double(crop.minY))
                let ix1 = min(fx + fw, Double(crop.maxX))
                let iy1 = min(fy + fh, Double(crop.maxY))
                if ix1 <= ix0 || iy1 <= iy0 { continue }

                let lx = Double(drawWin.minX) + (fx - Double(crop.minX)) * s
                let ly = Double(drawWin.minY) + (fy - Double(crop.minY)) * s
                let lw = fw * s
                let lh = fh * s

                let margin = f.isMinor ? 6.0 : (0.12 * max(lw, lh) + 8.0)
                let edge = f.isMinor ? 8.0 : 0.0
                let qx0 = max(lx - margin, Double(drawWin.minX) + edge)
                let qy0 = max(ly - margin, Double(drawWin.minY) + edge)
                let qx1 = min(lx + lw + margin, Double(drawWin.maxX) - edge)
                let qy1 = min(ly + lh + margin, Double(drawWin.maxY) - edge)
                guard qx1 > qx0 && qy1 > qy0 else { continue }

                var polyLocal: [CGPoint] = [
                    CGPoint(x: qx0, y: qy0),
                    CGPoint(x: qx1, y: qy0),
                    CGPoint(x: qx1, y: qy1),
                    CGPoint(x: qx0, y: qy1),
                ]
                if mask.shape == .circle {
                    let circ = (0..<48).map { k -> CGPoint in
                        let angle = Double(k) * .pi / 24.0
                        return CGPoint(
                            x: Double(win.midX) + Double(win.width) * 0.5 * cos(angle),
                            y: Double(win.midY) + Double(win.height) * 0.5 * sin(angle)
                        )
                    }
                    polyLocal = clipConvexPolygon(subject: polyLocal, clipper: circ)
                }
                guard polyLocal.count >= 3 else { continue }
                let canvasPoly = polyLocal.map { $0.applying(item.transform) }
                protectedZones.append(ProtectedFaceZone(
                    z: item.z,
                    polygon: canvasPoly,
                    photoLabel: label,
                    asset: photo.asset,
                    isMinor: f.isMinor,
                    kind: f.kind
                ))
            }
        }

        return (crops, protectedZones)
    }

    private static func doubleTargetNeedsFullFrame(
        uWidth: Double,
        uHeight: Double,
        imgW: Double,
        imgH: Double,
        unionAR: Double
    ) -> Bool {
        let imgAR = imgW / max(1.0, imgH)
        // If unionAR is narrower than imgAR while face union spans > 82% of width,
        // or wider than imgAR while spanning > 82% of height, snap to imgAR for 100% safe full-frame fit.
        if unionAR < imgAR && uWidth > imgW * 0.82 { return true }
        if unionAR > imgAR && uHeight > imgH * 0.82 { return true }
        return false
    }

    private static func maskInteriorPolygon(for mask: ArtboardMaskGeometry.ResolvedMask, in win: CGRect) -> [CGPoint]? {
        switch mask.shape {
        case .rect, .polaroid:
            return nil
        case .circle:
            return (0..<48).map { k in
                let angle = Double(k) * .pi / 24.0
                return CGPoint(
                    x: Double(win.midX) + Double(win.width) * 0.5 * cos(angle),
                    y: Double(win.midY) + Double(win.height) * 0.5 * sin(angle)
                )
            }
        case .roundedRect:
            let r = min(CGFloat(mask.radius), min(win.width, win.height) * 0.5)
            guard r > 0.5 else { return nil }
            // Convex polygon approximating rounded rect corners (8 steps per corner)
            var pts: [CGPoint] = []
            let corners: [(cx: CGFloat, cy: CGFloat, start: Double, end: Double)] = [
                (win.maxX - r, win.minY + r, -.pi * 0.5, 0),
                (win.maxX - r, win.maxY - r, 0, .pi * 0.5),
                (win.minX + r, win.maxY - r, .pi * 0.5, .pi),
                (win.minX + r, win.minY + r, .pi, .pi * 1.5),
            ]
            for c in corners {
                for step in 0...6 {
                    let t = Double(step) / 6.0
                    let ang = c.start + (c.end - c.start) * t
                    pts.append(CGPoint(x: c.cx + r * CGFloat(cos(ang)), y: c.cy + r * CGFloat(sin(ang))))
                }
            }
            return pts
        case .stampNotch, .tornEdge:
            let inset = CGFloat(ArtboardMaskGeometry.safeInset(for: mask))
            let inner = win.insetBy(dx: inset, dy: inset)
            guard inner.width > 1, inner.height > 1 else { return nil }
            return rectCorners(inner)
        }
    }

    private static func polygonArea(_ poly: [CGPoint]) -> Double {
        guard poly.count >= 3 else { return 0 }
        var sum = 0.0
        for i in 0..<poly.count {
            let a = poly[i]
            let b = poly[(i + 1) % poly.count]
            sum += Double(a.x * b.y - b.x * a.y)
        }
        return abs(sum) * 0.5
    }

    private static func polygonBoundingBox(_ poly: [CGPoint]) -> CGRect? {
        guard let first = poly.first else { return nil }
        var minX = first.x
        var maxX = first.x
        var minY = first.y
        var maxY = first.y
        for pt in poly.dropFirst() {
            minX = min(minX, pt.x)
            maxX = max(maxX, pt.x)
            minY = min(minY, pt.y)
            maxY = max(maxY, pt.y)
        }
        return CGRect(x: minX, y: minY, width: max(0, maxX - minX), height: max(0, maxY - minY))
    }

    // MARK: - R3 Pass: Core Text Measurement, Glyph Check & Non-Overflow Repair

    public static func measureText(
        text: String,
        style: ArtboardResolvedTextStyle,
        boxSize: CGSize,
        writingMode: ArtboardWritingMode,
        align: ArtboardTextAlign,
        fontFallbackOut: inout Bool
    ) -> (neededSize: CGSize, lineCount: Int, font: CTFont) {
        let font = ArtboardFontRegistry.makeCTFont(style: style, didFallback: &fontFallbackOut)
        let effectiveLineHeight = CGFloat(style.size * max(style.lineHeight, 1.0))

        if writingMode == .verticalRL {
            // Match exact column-based vertical layout used by ArtboardNativeRenderer
            let cols = layoutVerticalColumns(
                text: text,
                fontSize: CGFloat(style.size),
                letterSpacing: CGFloat(style.letterSpacing),
                lineHeight: CGFloat(style.lineHeight),
                maxHeight: boxSize.height
            )
            let colStep = CGFloat(style.size * max(style.lineHeight, 1.15))
            let totalWidth = cols.isEmpty ? 0 : (CGFloat(cols.count - 1) * colStep + CGFloat(style.size) * 1.12)
            let maxColH = cols.map(\.height).max() ?? 0
            return (CGSize(width: totalWidth, height: maxColH), cols.count, font)
        }

        // Horizontal Core Text measurement
        let attrStr = makeHorizontalAttributedString(
            text: text,
            font: font,
            style: style,
            align: align,
            color: ArtboardColor.black.cgColor
        )
        let framesetter = CTFramesetterCreateWithAttributedString(attrStr)
        var fitRange = CFRange(location: 0, length: 0)
        // Use generous width margin (+1pt) to match CSS subpixel rounding
        let suggested = CTFramesetterSuggestFrameSizeWithConstraints(
            framesetter,
            CFRange(location: 0, length: attrStr.length),
            nil,
            CGSize(width: max(1, boxSize.width + 1.0), height: 100_000),
            &fitRange
        )

        let measPath = CGPath(
            rect: CGRect(x: 0, y: 0, width: max(1, boxSize.width + 1.0), height: max(effectiveLineHeight * 2, suggested.height + 20)),
            transform: nil
        )
        let frame = CTFramesetterCreateFrame(framesetter, CFRange(location: 0, length: attrStr.length), measPath, nil)
        let lines = CTFrameGetLines(frame) as? [CTLine] ?? []

        // Check actual visual width of lines for single-line nowrap overflow
        var maxLineW: CGFloat = 0
        for line in lines {
            let w = CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil))
            maxLineW = max(maxLineW, w)
        }

        return (
            CGSize(width: max(suggested.width, maxLineW), height: suggested.height),
            max(1, lines.count),
            font
        )
    }

    static func makeHorizontalAttributedString(
        text: String,
        font: CTFont,
        style: ArtboardResolvedTextStyle,
        align: ArtboardTextAlign,
        color: CGColor
    ) -> NSAttributedString {
        var ctAlign: CTTextAlignment
        switch align {
        case .start: ctAlign = .left
        case .center: ctAlign = .center
        case .end: ctAlign = .right
        case .justify: ctAlign = .justified
        }
        let lineBreak: CTLineBreakMode = .byWordWrapping
        let minLineH = CGFloat(style.size * style.lineHeight)
        let maxLineH = CGFloat(style.size * style.lineHeight)
        let lineSpacing: CGFloat = 0

        let paraStyle: CTParagraphStyle = withUnsafeBytes(of: ctAlign) { alignBuf in
            withUnsafeBytes(of: lineBreak) { lbBuf in
                withUnsafeBytes(of: minLineH) { minBuf in
                    withUnsafeBytes(of: maxLineH) { maxBuf in
                        withUnsafeBytes(of: lineSpacing) { spBuf in
                            var settings = [
                                CTParagraphStyleSetting(spec: .alignment, valueSize: MemoryLayout<CTTextAlignment>.size, value: alignBuf.baseAddress!),
                                CTParagraphStyleSetting(spec: .lineBreakMode, valueSize: MemoryLayout<CTLineBreakMode>.size, value: lbBuf.baseAddress!),
                                CTParagraphStyleSetting(spec: .minimumLineHeight, valueSize: MemoryLayout<CGFloat>.size, value: minBuf.baseAddress!),
                                CTParagraphStyleSetting(spec: .maximumLineHeight, valueSize: MemoryLayout<CGFloat>.size, value: maxBuf.baseAddress!),
                                CTParagraphStyleSetting(spec: .lineSpacingAdjustment, valueSize: MemoryLayout<CGFloat>.size, value: spBuf.baseAddress!),
                            ]
                            return CTParagraphStyleCreate(&settings, settings.count)
                        }
                    }
                }
            }
        }

        var attrs: [NSAttributedString.Key: Any] = [
            NSAttributedString.Key(kCTFontAttributeName as String): font,
            NSAttributedString.Key(kCTForegroundColorAttributeName as String): color,
            NSAttributedString.Key(kCTParagraphStyleAttributeName as String): paraStyle,
        ]
        if abs(style.letterSpacing) > 0.01 {
            attrs[NSAttributedString.Key(kCTKernAttributeName as String)] = CGFloat(style.letterSpacing)
        }
        return NSAttributedString(string: text, attributes: attrs)
    }

    public struct VerticalColumn {
        public let characters: [Character]
        public let height: CGFloat
    }

    /// Deterministic column layout for `vertical-rl` Chinese typography.
    /// Splits explicit `\n` into right-to-left columns and wraps cleanly if a column exceeds `maxHeight`.
    public static func layoutVerticalColumns(
        text: String,
        fontSize: CGFloat,
        letterSpacing: CGFloat,
        lineHeight: CGFloat,
        maxHeight: CGFloat
    ) -> [VerticalColumn] {
        _ = lineHeight
        let charStep = max(fontSize * 0.85, fontSize + letterSpacing)
        let paragraphs = text.components(separatedBy: "\n")
        var cols: [VerticalColumn] = []

        for para in paragraphs {
            let chars = Array(para)
            if chars.isEmpty {
                cols.append(VerticalColumn(characters: [], height: 0))
                continue
            }
            var current: [Character] = []
            var curH: CGFloat = 0
            for ch in chars {
                let nextH = current.isEmpty ? fontSize : curH + charStep
                if !current.isEmpty && nextH > maxHeight + 4.0 {
                    cols.append(VerticalColumn(characters: current, height: curH))
                    current = [ch]
                    curH = fontSize
                } else {
                    current.append(ch)
                    curH = nextH
                }
            }
            if !current.isEmpty {
                cols.append(VerticalColumn(characters: current, height: curH))
            }
        }
        return cols
    }

    private static func runR3Pass(
        doc: inout ArtboardDocument,
        flat: [FlattenedItem],
        protectedZones: [ProtectedFaceZone],
        bindContext: ArtboardBindContext,
        changes: inout [ArtboardSolverChange],
        violations: inout [ArtboardSolverViolation],
        fontFallbacks: inout Set<String>,
        redrawRecommended: inout Bool
    ) {
        let safeInset = doc.canvas.resolvedSafeInset

        for item in flat {
            guard item.inSymbol == nil, case .text(var tNode) = item.node else { continue }
            let label = tNode.id ?? String(tNode.text.prefix(14))
            let displayText = bindContext.resolveText(for: tNode)
            var style = doc.resolveTextStyle(for: tNode)
            let wm = tNode.writingMode ?? .horizontalTB
            let align = tNode.align ?? .start

            var didFallback = false
            let initialMeasure = measureText(
                text: displayText,
                style: style,
                boxSize: CGSize(width: tNode.w, height: tNode.h),
                writingMode: wm,
                align: align,
                fontFallbackOut: &didFallback
            )
            if didFallback {
                fontFallbacks.insert("\(style.family.rawValue) -> PingFangSC")
            }

            func isOverflowing(_ m: (neededSize: CGSize, lineCount: Int, font: CTFont), node: ArtboardTextNode) -> Bool {
                if let maxLines = node.maxLines, m.lineCount > maxLines {
                    return true
                }
                if wm == .verticalRL {
                    return Double(m.neededSize.width) > node.w + 4.0 || Double(m.neededSize.height) > node.h + 4.0
                } else {
                    // Allow generous 6pt tolerance for PingFang/Songti ascender differences vs CSS line-box
                    return Double(m.neededSize.height) > node.h + 6.0
                }
            }

            if !isOverflowing(initialMeasure, node: tNode) {
                continue
            }

            var currentMeasure = initialMeasure
            var mutated = false

            // Step 1: Tighten letterSpacing toward 0 up to 50%
            if abs(style.letterSpacing) > 0.5 {
                let oldLS = style.letterSpacing
                let newLS = oldLS * 0.5
                style.letterSpacing = newLS
                tNode.letterSpacing = newLS
                mutated = true
                var fb = false
                currentMeasure = measureText(
                    text: displayText,
                    style: style,
                    boxSize: CGSize(width: tNode.w, height: tNode.h),
                    writingMode: wm,
                    align: align,
                    fontFallbackOut: &fb
                )
                changes.append(ArtboardSolverChange(
                    rule: .R3,
                    nodeId: label,
                    action: "tightenLetterSpacing",
                    detail: "Tightened letterSpacing from \(String(format: "%.1f", oldLS)) to \(String(format: "%.1f", newLS))"
                ))
            }

            // Step 2: Shrink font size by 0.96x down to size * minScale (body >= 22)
            if isOverflowing(currentMeasure, node: tNode) {
                let originalSize = style.size
                let minScale = tNode.minScale ?? 0.8
                let floorBody: Double = (tNode.role == .body || tNode.role == nil) ? min(originalSize, 22.0) : 12.0
                let minAllowed = max(floorBody, originalSize * minScale)
                var sz = style.size
                while isOverflowing(currentMeasure, node: tNode) && sz * 0.96 >= minAllowed - 0.1 {
                    sz = max(minAllowed, sz * 0.96)
                    style.size = sz
                    tNode.size = sz
                    mutated = true
                    var fb = false
                    currentMeasure = measureText(
                        text: displayText,
                        style: style,
                        boxSize: CGSize(width: tNode.w, height: tNode.h),
                        writingMode: wm,
                        align: align,
                        fontFallbackOut: &fb
                    )
                    if sz <= minAllowed + 0.05 { break }
                }
                if abs(sz - originalSize) > 0.1 {
                    changes.append(ArtboardSolverChange(
                        rule: .R3,
                        nodeId: label,
                        action: "shrinkFontSize",
                        detail: "Reduced font size from \(String(format: "%.1f", originalSize)) to \(String(format: "%.1f", sz))",
                        fromValue: String(format: "%.1f", originalSize),
                        toValue: String(format: "%.1f", sz)
                    ))
                }
            }

            // Step 3: Expand box downward (or leftward for vertical-rl) if room exists without hitting faces
            if isOverflowing(currentMeasure, node: tNode) {
                if wm == .verticalRL {
                    let neededW = Double(currentMeasure.neededSize.width) + 2
                    let deltaW = max(0, neededW - tNode.w)
                    let candidateX = tNode.x - deltaW
                    if candidateX >= safeInset {
                        var candidate = tNode
                        candidate.x = candidateX
                        candidate.w = neededW
                        if !nodeOverlapsProtected(.text(candidate), item: item, protectedZones: protectedZones) {
                            tNode = candidate
                            mutated = true
                            changes.append(ArtboardSolverChange(
                                rule: .R3,
                                nodeId: label,
                                action: "expandBox",
                                detail: "Expanded vertical text box width to \(Int(neededW))"
                            ))
                            var fb = false
                            currentMeasure = measureText(
                                text: displayText,
                                style: style,
                                boxSize: CGSize(width: tNode.w, height: tNode.h),
                                writingMode: wm,
                                align: align,
                                fontFallbackOut: &fb
                            )
                        }
                    }
                } else {
                    let neededH = Double(currentMeasure.neededSize.height) + 4
                    if tNode.y + neededH <= doc.canvas.height - safeInset {
                        var candidate = tNode
                        candidate.h = neededH
                        if !nodeOverlapsProtected(.text(candidate), item: item, protectedZones: protectedZones) {
                            tNode = candidate
                            mutated = true
                            changes.append(ArtboardSolverChange(
                                rule: .R3,
                                nodeId: label,
                                action: "expandBox",
                                detail: "Expanded text box height to \(Int(neededH))"
                            ))
                            var fb = false
                            currentMeasure = measureText(
                                text: displayText,
                                style: style,
                                boxSize: CGSize(width: tNode.w, height: tNode.h),
                                writingMode: wm,
                                align: align,
                                fontFallbackOut: &fb
                            )
                        }
                    }
                }
            }

            // Step 4: Ellipsize caption/body; headline/title requests model redraw rather than truncating
            if isOverflowing(currentMeasure, node: tNode) {
                if tNode.role == .headline || tNode.role == .title {
                    redrawRecommended = true
                    violations.append(ArtboardSolverViolation(
                        rule: .R3,
                        nodeId: label,
                        message: "Headline/title text '\(label)' still overflows after shrink & expand"
                    ))
                } else {
                    // Truncate text with ellipsis until it fits
                    var chars = Array(tNode.text)
                    while chars.count > 2 {
                        chars.removeLast()
                        let candidateStr = String(chars) + "…"
                        var fb = false
                        let m = measureText(
                            text: candidateStr,
                            style: style,
                            boxSize: CGSize(width: tNode.w, height: tNode.h),
                            writingMode: wm,
                            align: align,
                            fontFallbackOut: &fb
                        )
                        if !isOverflowing(m, node: tNode) {
                            tNode.text = candidateStr
                            mutated = true
                            changes.append(ArtboardSolverChange(
                                rule: .R3,
                                nodeId: label,
                                action: "ellipsize",
                                detail: "Truncated overflowing text with ellipsis"
                            ))
                            break
                        }
                    }
                }
            }

            if mutated {
                mutateNode(in: &doc.nodes, at: item.path) { $0 = .text(tNode) }
            }
        }
    }

    // MARK: - R2 Pass: Face & Pet Safe-Box Avoidance (SAT)

    private static func collisionQuads(for node: ArtboardNode) -> [[CGPoint]] {
        func segQuads(_ pts: [CGPoint], sw: Double) -> [[CGPoint]] {
            guard pts.count >= 2 else { return [] }
            let half = CGFloat(max(sw, 1.0) * 0.5)
            var out: [[CGPoint]] = []
            for i in 0..<(pts.count - 1) {
                let p1 = pts[i]
                let p2 = pts[i + 1]
                let len = max(1e-6, hypot(p2.x - p1.x, p2.y - p1.y))
                let nx = -(p2.y - p1.y) / len * half
                let ny = (p2.x - p1.x) / len * half
                out.append([
                    CGPoint(x: p1.x + nx, y: p1.y + ny),
                    CGPoint(x: p2.x + nx, y: p2.y + ny),
                    CGPoint(x: p2.x - nx, y: p2.y - ny),
                    CGPoint(x: p1.x - nx, y: p1.y - ny),
                ])
            }
            return out
        }

        switch node {
        case .line(let l):
            return segQuads([CGPoint(x: l.x1, y: l.y1), CGPoint(x: l.x2, y: l.y2)], sw: l.strokeWidth ?? 1)
        case .path(let p):
            let fillNone = (p.fill == nil || p.fill == "none")
            if fillNone {
                guard let parsed = try? ArtboardSVGPathParser.parse(p.d) else { return [] }
                var qs: [[CGPoint]] = []
                let polys = parsed.polygons.isEmpty ? [parsed.points] : parsed.polygons
                for poly in polys {
                    let ring = (parsed.isClosed && poly.count > 1) ? (poly + [poly[0]]) : poly
                    qs.append(contentsOf: segQuads(ring, sw: p.strokeWidth ?? 1))
                }
                return qs
            }
            let b = leafLocalBBox(for: node)
            return [rectCorners(b)]
        case .ellipse(let e):
            let fillNone = (e.fill == nil || e.fill == "none")
            if fillNone {
                let pts = (0...36).map { a -> CGPoint in
                    let ang = Double(a) * .pi / 18.0
                    return CGPoint(x: e.cx + e.rx * cos(ang), y: e.cy + e.ry * sin(ang))
                }
                return segQuads(pts, sw: e.strokeWidth ?? 1)
            }
            let b = leafLocalBBox(for: node)
            return [rectCorners(b)]
        default:
            let b = leafLocalBBox(for: node)
            return [rectCorners(b)]
        }
    }

    private static func rectCorners(_ r: CGRect) -> [CGPoint] {
        [
            CGPoint(x: r.minX, y: r.minY),
            CGPoint(x: r.maxX, y: r.minY),
            CGPoint(x: r.maxX, y: r.maxY),
            CGPoint(x: r.minX, y: r.maxY),
        ]
    }

    private static func nodeOverlapsProtected(
        _ node: ArtboardNode,
        item: FlattenedItem,
        protectedZones: [ProtectedFaceZone],
        extraDelta: CGPoint = .zero
    ) -> Bool {
        if case .photo(let p) = node, (p.matte == .person || p.matte == .subject) {
            // Same-asset foreground matte is explicitly exempt
            let qs = collisionQuads(for: node).map { q in
                q.map { pt -> CGPoint in
                    let m = pt.applying(item.transform)
                    return CGPoint(x: m.x + extraDelta.x, y: m.y + extraDelta.y)
                }
            }
            for zone in protectedZones where item.z > zone.z && zone.asset != p.asset {
                if qs.contains(where: { satOverlap($0, zone.polygon) }) { return true }
            }
            return false
        }
        if case .path(let p) = node, (p.fill == nil || p.fill == "none") && (p.stroke == nil || p.stroke == "none") {
            return false
        }
        let qs = collisionQuads(for: node).map { q in
            q.map { pt -> CGPoint in
                let m = pt.applying(item.transform)
                return CGPoint(x: m.x + extraDelta.x, y: m.y + extraDelta.y)
            }
        }
        for zone in protectedZones where item.z > zone.z {
            if qs.contains(where: { satOverlap($0, zone.polygon) }) {
                return true
            }
        }
        return false
    }

    private static func runR2Pass(
        doc: inout ArtboardDocument,
        flat: [FlattenedItem],
        protectedZones: [ProtectedFaceZone],
        changes: inout [ArtboardSolverChange],
        violations: inout [ArtboardSolverViolation],
        redrawRecommended: inout Bool
    ) {
        guard !protectedZones.isEmpty else { return }
        let safeInset = CGFloat(doc.canvas.resolvedSafeInset)
        let canvasW = CGFloat(doc.canvas.width)
        let canvasH = CGFloat(doc.canvas.height)
        let maxShift = canvasW * 0.25

        // Collect all text quads for inter-text collision avoidance during R2 nudges
        let textItems = flat.filter {
            if case .text = $0.node { return $0.opacity >= 0.03 }
            return false
        }

        // Fixed 8 directions per spec §7 R2
        let directions: [CGPoint] = [
            CGPoint(x: 0, y: -1),
            CGPoint(x: 1, y: 0),
            CGPoint(x: -1, y: 0),
            CGPoint(x: 0, y: 1),
            CGPoint(x: 0.7071, y: -0.7071),
            CGPoint(x: -0.7071, y: -0.7071),
            CGPoint(x: 0.7071, y: 0.7071),
            CGPoint(x: -0.7071, y: 0.7071),
        ]

        for item in flat {
            guard item.opacity >= 0.03 else { continue }
            guard nodeOverlapsProtected(item.node, item: item, protectedZones: protectedZones) else {
                continue
            }

            let label: String = {
                if let id = item.node.id { return id }
                if case .text(let t) = item.node { return String(t.text.prefix(12)) }
                return item.node.nodeTypeName
            }()

            // Find the editable node path (if inside a symbol `use`, move the `use` node itself)
            guard !item.path.isEmpty else { continue }

            let baseQuad = rectCorners(leafLocalBBox(for: item.node)).map { $0.applying(item.transform) }
            let otherTextQuads: [[CGPoint]] = textItems.compactMap { other in
                guard other.z != item.z else { return nil }
                return rectCorners(leafLocalBBox(for: other.node)).map { $0.applying(other.transform) }
            }

            // Step 1: Search 8 directions for minimal non-overlapping translation within safeInset
            var bestShift: (dist: CGFloat, delta: CGPoint)?
            for dir in directions {
                var foundDist: CGFloat?
                var step: CGFloat = 8
                while step <= maxShift + 1 {
                    let delta = CGPoint(x: dir.x * step, y: dir.y * step)
                    let shiftedQuad = baseQuad.map { CGPoint(x: $0.x + delta.x, y: $0.y + delta.y) }
                    let inSafe = shiftedQuad.allSatisfy { pt in
                        pt.x >= safeInset && pt.x <= canvasW - safeInset &&
                            pt.y >= safeInset && pt.y <= canvasH - safeInset
                    }
                    if inSafe &&
                        !nodeOverlapsProtected(item.node, item: item, protectedZones: protectedZones, extraDelta: delta) &&
                        !otherTextQuads.contains(where: { satOverlap(shiftedQuad, $0) })
                    {
                        // Binary refine between [step - 8, step]
                        var lo = max(0, step - 8)
                        var hi = step
                        for _ in 0..<6 {
                            let mid = (lo + hi) * 0.5
                            let md = CGPoint(x: dir.x * mid, y: dir.y * mid)
                            let mq = baseQuad.map { CGPoint(x: $0.x + md.x, y: $0.y + md.y) }
                            if !nodeOverlapsProtected(item.node, item: item, protectedZones: protectedZones, extraDelta: md) &&
                                !otherTextQuads.contains(where: { satOverlap(mq, $0) })
                            {
                                hi = mid
                            } else {
                                lo = mid
                            }
                        }
                        foundDist = hi
                        break
                    }
                    step += 8
                }
                if let d = foundDist, d <= maxShift {
                    if bestShift == nil || d < bestShift!.dist - 0.5 {
                        bestShift = (d, CGPoint(x: dir.x * d, y: dir.y * d))
                    }
                }
            }

            if let best = bestShift {
                let dx = Double(best.delta.x.rounded())
                let dy = Double(best.delta.y.rounded())
                var oldPhotoRect: CGRect?
                if case .photo(let p) = item.node {
                    oldPhotoRect = CGRect(x: p.x, y: p.y, width: p.w, height: p.h)
                }
                mutateNode(in: &doc.nodes, at: item.path) { target in
                    translateNode(&target, dx: dx, dy: dy)
                }
                if let pRect = oldPhotoRect {
                    for idx in doc.nodes.indices {
                        switch doc.nodes[idx] {
                        case .use(var u) where u.symbol == "tape":
                            if abs(u.x - Double(pRect.midX)) <= 28 && abs(u.y - (Double(pRect.minY) + 4)) <= 28 {
                                u.x += dx
                                u.y += dy
                                doc.nodes[idx] = .use(u)
                            }
                        case .text(var t):
                            if t.x >= Double(pRect.minX) - 12 && (t.x + t.w) <= Double(pRect.maxX) + 12 &&
                                t.y >= Double(pRect.maxY) - 126 && t.y <= Double(pRect.maxY) + 8
                            {
                                t.x += dx
                                t.y += dy
                                doc.nodes[idx] = .text(t)
                            }
                        default:
                            break
                        }
                    }
                }
                changes.append(ArtboardSolverChange(
                    rule: .R2,
                    nodeId: label,
                    action: "translate",
                    detail: "Shifted \(label) by (\(Int(dx)), \(Int(dy))) to avoid face safe box",
                    dx: dx,
                    dy: dy
                ))
                continue
            }

            // Step 2: Scale down in 0.05 steps down to 0.60
            var resolvedByScale = false
            var scaleFactor = 0.95
            while scaleFactor >= 0.599 {
                var scaledNode = item.node
                scaleNodeAboutAnchor(&scaledNode, factor: scaleFactor)
                if !nodeOverlapsProtected(scaledNode, item: item, protectedZones: protectedZones) {
                    mutateNode(in: &doc.nodes, at: item.path) { target in
                        scaleNodeAboutAnchor(&target, factor: scaleFactor)
                    }
                    changes.append(ArtboardSolverChange(
                        rule: .R2,
                        nodeId: label,
                        action: "scale",
                        detail: "Scaled \(label) to \(String(format: "%.2f", scaleFactor)) to avoid face safe box",
                        fromValue: "1.00",
                        toValue: String(format: "%.2f", scaleFactor)
                    ))
                    resolvedByScale = true
                    break
                }
                scaleFactor -= 0.05
            }
            if resolvedByScale { continue }

            // Step 3: Decor can be hidden; non-decor text triggers redraw recommendation
            if item.node.role == .decor {
                mutateNode(in: &doc.nodes, at: item.path) { target in
                    hideNode(&target)
                }
                changes.append(ArtboardSolverChange(
                    rule: .R2,
                    nodeId: label,
                    action: "hideDecor",
                    detail: "Hidden decorative element overlapping face safe box"
                ))
            } else {
                redrawRecommended = true
                violations.append(ArtboardSolverViolation(
                    rule: .R2,
                    nodeId: label,
                    message: "Node '\(label)' could not avoid face safe box within 25% translation / 0.6 scale"
                ))
            }
        }
    }

    private static func translateNode(_ node: inout ArtboardNode, dx: Double, dy: Double) {
        switch node {
        case .rect(var n): n.x += dx; n.y += dy; node = .rect(n)
        case .ellipse(var n): n.cx += dx; n.cy += dy; node = .ellipse(n)
        case .line(var n): n.x1 += dx; n.y1 += dy; n.x2 += dx; n.y2 += dy; node = .line(n)
        case .text(var n): n.x += dx; n.y += dy; node = .text(n)
        case .photo(var n): n.x += dx; n.y += dy; node = .photo(n)
        case .group(var n): n.x = (n.x ?? 0) + dx; n.y = (n.y ?? 0) + dy; node = .group(n)
        case .use(var n): n.x += dx; n.y += dy; node = .use(n)
        case .path(let n):
            // Wrap path in a translated group? Better: preserve node type if group, else translate coords via group
            let wrapped = ArtboardGroupNode(x: dx, y: dy, children: [.path(n)])
            node = .group(wrapped)
        }
    }

    private static func scaleNodeAboutAnchor(_ node: inout ArtboardNode, factor: Double) {
        switch node {
        case .text(var n):
            let oldW = n.w
            let oldH = n.h
            n.w *= factor
            n.h *= factor
            if n.align == .center {
                n.x += (oldW - n.w) * 0.5
            } else if n.align == .end {
                n.x += (oldW - n.w)
            }
            n.y += (oldH - n.h) * 0.5
            if let sz = n.size {
                n.size = max(12, sz * factor)
            }
            node = .text(n)
        case .rect(var n):
            let cx = n.x + n.w * 0.5
            let cy = n.y + n.h * 0.5
            n.w *= factor; n.h *= factor
            n.x = cx - n.w * 0.5; n.y = cy - n.h * 0.5
            node = .rect(n)
        case .ellipse(var n):
            n.rx *= factor; n.ry *= factor
            node = .ellipse(n)
        case .use(var n):
            n.scale = (n.scale ?? 1.0) * factor
            node = .use(n)
        case .group(var n):
            n.scale = (n.scale ?? 1.0) * factor
            node = .group(n)
        default:
            break
        }
    }

    private static func hideNode(_ node: inout ArtboardNode) {
        switch node {
        case .rect(var n): n.opacity = 0; node = .rect(n)
        case .ellipse(var n): n.opacity = 0; node = .ellipse(n)
        case .line(var n): n.opacity = 0; node = .line(n)
        case .path(var n): n.opacity = 0; node = .path(n)
        case .text(var n): n.opacity = 0; node = .text(n)
        case .group(var n): n.opacity = 0; node = .group(n)
        case .use(var n): n.opacity = 0; node = .use(n)
        case .photo: break
        }
    }

    // MARK: - R4 Pass: OKLCH / WCAG Contrast Floor

    /// Post-R1 editorial guard: whenever the canvas has light paper and NO non-decor photo touches the top
    /// (or bottom) canvas edge, strips any dangling `topScrim` / `bottomScrim` floating over exposed light paper
    /// and switches exposed light masthead typography/rules to crisp dark paper ink.
    private static func stripOrphanedEdgeScrimsOnLightPaper(
        doc: inout ArtboardDocument,
        changes: inout [ArtboardSolverChange]
    ) {
        let canvasBgLum: Double = {
            if case .solid(let bgCol) = doc.designSystem.resolvePaint(doc.canvas.background, currentColor: nil) {
                return bgCol.relativeLuminance
            }
            return 0.9
        }()
        guard canvasBgLum > 0.45 else { return }

        // If a full-bleed diffused atmospheric backdrop covers the canvas, paper is NOT exposed.
        let flat = flattenDocument(doc)
        let hasFullBleedAtmosphericBackdrop = flat.contains { item in
            guard case .photo(let p) = item.node,
                  p.role == .decor,
                  (p.grade?.atmosphericBlurRadius ?? 0) > 1.0
            else { return false }
            let r = CGRect(x: p.x, y: p.y, width: p.w, height: p.h).applying(item.transform)
            return r.minY <= 12.0 && r.maxY >= doc.canvas.height - 12.0
        }
        guard !hasFullBleedAtmosphericBackdrop else { return }

        var minPhotoY = Double.greatestFiniteMagnitude
        var maxPhotoY = -Double.greatestFiniteMagnitude
        var foundPhoto = false
        for item in flat {
            guard case .photo(let p) = item.node, p.role != .decor else { continue }
            let r = CGRect(x: p.x, y: p.y, width: p.w, height: p.h).applying(item.transform)
            minPhotoY = min(minPhotoY, Double(r.minY))
            maxPhotoY = max(maxPhotoY, Double(r.maxY))
            foundPhoto = true
        }
        guard foundPhoto else { return }

        let topExposed = minPhotoY > 40.0
        let bottomExposed = maxPhotoY < (doc.canvas.height - 40.0)
        guard topExposed || bottomExposed else { return }

        var removedScrimIds: [String] = []
        doc.nodes.removeAll { node in
            guard case .rect(let r) = node else { return false }
            if topExposed && r.fill == "topScrim" && r.y <= 40.0 {
                removedScrimIds.append(r.id ?? "topScrim")
                return true
            }
            if bottomExposed && r.fill == "bottomScrim" && (r.y + r.h) >= (doc.canvas.height - 40.0) {
                removedScrimIds.append(r.id ?? "bottomScrim")
                return true
            }
            return false
        }

        let darkInk = doc.designSystem.palette["ink"] ?? "#1E1C1A"
        let darkMuted = doc.designSystem.palette["muted"] ?? "#5A534A"
        let darkRule = doc.designSystem.palette["rule"] ?? "#BFB6A8"

        if !removedScrimIds.isEmpty {
            for sid in removedScrimIds {
                changes.append(ArtboardSolverChange(
                    rule: .R1,
                    nodeId: sid,
                    action: "orphanedScrimRemoved",
                    detail: "Stripped edge scrim gradient floating over exposed light paper"
                ))
            }
        }

        for idx in doc.nodes.indices {
            switch doc.nodes[idx] {
            case .text(var t):
                let centerY = t.y + t.h * 0.5
                let onTopBarePaper = topExposed && centerY < minPhotoY
                let onBottomBarePaper = bottomExposed && centerY > maxPhotoY
                if onTopBarePaper || onBottomBarePaper {
                    let currentFill = t.fill ?? doc.designSystem.fonts[t.style]?.fill ?? "#FAF8F4"
                    if case .solid(let col) = doc.designSystem.resolvePaint(currentFill, currentColor: nil),
                       col.relativeLuminance > 0.48
                    {
                        t.fill = (t.role == .label || t.role == .caption) ? darkMuted : darkInk
                        t.badge = nil
                        doc.nodes[idx] = .text(t)
                    }
                }
            case .line(var l):
                let onTopBarePaper = topExposed && max(l.y1, l.y2) < minPhotoY
                let onBottomBarePaper = bottomExposed && min(l.y1, l.y2) > maxPhotoY
                if onTopBarePaper || onBottomBarePaper {
                    if case .solid(let col) = doc.designSystem.resolvePaint(l.stroke, currentColor: nil),
                       col.relativeLuminance > 0.55
                    {
                        l.stroke = darkRule
                        doc.nodes[idx] = .line(l)
                    }
                }
            default:
                break
            }
        }
    }

    private static func runR4Pass(
        doc: inout ArtboardDocument,
        flat: [FlattenedItem],
        assets: [String: ArtboardAssetMeta],
        photoCrops: [String: CGRect],
        imageProvider: ((String) -> CGImage?)?,
        allowAutoBadge: Bool,
        changes: inout [ArtboardSolverChange],
        violations: inout [ArtboardSolverViolation]
    ) {
        let ds = doc.designSystem
        let canvasRect = CGRect(x: 0, y: 0, width: doc.canvas.width, height: doc.canvas.height)

        func interpolateGradient(
            _ g: ArtboardGradient,
            at localPt: CGPoint,
            in bbox: CGRect,
            currentColor: String?,
            nodeOpacity: Double
        ) -> (lum: Double, alpha: Double) {
            let sortedStops = g.stops.sorted { $0.offset < $1.offset }
            guard !sortedStops.isEmpty else { return (0.0, 0.0) }

            let sx = Double(bbox.minX) + g.x1 * Double(bbox.width)
            let sy = Double(bbox.minY) + g.y1 * Double(bbox.height)
            let ex = Double(bbox.minX) + g.x2 * Double(bbox.width)
            let ey = Double(bbox.minY) + g.y2 * Double(bbox.height)
            let vx = ex - sx
            let vy = ey - sy
            let lenSq = vx * vx + vy * vy
            let t: Double
            if lenSq > 1e-6 {
                let rawT = ((Double(localPt.x) - sx) * vx + (Double(localPt.y) - sy) * vy) / lenSq
                t = min(1.0, max(0.0, rawT))
            } else {
                t = 0.5
            }

            func stopLumAndAlpha(_ stop: ArtboardGradientStop) -> (Double, Double) {
                let c = ds.resolveSolidColor(stop.color, currentColor: currentColor)
                let a = min(1.0, max(0.0, c.a * (stop.opacity ?? 1.0) * nodeOpacity))
                return (c.relativeLuminance, a)
            }

            if t <= sortedStops.first!.offset {
                return stopLumAndAlpha(sortedStops.first!)
            }
            if t >= sortedStops.last!.offset {
                return stopLumAndAlpha(sortedStops.last!)
            }
            for i in 0..<(sortedStops.count - 1) {
                let s0 = sortedStops[i]
                let s1 = sortedStops[i + 1]
                if t >= s0.offset && t <= s1.offset {
                    let span = max(1e-6, s1.offset - s0.offset)
                    let frac = (t - s0.offset) / span
                    let (l0, a0) = stopLumAndAlpha(s0)
                    let (l1, a1) = stopLumAndAlpha(s1)
                    return (l0 + (l1 - l0) * frac, a0 + (a1 - a0) * frac)
                }
            }
            return stopLumAndAlpha(sortedStops.last!)
        }

        func paintSample(
            _ paintToken: String?,
            at localPt: CGPoint,
            in bbox: CGRect,
            currentColor: String?,
            nodeOpacity: Double
        ) -> (lum: Double, alpha: Double) {
            switch ds.resolvePaint(paintToken, currentColor: currentColor) {
            case .solid(let c):
                return (c.relativeLuminance, min(1.0, max(0.0, c.a * nodeOpacity)))
            case .gradient(let g):
                return interpolateGradient(g, at: localPt, in: bbox, currentColor: currentColor, nodeOpacity: nodeOpacity)
            case .none:
                return (0.0, 0.0)
            }
        }

        func paintLuminances(_ paintToken: String?, currentColor: String?) -> [Double] {
            switch ds.resolvePaint(paintToken, currentColor: currentColor) {
            case .solid(let c):
                return [c.relativeLuminance]
            case .gradient(let g):
                let visible = g.stops.compactMap { stop -> Double? in
                    let c = ds.resolveSolidColor(stop.color, currentColor: currentColor)
                    let a = c.a * (stop.opacity ?? 1.0)
                    return a >= 0.15 ? c.relativeLuminance : nil
                }
                return visible.isEmpty ? [0.0] : visible
            case .none:
                return [0.0]
            }
        }

        let canvasCenterPt = CGPoint(x: doc.canvas.width * 0.5, y: doc.canvas.height * 0.5)
        let canvasBgLum = paintSample(
            doc.canvas.background,
            at: canvasCenterPt,
            in: canvasRect,
            currentColor: nil,
            nodeOpacity: 1.0
        ).lum

        func compositedBackgroundLuminance(
            at canvasPt: CGPoint,
            belowZ z: Int,
            fgLum: Double,
            textW: Double,
            textH: Double
        ) -> Double {
            var overlays: [(lum: Double, alpha: Double)] = []
            var baseLum: Double?

            for idx in stride(from: min(z - 1, flat.count - 1), through: 0, by: -1) {
                let it = flat[idx]
                guard it.opacity >= 0.03 else { continue }
                let inv = it.transform.inverted()
                let localPt = canvasPt.applying(inv)

                switch it.node {
                case .rect(let r):
                    let rect = CGRect(x: r.x, y: r.y, width: r.w, height: r.h)
                    if let fill = r.fill, fill != "none", rect.contains(localPt) {
                        let sample = paintSample(fill, at: localPt, in: rect, currentColor: it.currentColor, nodeOpacity: it.opacity)
                        if sample.alpha >= 0.98 {
                            baseLum = sample.lum
                        } else if sample.alpha >= 0.03 {
                            overlays.append(sample)
                        }
                    }
                case .ellipse(let e):
                    if let fill = e.fill, fill != "none" {
                        let dx = (Double(localPt.x) - e.cx) / max(1e-6, e.rx)
                        let dy = (Double(localPt.y) - e.cy) / max(1e-6, e.ry)
                        if dx * dx + dy * dy <= 1.0 {
                            let bbox = CGRect(x: e.cx - e.rx, y: e.cy - e.ry, width: 2 * e.rx, height: 2 * e.ry)
                            let sample = paintSample(fill, at: localPt, in: bbox, currentColor: it.currentColor, nodeOpacity: it.opacity)
                            if sample.alpha >= 0.98 {
                                baseLum = sample.lum
                            } else if sample.alpha >= 0.03 {
                                overlays.append(sample)
                            }
                        }
                    }
                case .path(let p):
                    if let fill = p.fill, fill != "none",
                       let parsed = try? ArtboardSVGPathParser.parse(p.d),
                       parsed.polygons.contains(where: { pointInPolygon(localPt, $0) })
                    {
                        let bbox = leafLocalBBox(for: it.node)
                        let sample = paintSample(fill, at: localPt, in: bbox, currentColor: it.currentColor, nodeOpacity: it.opacity)
                        if sample.alpha >= 0.98 {
                            baseLum = sample.lum
                        } else if sample.alpha >= 0.03 {
                            overlays.append(sample)
                        }
                    }
                case .text(let t):
                    let bbox = leafLocalBBox(for: it.node)
                    if let badge = t.badge, bbox.contains(localPt) {
                        let sample = paintSample(badge.fill, at: localPt, in: bbox, currentColor: it.currentColor, nodeOpacity: it.opacity)
                        if sample.alpha >= 0.98 {
                            baseLum = sample.lum
                        } else if sample.alpha >= 0.03 {
                            overlays.append(sample)
                        }
                    }
                case .photo(let p):
                    let (win, mask) = ArtboardMaskGeometry.photoWindow(for: p)
                    if win.contains(localPt) {
                        let photoLum: Double
                        if let asset = assets[p.asset] {
                            let drawWin = resolvedPhotoDrawWindow(photo: p, asset: asset, window: win)
                            if p.cropIntent == .fitWhole && !drawWin.contains(localPt) {
                                // Point sits on the archival paper margin around an uncropped fitWhole print
                                photoLum = ds.resolveSolidColor(
                                    "paper",
                                    currentColor: nil,
                                    fallback: ArtboardColor(space: .displayP3, r: 0.96, g: 0.945, b: 0.92, a: 1.0)
                                ).relativeLuminance
                            } else if let cgImage = imageProvider?(asset.file) ?? ArtboardBuiltInLibrary.loadCGImage(for: asset.file) {
                                let crop = photoCrops[pathKey(it.path)]
                                    ?? (p.id.flatMap { photoCrops[$0] })
                                    ?? computeCropRect(photo: p, asset: asset).crop
                                let s = Double(drawWin.width) / max(1, Double(crop.width))
                                let sx = Double(crop.minX) + (Double(localPt.x) - Double(drawWin.minX)) / s
                                let sy = Double(crop.minY) + (Double(localPt.y) - Double(drawWin.minY)) / s
                                let rw = max(8, textW / 3.0 / s)
                                let rh = max(8, textH / 3.0 / s)
                                let sampleRect = CGRect(x: sx - rw * 0.5, y: sy - rh * 0.5, width: rw, height: rh)
                                let (meanLum, stdLum) = sampleImageRegionLuminance(
                                    cgImage: cgImage,
                                    assetPixelSize: asset.cgPixelSize,
                                    rect: sampleRect,
                                    grade: p.grade
                                )
                                let extreme = fgLum < meanLum ? min(1, meanLum + stdLum * 0.6) : max(0, meanLum - stdLum * 0.6)
                                photoLum = meanLum + (extreme - meanLum) * 0.5
                            } else {
                                photoLum = 0.25
                            }
                        } else {
                            photoLum = 0.25
                        }
                        if it.opacity >= 0.98 {
                            baseLum = photoLum
                        } else {
                            overlays.append((photoLum, it.opacity))
                        }
                    } else if (mask.shape == .polaroid || mask.shape == .stampNotch) &&
                        CGRect(x: p.x, y: p.y, width: p.w, height: p.h).contains(localPt)
                    {
                        let bbox = CGRect(x: p.x, y: p.y, width: p.w, height: p.h)
                        let sample = paintSample(mask.frameFill, at: localPt, in: bbox, currentColor: it.currentColor, nodeOpacity: it.opacity)
                        if sample.alpha >= 0.98 {
                            baseLum = sample.lum
                        } else if sample.alpha >= 0.03 {
                            overlays.append(sample)
                        }
                    }
                default:
                    break
                }

                if baseLum != nil { break }
            }

            var lum = baseLum ?? paintSample(
                doc.canvas.background,
                at: canvasPt,
                in: canvasRect,
                currentColor: nil,
                nodeOpacity: 1.0
            ).lum

            for layer in overlays.reversed() {
                lum = layer.alpha * layer.lum + (1.0 - layer.alpha) * lum
            }
            return lum
        }

        for item in flat {
            guard item.inSymbol == nil,
                  case .text(var tNode) = item.node,
                  tNode.role != .decor,
                  item.opacity >= 0.03
            else { continue }

            let label = tNode.id ?? String(tNode.text.prefix(14))
            let style = doc.resolveTextStyle(for: tNode)
            let isLarge = tNode.role == .headline || style.size >= 48 || (style.weight.cssWeight >= 700 && style.size >= 38)
            let targetRatio = isLarge ? 3.0 : 4.5

            let fgColor = ds.resolveSolidColor(style.fill, currentColor: item.currentColor)
            let fgLum = fgColor.relativeLuminance

            var sampleLums: [Double] = []
            if let stroke = tNode.stroke, stroke.width >= 2 {
                sampleLums = paintLuminances(stroke.color, currentColor: item.currentColor)
            } else if let badge = tNode.badge {
                sampleLums = paintLuminances(badge.fill, currentColor: item.currentColor)
            } else {
                let uSamples = [0.1, 0.5, 0.9]
                let vSamples = [0.2, 0.5, 0.8]
                sampleLums.reserveCapacity(uSamples.count * vSamples.count)
                for u in uSamples {
                    for v in vSamples {
                        let localSample = CGPoint(x: tNode.x + tNode.w * u, y: tNode.y + tNode.h * v)
                        let canvasSample = localSample.applying(item.transform)
                        let bLum = compositedBackgroundLuminance(
                            at: canvasSample,
                            belowZ: item.z,
                            fgLum: fgLum,
                            textW: tNode.w,
                            textH: tNode.h
                        )
                        sampleLums.append(bLum)
                    }
                }
            }

            guard !sampleLums.isEmpty else { continue }

            var worstContrast = Double.greatestFiniteMagnitude
            var worstBgLum = sampleLums[0]
            for bLum in sampleLums {
                let c = ArtboardColor.contrastRatio(fgLum, bLum)
                if c < worstContrast {
                    worstContrast = c
                    worstBgLum = bLum
                }
            }

            guard worstContrast < targetRatio - 0.01 else { continue }

            let sortedLums = sampleLums.sorted()
            let medianBgLum = sortedLums[sortedLums.count / 2]
            let p75BgLum = sortedLums[min(sortedLums.count - 1, (sortedLums.count * 3) / 4)]
            let textCenterCanvas = CGPoint(x: tNode.x + tNode.w * 0.5, y: tNode.y + tNode.h * 0.5).applying(item.transform)
            let sitsOverDarkScrimOrAtmosphericBackdrop = flat.prefix(item.z).contains { prev in
                switch prev.node {
                case .photo(let p) where p.role == .decor && (p.grade?.atmosphericBlurRadius ?? 0) > 1.0:
                    return true
                case .rect(let r) where r.fill == "topScrim" || r.fill == "bottomScrim":
                    let localPt = textCenterCanvas.applying(prev.transform.inverted())
                    return CGRect(x: r.x, y: r.y, width: r.w, height: r.h).contains(localPt)
                default:
                    return false
                }
            }
            let isDarkBackground = (medianBgLum < 0.24)
                || (canvasBgLum < 0.14 && medianBgLum < 0.32)
                || (sitsOverDarkScrimOrAtmosphericBackdrop && fgLum >= 0.45 && medianBgLum < 0.44)
            let isLightHeadline = isLarge && fgLum >= 0.45

            if isDarkBackground {
                // On a dark poster / predominantly dark background, light headlines must NEVER be reverse-darkened
                // into muddy dark gray-brown due to isolated bright highlights or midtone overlaps.
                let passCount = sampleLums.filter { ArtboardColor.contrastRatio(fgLum, $0) >= targetRatio - 0.05 }.count
                let medianPasses = ArtboardColor.contrastRatio(fgLum, medianBgLum) >= targetRatio - 0.05
                if isLightHeadline && medianPasses && passCount * 3 >= sampleLums.count * 2 {
                    // Already bright and clearly legible over >= 2/3 of its dark footprint; only nudge brighter if helpful.
                    if fgLum < 0.85,
                       let brightened = fgColor.adjustedForContrast(
                           against: p75BgLum,
                           targetRatio: targetRatio + 0.05,
                           allowedDirections: [1.0]
                       ),
                       brightened.color.relativeLuminance > fgLum + 0.02
                    {
                        let fromStr = style.fill
                        let toStr = brightened.color.cssString
                        tNode.fill = toStr
                        mutateNode(in: &doc.nodes, at: item.path) { $0 = .text(tNode) }
                        changes.append(ArtboardSolverChange(
                            rule: .R4,
                            nodeId: label,
                            action: "lightness",
                            detail: String(format: "Brightened OKLCH lightness on dark background (contrast %.2f -> >= %.1f)", worstContrast, targetRatio),
                            fromValue: fromStr,
                            toValue: toStr
                        ))
                    }
                    continue
                }

                // Prefer brightening strictly upward so text on dark backgrounds stays luminous and legible.
                let brightenTargetLum = isLightHeadline ? max(medianBgLum, p75BgLum) : worstBgLum
                if let brightened = fgColor.adjustedForContrast(
                    against: worstBgLum,
                    targetRatio: targetRatio + 0.05,
                    allowedDirections: [1.0]
                ) ?? (brightenTargetLum < worstBgLum
                    ? fgColor.adjustedForContrast(
                        against: brightenTargetLum,
                        targetRatio: targetRatio + 0.05,
                        allowedDirections: [1.0]
                    )
                    : nil),
                    ArtboardColor.contrastRatio(brightened.color.relativeLuminance, medianBgLum) >= targetRatio - 0.05
                {
                    let fromStr = style.fill
                    let toStr = brightened.color.cssString
                    tNode.fill = toStr
                    mutateNode(in: &doc.nodes, at: item.path) { $0 = .text(tNode) }
                    changes.append(ArtboardSolverChange(
                        rule: .R4,
                        nodeId: label,
                        action: "lightness",
                        detail: String(format: "Adjusted OKLCH lightness upward on dark background (contrast %.2f -> >= %.1f)", worstContrast, targetRatio),
                        fromValue: fromStr,
                        toValue: toStr
                    ))
                } else if !allowAutoBadge {
                    // Editorial real-photo path: NEVER attach rounded pill/capsule `autoBadge` patches!
                    // Lift text to crisp high-contrast ivory with a subtle borderless optical shadow only when over a photo.
                    let fromStr = style.fill
                    tNode.fill = "#FAF7F2"
                    tNode.badge = nil
                    if tNode.shadow == nil {
                        tNode.shadow = ArtboardShadow(
                            dx: 0,
                            dy: 1.5,
                            blur: isLarge ? 14 : 9,
                            color: "color(display-p3 0.04 0.04 0.05 / 0.52)"
                        )
                    }
                    mutateNode(in: &doc.nodes, at: item.path) { $0 = .text(tNode) }
                    changes.append(ArtboardSolverChange(
                        rule: .R4,
                        nodeId: label,
                        action: "editorialContrastInk",
                        detail: "Elevated ink to crisp off-white with soft optical shadow (autoBadge disabled)",
                        fromValue: fromStr,
                        toValue: "#FAF7F2"
                    ))
                } else {
                    // Background crosses bright highlights on a dark poster -> use a dark translucent scrim plate
                    // and lift text directly to crisp editorial off-white (>= 9.5:1) instead of murky dark charcoal grey.
                    let darkPlateBase: ArtboardColor = {
                        if case .solid(let canvasCol) = ds.resolvePaint(doc.canvas.background, currentColor: nil),
                           canvasCol.relativeLuminance < 0.14
                        {
                            return canvasCol
                        }
                        return ArtboardColor(space: .displayP3, r: 0.08, g: 0.09, b: 0.11, a: 1.0)
                    }()
                    let scrimFill = darkPlateBase.withAlpha(0.84).cssString
                    tNode.badge = ArtboardTextBadge(fill: scrimFill, padX: 12, padY: 6, radius: 10)
                    let badgeLum = darkPlateBase.relativeLuminance
                    let highContrastOnDarkTarget = max(targetRatio, 14.5)
                    if ArtboardColor.contrastRatio(fgLum, badgeLum) < highContrastOnDarkTarget {
                        if let lightFix = fgColor.adjustedForContrast(
                            against: badgeLum,
                            targetRatio: highContrastOnDarkTarget + 0.25,
                            allowedDirections: [1.0]
                        ), ArtboardColor.contrastRatio(lightFix.color.relativeLuminance, badgeLum) >= highContrastOnDarkTarget - 0.1 {
                            tNode.fill = lightFix.color.cssString
                        } else {
                            tNode.fill = "#FAF7F2"
                        }
                    }
                    mutateNode(in: &doc.nodes, at: item.path) { $0 = .text(tNode) }
                    changes.append(ArtboardSolverChange(
                        rule: .R4,
                        nodeId: label,
                        action: "autoBadge",
                        detail: "Added dark translucent scrim plate and lifted text to high-contrast off-white (>= \(String(format: "%.1f", highContrastOnDarkTarget)))"
                    ))
                }
                continue
            }

            // Light or bright background context: allow normal OKLCH lightness shift when it satisfies all sampled regions.
            if let fixed = fgColor.adjustedForContrast(against: worstBgLum, targetRatio: targetRatio + 0.05) {
                let fixedLum = fixed.color.relativeLuminance
                let fixedWorstContrast = sampleLums.map { ArtboardColor.contrastRatio(fixedLum, $0) }.min() ?? 0
                if fixedWorstContrast >= targetRatio - 0.15 || fixedWorstContrast > worstContrast + 0.25 {
                    let fromStr = style.fill
                    let toStr = fixed.color.cssString
                    tNode.fill = toStr
                    mutateNode(in: &doc.nodes, at: item.path) { $0 = .text(tNode) }
                    changes.append(ArtboardSolverChange(
                        rule: .R4,
                        nodeId: label,
                        action: "lightness",
                        detail: String(format: "Adjusted OKLCH lightness (contrast %.2f -> >= %.1f)", worstContrast, targetRatio),
                        fromValue: fromStr,
                        toValue: toStr
                    ))
                    continue
                }
            }

            if !allowAutoBadge {
                // Editorial real-photo path: NEVER attach rounded white `autoBadge` patches!
                // Choose whichever crisp ink (deep editorial ink vs ivory) achieves higher contrast against median background,
                // adding a soft borderless optical shadow only if sitting directly over a busy photo region.
                let fromStr = style.fill
                let paperInkHex = doc.designSystem.palette["ink"] ?? "#1E1C1A"
                let darkInkLum = (ArtboardColor.parse(paperInkHex) ?? ArtboardColor(space: .displayP3, r: 0.12, g: 0.11, b: 0.10, a: 1.0)).relativeLuminance
                let ivoryLum = (ArtboardColor.parse("#FAF7F2") ?? .white).relativeLuminance
                let darkMedianContrast = ArtboardColor.contrastRatio(darkInkLum, medianBgLum)
                let lightMedianContrast = ArtboardColor.contrastRatio(ivoryLum, medianBgLum)
                // Preserve cohesive luminous white typography over mid/dark atmospheric backdrops instead of flipping to dark charcoal.
                let preferIvoryOverMidBackdrop = (fgLum >= 0.45 && medianBgLum < 0.38 && lightMedianContrast >= 3.2)
                let chosenFill = (preferIvoryOverMidBackdrop || lightMedianContrast > darkMedianContrast) ? "#FAF7F2" : paperInkHex
                tNode.fill = chosenFill
                tNode.badge = nil
                let textCenter = CGPoint(x: tNode.x + tNode.w * 0.5, y: tNode.y + tNode.h * 0.5).applying(item.transform)
                let sitsOverPhoto = flat.prefix(item.z).contains { prev in
                    guard case .photo(let p) = prev.node, p.role != .decor else { return false }
                    let localPt = textCenter.applying(prev.transform.inverted())
                    return CGRect(x: p.x, y: p.y, width: p.w, height: p.h).contains(localPt)
                }
                if sitsOverPhoto && tNode.shadow == nil {
                    let shadowColor = (chosenFill == "#FAF7F2")
                        ? "color(display-p3 0.04 0.04 0.05 / 0.50)"
                        : "color(display-p3 0.98 0.97 0.95 / 0.42)"
                    tNode.shadow = ArtboardShadow(dx: 0, dy: 1.5, blur: isLarge ? 12 : 8, color: shadowColor)
                }
                mutateNode(in: &doc.nodes, at: item.path) { $0 = .text(tNode) }
                changes.append(ArtboardSolverChange(
                    rule: .R4,
                    nodeId: label,
                    action: "editorialContrastInk",
                    detail: "Selected highest-contrast editorial ink without rounded badge patch",
                    fromValue: fromStr,
                    toValue: chosenFill
                ))
                continue
            }

            // Background too busy for pure lightness fix -> auto add translucent paper badge with crisp dark ink (>= 7.0:1)
            let paperFill = doc.designSystem.palette["paper"] != nil
                ? (ArtboardColor.parse(doc.designSystem.palette["paper"] ?? "#F5F2EA") ?? .white).withAlpha(0.85).cssString
                : "color(display-p3 0.96 0.95 0.92 / 0.85)"
            tNode.badge = ArtboardTextBadge(fill: paperFill, padX: 12, padY: 6, radius: 10)
            let badgeLum = (ArtboardColor.parse(paperFill) ?? .white).relativeLuminance
            let highContrastOnPaperTarget = max(targetRatio, 7.0)
            if ArtboardColor.contrastRatio(fgLum, badgeLum) < highContrastOnPaperTarget {
                if let darkFix = fgColor.adjustedForContrast(
                    against: badgeLum,
                    targetRatio: highContrastOnPaperTarget + 0.25,
                    allowedDirections: [-1.0]
                ), ArtboardColor.contrastRatio(darkFix.color.relativeLuminance, badgeLum) >= highContrastOnPaperTarget - 0.1 {
                    tNode.fill = darkFix.color.cssString
                } else {
                    tNode.fill = "#1E1C1A"
                }
            }
            mutateNode(in: &doc.nodes, at: item.path) { $0 = .text(tNode) }
            changes.append(ArtboardSolverChange(
                rule: .R4,
                nodeId: label,
                action: "autoBadge",
                detail: "Added translucent badge plate and darkened ink for crisp editorial contrast (>= \(String(format: "%.1f", highContrastOnPaperTarget)))"
            ))
        }
    }

    private static func sampleImageRegionLuminance(
        cgImage: CGImage,
        assetPixelSize: CGSize,
        rect: CGRect,
        grade: ArtboardPhotoGrade?
    ) -> (mean: Double, stdDev: Double) {
        let scaleX = CGFloat(cgImage.width) / max(1, assetPixelSize.width)
        let scaleY = CGFloat(cgImage.height) / max(1, assetPixelSize.height)
        let imgRect = CGRect(
            x: max(0, min(CGFloat(cgImage.width - 1), rect.minX * scaleX)),
            y: max(0, min(CGFloat(cgImage.height - 1), rect.minY * scaleY)),
            width: max(1, rect.width * scaleX),
            height: max(1, rect.height * scaleY)
        ).intersection(CGRect(x: 0, y: 0, width: cgImage.width, height: cgImage.height))
        guard !imgRect.isEmpty, let cropped = cgImage.cropping(to: imgRect.integral) else {
            return (0.25, 0.15)
        }

        // Downsample cropped region to a tiny 16x16 sRGB bitmap for fast deterministic luminance mean & std
        let sw = 16
        let sh = 16
        var pixels = [UInt8](repeating: 0, count: sw * sh * 4)
        let srgb = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: &pixels,
            width: sw,
            height: sh,
            bitsPerComponent: 8,
            bytesPerRow: sw * 4,
            space: srgb,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return (0.25, 0.15)
        }
        ctx.interpolationQuality = .low
        ctx.draw(cropped, in: CGRect(x: 0, y: 0, width: sw, height: sh))

        let fade = grade?.fade ?? 0
        let exposureMul = pow(2.0, grade?.exposure ?? 0)
        let isAtmosphericBlur = (grade?.atmosphericBlurRadius ?? 0) > 1.0
        var lums: [Double] = []
        lums.reserveCapacity(sw * sh)
        for i in stride(from: 0, to: pixels.count, by: 4) {
            let r = min(1.0, Double(pixels[i]) / 255.0 * exposureMul)
            let g = min(1.0, Double(pixels[i + 1]) / 255.0 * exposureMul)
            let b = min(1.0, Double(pixels[i + 2]) / 255.0 * exposureMul)
            var L = ArtboardColor(space: .srgb, r: r, g: g, b: b).relativeLuminance
            L = L * (1.0 - fade) + fade * 0.9
            lums.append(L)
        }
        var mean = lums.reduce(0, +) / Double(max(1, lums.count))
        var stdDev = sqrt(lums.reduce(0) { $0 + ($1 - mean) * ($1 - mean) } / Double(max(1, lums.count)))

        if isAtmosphericBlur {
            // Atmospheric Gaussian backdrop (`radius ~68` + chroma damping + dark gallery veil) blends broad image luminance
            // and shifts brightness downward (-0.06..-0.10). Blend with full-frame average so bright top skies don't fool R4
            // into treating a diffused charcoal top band as bright white paper.
            var fullPixels = [UInt8](repeating: 0, count: sw * sh * 4)
            if let fullCtx = CGContext(
                data: &fullPixels,
                width: sw,
                height: sh,
                bitsPerComponent: 8,
                bytesPerRow: sw * 4,
                space: srgb,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ) {
                fullCtx.interpolationQuality = .low
                fullCtx.draw(cgImage, in: CGRect(x: 0, y: 0, width: sw, height: sh))
                var fullSum = 0.0
                for i in stride(from: 0, to: fullPixels.count, by: 4) {
                    let fr = Double(fullPixels[i]) / 255.0
                    let fg = Double(fullPixels[i + 1]) / 255.0
                    let fb = Double(fullPixels[i + 2]) / 255.0
                    fullSum += ArtboardColor(space: .srgb, r: fr, g: fg, b: fb).relativeLuminance
                }
                let fullMean = fullSum / Double(sw * sh)
                mean = mean * 0.45 + fullMean * 0.55
            }
            // Mirror ArtboardNativeRenderer atmospheric brightness damping (-0.06..-0.10) & subtle dark veil
            let brightnessShift = mean > 0.62 ? 0.14 : 0.09
            mean = max(0.02, mean - brightnessShift)
            if mean <= 0.50 {
                mean = mean * 0.88 + 0.018 * 0.12
            }
            stdDev *= 0.35
        }

        return (mean, stdDev)
    }

    // MARK: - Polygon / SAT Geometry Primitives

    static func pointInPolygon(_ pt: CGPoint, _ poly: [CGPoint]) -> Bool {
        let n = poly.count
        guard n >= 3 else { return false }
        var inside = false
        var j = n - 1
        for i in 0..<n {
            let xi = poly[i].x, yi = poly[i].y
            let xj = poly[j].x, yj = poly[j].y
            if ((yi > pt.y) != (yj > pt.y)) &&
                (pt.x < (xj - xi) * (pt.y - yi) / (yj - yi + 1e-12) + xi)
            {
                inside.toggle()
            }
            j = i
        }
        return inside
    }

    static func clipConvexPolygon(subject: [CGPoint], clipper: [CGPoint]) -> [CGPoint] {
        func isInside(_ p: CGPoint, _ a: CGPoint, _ b: CGPoint) -> Bool {
            (b.x - a.x) * (p.y - a.y) - (b.y - a.y) * (p.x - a.x) >= 0
        }
        func intersect(_ p1: CGPoint, _ p2: CGPoint, _ a: CGPoint, _ b: CGPoint) -> CGPoint {
            let den = (p1.x - p2.x) * (a.y - b.y) - (p1.y - p2.y) * (a.x - b.x)
            let safeDen = abs(den) < 1e-12 ? 1e-12 : den
            let t = ((p1.x - a.x) * (a.y - b.y) - (p1.y - a.y) * (a.x - b.x)) / safeDen
            return CGPoint(x: p1.x + t * (p2.x - p1.x), y: p1.y + t * (p2.y - p1.y))
        }

        var output = subject
        let n = clipper.count
        for i in 0..<n {
            let a = clipper[i]
            let b = clipper[(i + 1) % n]
            let input = output
            output = []
            guard var s = input.last else { break }
            for e in input {
                if isInside(e, a, b) {
                    if !isInside(s, a, b) {
                        output.append(intersect(s, e, a, b))
                    }
                    output.append(e)
                } else if isInside(s, a, b) {
                    output.append(intersect(s, e, a, b))
                }
                s = e
            }
        }
        return output
    }

    static func satOverlap(_ p: [CGPoint], _ q: [CGPoint]) -> Bool {
        guard p.count >= 3 && q.count >= 3 else { return false }
        for poly in [p, q] {
            let n = poly.count
            for i in 0..<n {
                let p1 = poly[i]
                let p2 = poly[(i + 1) % n]
                let ax = p1.y - p2.y
                let ay = p2.x - p1.x
                var pMin = CGFloat.greatestFiniteMagnitude
                var pMax = -CGFloat.greatestFiniteMagnitude
                for pt in p {
                    let proj = ax * pt.x + ay * pt.y
                    pMin = min(pMin, proj)
                    pMax = max(pMax, proj)
                }
                var qMin = CGFloat.greatestFiniteMagnitude
                var qMax = -CGFloat.greatestFiniteMagnitude
                for pt in q {
                    let proj = ax * pt.x + ay * pt.y
                    qMin = min(qMin, proj)
                    qMax = max(qMax, proj)
                }
                if pMax <= qMin + 1e-4 || qMax <= pMin + 1e-4 {
                    return false
                }
            }
        }
        return true
    }
}
