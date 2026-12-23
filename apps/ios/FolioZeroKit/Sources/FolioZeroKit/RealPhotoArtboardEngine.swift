import CoreGraphics
import CryptoKit
import Foundation

// MARK: - Editable Targets & Output Contracts

public enum ArtboardEditableTextTarget: Equatable, Hashable, Sendable {
    case photoNote(assetToken: String)
    case posterTitle
    case footNote

    public var promptTitle: String {
        switch self {
        case .photoNote: return "给这张照片写句旁注"
        case .posterTitle: return "写个画报标题"
        case .footNote: return "写句票根落款"
        }
    }

    public var placeholder: String {
        switch self {
        case .photoNote: return "比如当时说的一句话，清空即收起"
        case .posterTitle: return "留空则不印标题"
        case .footNote: return "留空则只保留简洁编号"
        }
    }
}

public struct RealPhotoArtboardOutput: Sendable {
    public let document: ArtboardDocument
    public let assets: [String: ArtboardAssetMeta]
    public let layoutKind: RealPhotoArtboardLayoutKind
    public let includedTokens: [String]
    public let heroToken: String
    /// Maps `ArtboardPhotoNode.id` -> `assetToken`
    public let photoNodeTokenMap: [String: String]
    /// Maps `ArtboardTextNode.id` -> editable target (`photoNote` / `posterTitle` / `footNote`)
    public let textNodeBindingMap: [String: ArtboardEditableTextTarget]
    /// Whole-page cache identity bound to project, revision, layout, tokens, content hashes, grades & text.
    public let cacheKey: ArtboardRenderCacheKey
    public let usesAuthenticDate: Bool
    public let usedToneName: String
}

/// Pure on-device offline dynamic layout engine for user real photos.
/// Zero hardcoded demo stories, zero fabricated dates/places, 100% driven by real photo geometry,
/// Vision face/pet boxes, dominant color palette, and user-pinned hero + photo-bound notes.
public enum RealPhotoArtboardEngine {
    public static let canvasWidth: Double = 1200
    public static let canvasHeight: Double = 1600

    // MARK: - Selection Helpers

    /// Picks 1...4 photos for the primary artboard poster.
    /// Always preserves a user-pinned hero and never silently drops 2...4 readable user-picked photos.
    public static func selectPosterFrames(
        from snapshot: FolioSnapshot,
        draft: RealPhotoArtboardDraft
    ) -> (frames: [SemanticFrame], heroToken: String) {
        let eligible = snapshot.eligibleFrames
        guard !eligible.isEmpty else { return ([], "") }
        let byToken = Dictionary(uniqueKeysWithValues: eligible.map { ($0.assetToken, $0) })

        // Determine authoritative hero token (user pinned hero always wins)
        let heroToken: String = {
            if let pinned = snapshot.userLockedCoverToken, byToken[pinned] != nil {
                return pinned
            }
            if let cover = snapshot.coverAssetToken, byToken[cover] != nil {
                return cover
            }
            return MomentsGridPlanner.selectAutoCover(
                from: eligible,
                localMetadata: snapshot.frameLocalMetadata
            )?.assetToken ?? eligible[0].assetToken
        }()

        // Respect explicit user-edited poster token order when valid
        var chosen: [SemanticFrame] = []
        var seen = Set<String>()

        if !draft.selectedTokens.isEmpty {
            for token in draft.selectedTokens where chosen.count < 4 {
                if let frame = byToken[token], seen.insert(token).inserted {
                    chosen.append(frame)
                }
            }
            // Ensure pinned hero is always included
            if !seen.contains(heroToken), let heroFrame = byToken[heroToken] {
                if chosen.count >= 4 {
                    chosen[chosen.count - 1] = heroFrame
                } else {
                    chosen.insert(heroFrame, at: 0)
                }
                seen.insert(heroToken)
            }
            // If user has <= 4 eligible photos, include any newly added readable ones up to 4
            if eligible.count <= 4 {
                for frame in eligible where chosen.count < 4 && seen.insert(frame.assetToken).inserted {
                    chosen.append(frame)
                }
            }
        } else if eligible.count <= 4 {
            // Preserve exact user selection order for 1...4 photos (never silently drop!)
            chosen = eligible
        } else {
            // >4 photos: pick hero + 3 highest-quality distinct frames, preserving original relative order
            if let heroFrame = byToken[heroToken] {
                chosen.append(heroFrame)
                seen.insert(heroToken)
            }
            let rankedOthers = eligible
                .filter { !seen.contains($0.assetToken) }
                .sorted { a, b in
                    let scoreA = candidateVisualScore(a, meta: snapshot.frameLocalMetadata[a.assetToken])
                    let scoreB = candidateVisualScore(b, meta: snapshot.frameLocalMetadata[b.assetToken])
                    return scoreA > scoreB
                }
            var usedClusters = Set(chosen.map(\.clusterId))
            for frame in rankedOthers where chosen.count < 4 {
                if usedClusters.insert(frame.clusterId).inserted {
                    chosen.append(frame)
                    seen.insert(frame.assetToken)
                }
            }
            for frame in rankedOthers where chosen.count < 4 && seen.insert(frame.assetToken).inserted {
                chosen.append(frame)
            }
            // Re-sort selected 4 into their original input order for coherent reading
            let orderIndex = Dictionary(uniqueKeysWithValues: eligible.enumerated().map { ($0.element.assetToken, $0.offset) })
            chosen.sort { (orderIndex[$0.assetToken] ?? 0) < (orderIndex[$1.assetToken] ?? 0) }
        }

        return (chosen, heroToken)
    }

    private static func candidateVisualScore(_ frame: SemanticFrame, meta: FrameLocalMetadata?) -> Double {
        var score = frame.aestheticsScore * 0.55 + frame.sharpnessScore * 0.35
        if frame.containsPortrait == true && meta?.eyesOpenDetected != false {
            score += 0.14
        }
        if let q = meta?.faceCaptureQuality {
            score += q * 0.10
        }
        return score
    }

    // MARK: - Build Dynamic ArtboardDocument

    public static func buildArtboard(
        from snapshot: FolioSnapshot,
        layoutOverride: RealPhotoArtboardLayoutKind? = nil,
        assetStore: LocalAssetStore = .shared,
        imageProvider: ((String) -> CGImage?)? = nil
    ) -> RealPhotoArtboardOutput? {
        let draft = snapshot.resolvedArtboardDraft()
        let layoutKind = layoutOverride ?? draft.layoutKind
        let (selectedFrames, heroToken) = selectPosterFrames(from: snapshot, draft: draft)
        guard !selectedFrames.isEmpty,
              let heroFrame = selectedFrames.first(where: { $0.assetToken == heroToken }) ?? selectedFrames.first
        else {
            return nil
        }

        // Build real asset metadata for each selected photo
        var assets: [String: ArtboardAssetMeta] = [:]
        var hashParts: [String] = []

        for frame in selectedFrames {
            let token = frame.assetToken
            let meta = snapshot.frameLocalMetadata[token]
            let pxSize: CGSize = {
                if let customImg = imageProvider?(token) {
                    return CGSize(width: customImg.width, height: customImg.height)
                }
                if let dims = assetStore.pixelDimensions(for: token) {
                    return dims
                }
                let ratio = max(0.35, min(3.0, frame.aspectRatio))
                if ratio >= 1 {
                    return CGSize(width: 1600, height: (1600.0 / ratio).rounded())
                } else {
                    return CGSize(width: (1600.0 * ratio).rounded(), height: 1600)
                }
            }()

            // Reuse cached Vision face/pet boxes from analysis stage (never silently dropped)
            var faceBoxes: [ArtboardFaceBox] = meta?.detectedFaceBoxes ?? []
            if faceBoxes.isEmpty && (meta?.detectedFaceCount ?? 0) > 0 {
                if let cg = imageProvider?(token) ?? assetStore.loadDownsampledCGImage(for: token, tier: .analysis) {
                    faceBoxes = ArtboardConstraintSolver.detectFacesWithVision(cgImage: cg)
                }
            }

            let salient = [
                ArtboardSalientBox(
                    label: "subject",
                    box: [frame.saliencyBox.x, frame.saliencyBox.y, frame.saliencyBox.width, frame.saliencyBox.height]
                ),
            ]
            assets[token] = ArtboardAssetMeta(
                file: token,
                pixelSize: [max(1, Int(pxSize.width.rounded())), max(1, Int(pxSize.height.rounded()))],
                originalPixelSize: [max(1, Int(pxSize.width.rounded())), max(1, Int(pxSize.height.rounded()))],
                faces: faceBoxes,
                salient: salient,
                observed: Array(frame.semanticTags.prefix(6))
            )

            let cHash = assetStore.contentHash(for: token) ?? token
            let gradeStr = gradeSignature(for: frame, isMono: snapshot.monochromeAssets.contains(token))
            hashParts.append("\(token):\(cHash):\(Int(pxSize.width))x\(Int(pxSize.height)):\(gradeStr)")
        }

        // Authentic capture date (ONLY when verified reliable EXIF timestamp exists; never fabricated!)
        let authenticDate: Date? = resolveAuthenticPosterDate(
            frames: selectedFrames,
            heroToken: heroFrame.assetToken,
            localMetadata: snapshot.frameLocalMetadata,
            assetStore: assetStore
        )

        // Derive photo-grounded paper, ink & accent palette
        let paletteSpec = derivePalette(
            from: selectedFrames,
            toneVariantIndex: draft.toneVariantIndex
        )

        // Optional user-written title & footnote (never fabricate placeholder copy!)
        let userTitle: String? = {
            if let custom = draft.customTitle?.trimmingCharacters(in: .whitespacesAndNewlines), !custom.isEmpty {
                return custom
            }
            if let anchor = snapshot.narrativeAnchor?.trimmingCharacters(in: .whitespacesAndNewlines), !anchor.isEmpty {
                return anchor
            }
            return nil
        }()

        let userFootNote: String? = {
            let trimmed = draft.customFootNote?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            return trimmed.isEmpty ? nil : trimmed
        }()

        let notesByToken: [String: String] = draft.notesByAssetToken.reduce(into: [:]) { acc, pair in
            let cleaned = pair.value.trimmingCharacters(in: .whitespacesAndNewlines)
            if !cleaned.isEmpty {
                acc[pair.key] = cleaned
            }
        }

        var photoNodeTokenMap: [String: String] = [:]
        var textNodeBindingMap: [String: ArtboardEditableTextTarget] = [:]
        let nodes: [ArtboardNode]
        let direction: ArtboardDirection

        switch layoutKind {
        case .thisMoment:
            let built = buildThisMomentNodes(
                frames: selectedFrames,
                heroFrame: heroFrame,
                assets: assets,
                snapshot: snapshot,
                paletteSpec: paletteSpec,
                userTitle: userTitle,
                userFootNote: userFootNote,
                authenticDate: authenticDate,
                notesByToken: notesByToken
            )
            nodes = built.nodes
            photoNodeTokenMap = built.photoMap
            textNodeBindingMap = built.textMap
            direction = ArtboardDirection(
                title: "这一刻",
                concept: "以选定主角为核心的大画幅纪念页与票根落款",
                voice: "克制诚实",
                why: heroFrame.aspectRatio > 1.12
                    ? "主角为横幅画面，横向舒展给足呼吸空间，其余片段沿底缘承接"
                    : "主角为竖幅画面，纵向立住主视觉，其余片段沿侧栏自然排列",
                axes: ArtboardDirectionAxes(
                    layout: heroFrame.aspectRatio > 1.12 ? "横幅主角+底栏片段" : "竖幅主角+右侧分栏",
                    palette: paletteSpec.name,
                    type: "宋体标题 + 苹方旁注 + 等宽编号",
                    material: paletteSpec.materialLabel,
                    density: selectedFrames.count <= 2 ? .airy : .balanced,
                    voice: "私密手记"
                )
            )

        case .fromStart:
            let built = buildFromStartNodes(
                frames: selectedFrames,
                heroFrame: heroFrame,
                assets: assets,
                snapshot: snapshot,
                paletteSpec: paletteSpec,
                userTitle: userTitle,
                authenticDate: authenticDate,
                notesByToken: notesByToken
            )
            nodes = built.nodes
            photoNodeTokenMap = built.photoMap
            textNodeBindingMap = built.textMap
            direction = ArtboardDirection(
                title: "从头看",
                concept: "按真实先后展开的连续分镜手记，在主角那一格放大停顿",
                voice: "叙事分镜",
                why: "保留完整先后顺序，把视觉停顿留给选定的主角那一格",
                axes: ArtboardDirectionAxes(
                    layout: "时间线连续分镜 · 主角停顿放大",
                    palette: paletteSpec.name,
                    type: "苹方正文 + 等宽序号",
                    material: paletteSpec.materialLabel,
                    density: .balanced,
                    voice: "胶片分镜"
                )
            )

        case .magazinePage:
            let built = buildMagazinePageNodes(
                frames: selectedFrames,
                heroFrame: heroFrame,
                assets: assets,
                snapshot: snapshot,
                paletteSpec: paletteSpec,
                userTitle: userTitle,
                authenticDate: authenticDate,
                notesByToken: notesByToken
            )
            nodes = built.nodes
            photoNodeTokenMap = built.photoMap
            textNodeBindingMap = built.textMap
            direction = ArtboardDirection(
                title: "画刊页",
                concept: selectedFrames.count == 1
                    ? (heroFrame.aspectRatio > 1.12 ? "电影宽幅剧照页" : "画刊封面页")
                    : (paletteSpec.prefersPolaroid ? "拍立得手账拼贴" : "画刊双栏编排"),
                voice: "画刊出版",
                why: "按照片横竖比例与实采色板自动匹配纸感与装帧结构",
                axes: ArtboardDirectionAxes(
                    layout: selectedFrames.count == 1 ? "单图画刊" : (paletteSpec.prefersPolaroid ? "拍立得手账" : "双栏画刊"),
                    palette: paletteSpec.name,
                    type: "宋体 + 苹方 + 色标",
                    material: paletteSpec.materialLabel,
                    density: selectedFrames.count == 1 ? .airy : .balanced,
                    voice: "编辑室"
                )
            )
        }

        let designSystem = buildDesignSystem(for: paletteSpec)
        let docId = "real_\(snapshot.tripId)_\(layoutKind.rawValue)_r\(snapshot.projectRevision)_t\(draft.toneVariantIndex)"
        let document = ArtboardDocument(
            id: docId,
            direction: direction,
            canvas: ArtboardCanvas(
                width: canvasWidth,
                height: canvasHeight,
                publishMode: .carousel34,
                background: "paper",
                safeInset: 48
            ),
            designSystem: designSystem,
            nodes: nodes
        )

        let rawSig = (hashParts + [draft.draftSignature, heroFrame.assetToken, userTitle ?? "", paletteSpec.name]).joined(separator: "||")
        let sigDigest = SHA256.hash(data: Data(rawSig.utf8)).prefix(12).map { String(format: "%02x", $0) }.joined()
        let cacheKey = ArtboardRenderCacheKey(
            projectId: snapshot.tripId,
            projectRevision: snapshot.projectRevision,
            documentId: docId,
            scale: 1.0,
            contentSignature: sigDigest
        )

        return RealPhotoArtboardOutput(
            document: document,
            assets: assets,
            layoutKind: layoutKind,
            includedTokens: selectedFrames.map(\.assetToken),
            heroToken: heroFrame.assetToken,
            photoNodeTokenMap: photoNodeTokenMap,
            textNodeBindingMap: textNodeBindingMap,
            cacheKey: cacheKey,
            usesAuthenticDate: authenticDate != nil,
            usedToneName: paletteSpec.name
        )
    }

    // MARK: - Strict Render & Export

    public static func render(
        output: RealPhotoArtboardOutput,
        scale: Double = 0.85,
        strict: Bool = true,
        assetStore: LocalAssetStore = .shared,
        imageProvider: ((String) -> CGImage?)? = nil
    ) -> (image: CGImage?, report: ArtboardSolverResult) {
        let tier: AssetRenderTier = scale >= 0.95 ? .export : .display
        let provider: (String) -> CGImage? = { fileKey in
            if let custom = imageProvider {
                return custom(fileKey)
            }
            return assetStore.loadDownsampledCGImage(for: fileKey, tier: tier)
        }
        let pageKey = ArtboardRenderCacheKey(
            projectId: output.cacheKey.projectId,
            projectRevision: output.cacheKey.projectRevision,
            documentId: output.document.id,
            scale: scale,
            contentSignature: output.cacheKey.contentSignature
        )
        return ArtboardNativeRenderer.shared.solveAndRender(
            document: output.document,
            assets: output.assets,
            imageProvider: provider,
            bindContext: .empty,
            scale: scale,
            allowPlaceholderFallback: !strict,
            cacheNamespace: pageKey.namespaceString
        )
    }

    /// Exports a strictly verified 1200x1600 Display P3 JPEG for a personal real-photo artboard.
    /// Rejects any missing/undecodable photo or unresolved R1 violation so bad files NEVER reach Photos or Share.
    public static func exportStrict1200x1600JPEG(
        from snapshot: FolioSnapshot,
        assetStore: LocalAssetStore = .shared,
        imageProvider: ((String) -> CGImage?)? = nil
    ) -> (fileURL: URL, data: Data, report: ArtboardSolverResult)? {
        guard let output = buildArtboard(from: snapshot, assetStore: assetStore, imageProvider: imageProvider) else {
            return nil
        }
        let (cgOpt, report) = render(
            output: output,
            scale: 1.0,
            strict: true,
            assetStore: assetStore,
            imageProvider: imageProvider
        )
        guard let cg = cgOpt,
              report.unresolvedViolations.isEmpty,
              let jpegData = ArtboardNativeRenderer.shared.exportDisplayP3JPEGData(from: cg, quality: 0.93)
        else {
            return nil
        }

        let exportDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("FolioZeroExports", isDirectory: true)
            .appendingPathComponent("Artboard-\(UUID().uuidString)", isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: exportDir, withIntermediateDirectories: true)
            let fileURL = exportDir.appendingPathComponent("foliozero-artboard-\(output.layoutKind.rawValue).jpg")
            try jpegData.write(to: fileURL, options: [.atomic])
            return (fileURL, jpegData, report)
        } catch {
            return nil
        }
    }

    // MARK: - Interactive Hit-Testing (Normalized 0...1 View Point -> Canvas 1200x1600)

    public static func hitTestPhotoToken(
        atNormalizedPoint normalized: CGPoint,
        in solvedDoc: ArtboardDocument,
        tokenMap: [String: String]
    ) -> String? {
        let pt = CGPoint(
            x: normalized.x * solvedDoc.canvas.width,
            y: normalized.y * solvedDoc.canvas.height
        )
        var matched: String?
        func walk(_ nodes: [ArtboardNode], offset: CGPoint) {
            for node in nodes {
                switch node {
                case .group(let g):
                    walk(g.children, offset: CGPoint(x: offset.x + (g.x ?? 0), y: offset.y + (g.y ?? 0)))
                case .photo(let p):
                    let rect = CGRect(x: p.x + offset.x, y: p.y + offset.y, width: p.w, height: p.h)
                    if rect.contains(pt), let id = p.id, let token = tokenMap[id] {
                        matched = token
                    }
                default:
                    break
                }
            }
        }
        walk(solvedDoc.nodes, offset: .zero)
        return matched
    }

    public static func hitTestEditableText(
        atNormalizedPoint normalized: CGPoint,
        in solvedDoc: ArtboardDocument,
        bindingMap: [String: ArtboardEditableTextTarget]
    ) -> (nodeId: String, target: ArtboardEditableTextTarget, currentText: String)? {
        let pt = CGPoint(
            x: normalized.x * solvedDoc.canvas.width,
            y: normalized.y * solvedDoc.canvas.height
        )
        var matched: (String, ArtboardEditableTextTarget, String)?
        func walk(_ nodes: [ArtboardNode], offset: CGPoint) {
            for node in nodes {
                switch node {
                case .group(let g):
                    walk(g.children, offset: CGPoint(x: offset.x + (g.x ?? 0), y: offset.y + (g.y ?? 0)))
                case .text(let t):
                    guard let id = t.id, let target = bindingMap[id] else { continue }
                    // Generous 18pt hit padding in 1200x1600 canvas space for comfortable finger taps
                    let rect = CGRect(x: t.x + offset.x, y: t.y + offset.y, width: t.w, height: t.h).insetBy(dx: -18, dy: -16)
                    if rect.contains(pt) {
                        matched = (id, target, t.text)
                    }
                default:
                    break
                }
            }
        }
        walk(solvedDoc.nodes, offset: .zero)
        return matched
    }

    /// Returns canvas-space rects for every photo node keyed by assetToken (for X-Ray peek & copper pin badge).
    public static func photoRectsByToken(
        in solvedDoc: ArtboardDocument,
        tokenMap: [String: String]
    ) -> [String: CGRect] {
        var out: [String: CGRect] = [:]
        func walk(_ nodes: [ArtboardNode], offset: CGPoint) {
            for node in nodes {
                switch node {
                case .group(let g):
                    walk(g.children, offset: CGPoint(x: offset.x + (g.x ?? 0), y: offset.y + (g.y ?? 0)))
                case .photo(let p):
                    guard let id = p.id, let token = tokenMap[id] else { continue }
                    let (win, _) = ArtboardMaskGeometry.photoWindow(for: p)
                    out[token] = win.offsetBy(dx: offset.x, dy: offset.y)
                default:
                    break
                }
            }
        }
        walk(solvedDoc.nodes, offset: .zero)
        return out
    }

    // MARK: - Palette Derivation (100% Grounded in Real Photo Pixels)

    private struct DerivedPaletteSpec {
        let name: String
        let materialLabel: String
        let isDark: Bool
        let prefersPolaroid: Bool
        let paperHex: String
        let cardHex: String
        let inkHex: String
        let mutedHex: String
        let ruleHex: String
        let accentHex: String
        let swatchHexes: [String]
        let textureKind: ArtboardTextureKind
    }

    private static func derivePalette(
        from frames: [SemanticFrame],
        toneVariantIndex: Int
    ) -> DerivedPaletteSpec {
        let allHexes = frames.flatMap(\.dominantPalette)
        let swatches = Array(NSOrderedSet(array: allHexes).compactMap { $0 as? String }.prefix(5))

        var warmSum = 0.0
        var lumSum = 0.0
        var count = 0.0
        var bestAccentColor: ArtboardColor?
        var bestAccentChroma = 0.0

        for hex in swatches {
            guard let col = ArtboardColor.parse(hex) else { continue }
            warmSum += (col.r - col.b)
            lumSum += col.relativeLuminance
            count += 1
            let chroma = max(col.r, col.g, col.b) - min(col.r, col.g, col.b)
            if chroma > bestAccentChroma && col.relativeLuminance > 0.06 && col.relativeLuminance < 0.85 {
                bestAccentChroma = chroma
                bestAccentColor = col
            }
        }

        let avgWarm = count > 0 ? warmSum / count : 0.05
        let avgLum = count > 0 ? lumSum / count : 0.35
        let lowKeyCount = frames.filter { $0.toneProfile?.keyMood == .lowKey || $0.sceneCategory == .nightScene }.count
        let portraitCount = frames.filter { $0.containsPortrait == true }.count
        let isWarmMood = avgWarm >= 0.03
        let isDarkMood = lowKeyCount * 2 >= max(1, frames.count) || avgLum < 0.14

        let variant = ((toneVariantIndex % 3) + 3) % 3
        let useDark: Bool = {
            if variant == 2 { return true }
            if variant == 1 { return false }
            return isDarkMood
        }()

        let paperHex: String
        let cardHex: String
        let inkHex: String
        let mutedHex: String
        let ruleHex: String
        let name: String
        let materialLabel: String
        let textureKind: ArtboardTextureKind

        if useDark {
            paperHex = isWarmMood ? "#1A1816" : "#15171B"
            cardHex = isWarmMood ? "#25221E" : "#1F2228"
            inkHex = "#F3EFE8"
            mutedHex = "#B3AEA5"
            ruleHex = "#3A3631"
            name = isWarmMood ? "暗房暖炭" : "夜色画廊"
            materialLabel = "哑光暗房纸"
            textureKind = .filmGrain
        } else if variant == 1 || !isWarmMood {
            paperHex = "#F3F4F0"
            cardHex = "#FAFAF8"
            inkHex = "#1C2024"
            mutedHex = "#5A626B"
            ruleHex = "#D2D5CE"
            name = "矿石棉纸"
            materialLabel = "冷白棉纸"
            textureKind = .linen
        } else {
            paperHex = "#F6F1E7"
            cardHex = "#FCF9F2"
            inkHex = "#231E19"
            mutedHex = "#6A6055"
            ruleHex = "#DDD4C5"
            name = "温润宣纸"
            materialLabel = "微纹暖纸"
            textureKind = .paperFiber
        }

        // Adapt real photo accent color so it meets WCAG >= 4.5:1 against paper ground
        let paperCol = ArtboardColor.parse(paperHex) ?? .white
        let rawAccent = bestAccentColor ?? (useDark ? ArtboardColor(space: .displayP3, r: 0.84, g: 0.64, b: 0.40) : ArtboardColor(space: .displayP3, r: 0.64, g: 0.34, b: 0.22))
        let safeAccent: ArtboardColor = {
            if ArtboardColor.contrastRatio(rawAccent.relativeLuminance, paperCol.relativeLuminance) >= 4.5 {
                return rawAccent
            }
            if let adj = rawAccent.adjustedForContrast(against: paperCol.relativeLuminance, targetRatio: 4.8) {
                return adj.color
            }
            return ArtboardColor.parse(useDark ? "#DFAC70" : "#8F4329") ?? rawAccent
        }()

        return DerivedPaletteSpec(
            name: name,
            materialLabel: materialLabel,
            isDark: useDark,
            prefersPolaroid: !useDark && (isWarmMood || portraitCount > 0),
            paperHex: paperHex,
            cardHex: cardHex,
            inkHex: inkHex,
            mutedHex: mutedHex,
            ruleHex: ruleHex,
            accentHex: safeAccent.cssString,
            swatchHexes: swatches,
            textureKind: textureKind
        )
    }

    private static func buildDesignSystem(for spec: DerivedPaletteSpec) -> ArtboardDesignSystem {
        ArtboardDesignSystem(
            palette: [
                "paper": spec.paperHex,
                "card": spec.cardHex,
                "ink": spec.inkHex,
                "muted": spec.mutedHex,
                "rule": spec.ruleHex,
                "accent": spec.accentHex,
            ],
            fonts: [
                "title": ArtboardFontStyle(family: .SongtiSC, weight: .semibold, size: 50, letterSpacing: 2, lineHeight: 1.24, fill: "ink"),
                "subtitle": ArtboardFontStyle(family: .PingFangSC, weight: .medium, size: 26, letterSpacing: 0.8, lineHeight: 1.38, fill: "ink"),
                "note": ArtboardFontStyle(family: .PingFangSC, weight: .regular, size: 25, letterSpacing: 0.5, lineHeight: 1.42, fill: "ink"),
                "caption": ArtboardFontStyle(family: .PingFangSC, weight: .regular, size: 23, letterSpacing: 0.4, lineHeight: 1.38, fill: "muted"),
                "mono": ArtboardFontStyle(family: .Menlo, weight: .medium, size: 22, letterSpacing: 1.4, lineHeight: 1.2, fill: "muted"),
                "monoAccent": ArtboardFontStyle(family: .Menlo, weight: .bold, size: 24, letterSpacing: 1.8, lineHeight: 1.2, fill: "accent"),
            ],
            textures: [
                ArtboardCanvasTexture(
                    kind: spec.textureKind,
                    intensity: spec.isDark ? 0.16 : 0.22,
                    seed: 17,
                    layer: .under
                ),
            ]
        )
    }

    // MARK: - Layout ①: 「这一刻」 (Hero-led Commemorative Sheet + Supporting Fragments + Ticket Stub)

    private struct BuiltLayout {
        let nodes: [ArtboardNode]
        let photoMap: [String: String]
        let textMap: [String: ArtboardEditableTextTarget]
    }

    private static func buildThisMomentNodes(
        frames: [SemanticFrame],
        heroFrame: SemanticFrame,
        assets: [String: ArtboardAssetMeta],
        snapshot: FolioSnapshot,
        paletteSpec: DerivedPaletteSpec,
        userTitle: String?,
        userFootNote: String?,
        authenticDate: Date?,
        notesByToken: [String: String]
    ) -> BuiltLayout {
        var nodes: [ArtboardNode] = []
        var photoMap: [String: String] = [:]
        var textMap: [String: ArtboardEditableTextTarget] = [:]

        let others = frames.filter { $0.assetToken != heroFrame.assetToken }
        let heroIndexOneBased = (frames.firstIndex(where: { $0.assetToken == heroFrame.assetToken }) ?? 0) + 1
        let isLandscapeHero = heroFrame.aspectRatio > 1.12

        // Optional top header — ONLY rendered when user wrote a title or authentic date exists (reclaims space when absent)
        var contentTopY: Double = 64
        if userTitle != nil || authenticDate != nil {
            if let title = userTitle {
                let titleId = "poster::title"
                nodes.append(.text(ArtboardTextNode(
                    id: titleId,
                    role: .title,
                    x: 68,
                    y: 56,
                    w: authenticDate != nil ? 760 : 1064,
                    h: 68,
                    text: title,
                    style: "title",
                    align: .start,
                    vAlign: .middle,
                    maxLines: 1
                )))
                textMap[titleId] = .posterTitle
            }
            if let date = authenticDate {
                nodes.append(.text(ArtboardTextNode(
                    id: "meta::date_top",
                    role: .label,
                    x: 848,
                    y: 72,
                    w: 284,
                    h: 36,
                    text: formatAuthenticDate(date),
                    style: "mono",
                    align: .end,
                    vAlign: .middle,
                    maxLines: 1
                )))
            }
            contentTopY = 144
        }

        // Bottom perforated ticket stub (reserved clean band y: 1410...1544)
        let ticketTopY: Double = 1408
        let usableBottomY: Double = 1378
        let usableH = usableBottomY - contentTopY

        let heroNote = notesByToken[heroFrame.assetToken]
        let heroId = "photo::\(heroFrame.assetToken)"
        photoMap[heroId] = heroFrame.assetToken

        func makePhotoNode(frame: SemanticFrame, id: String, rect: CGRect, radius: Double = 6, isHero: Bool = false) -> ArtboardPhotoNode {
            let hasFaces = !(assets[frame.assetToken]?.faces.isEmpty ?? true)
            return ArtboardPhotoNode(
                id: id,
                role: isHero ? .hero : .support,
                x: rect.minX,
                y: rect.minY,
                w: rect.width,
                h: rect.height,
                asset: frame.assetToken,
                mask: ArtboardPhotoMask(shape: radius > 0 ? .roundedRect : .rect, radius: radius),
                cropIntent: hasFaces ? .keepAllFaces : .salientCenter,
                grade: photoGrade(for: frame, isMono: snapshot.monochromeAssets.contains(frame.assetToken)),
                shadow: ArtboardShadow(dx: 0, dy: 8, blur: 20, color: "#000000", opacity: paletteSpec.isDark ? 0.36 : 0.10)
            )
        }

        func appendNote(_ text: String, forToken token: String, rect: CGRect, align: ArtboardTextAlign = .start) {
            let noteId = "note::\(token)"
            nodes.append(.text(ArtboardTextNode(
                id: noteId,
                role: .caption,
                x: rect.minX,
                y: rect.minY,
                w: rect.width,
                h: rect.height,
                text: text,
                style: "note",
                align: align,
                vAlign: .top,
                maxLines: 2
            )))
            textMap[noteId] = .photoNote(assetToken: token)
        }

        switch frames.count {
        case 1:
            if isLandscapeHero {
                let heroH = min(760, usableH - (heroNote != nil ? 120 : 40))
                let heroY = contentTopY + max(0, (usableH - heroH - (heroNote != nil ? 96 : 0)) * 0.45)
                let heroRect = CGRect(x: 68, y: heroY, width: 1064, height: heroH)
                nodes.append(.photo(makePhotoNode(frame: heroFrame, id: heroId, rect: heroRect, isHero: true)))
                if let note = heroNote {
                    appendNote(note, forToken: heroFrame.assetToken, rect: CGRect(x: 110, y: heroRect.maxY + 28, width: 980, height: 84), align: .center)
                }
            } else {
                let noteReserve: Double = heroNote != nil ? 96 : 0
                let heroH = min(1160, usableH - noteReserve)
                let heroW = min(980, heroH * max(0.68, min(0.95, heroFrame.aspectRatio)))
                let heroX = (canvasWidth - heroW) * 0.5
                let heroY = contentTopY + max(0, (usableH - heroH - noteReserve) * 0.42)
                let heroRect = CGRect(x: heroX, y: heroY, width: heroW, height: heroH)
                nodes.append(.photo(makePhotoNode(frame: heroFrame, id: heroId, rect: heroRect, isHero: true)))
                if let note = heroNote {
                    appendNote(note, forToken: heroFrame.assetToken, rect: CGRect(x: heroX, y: heroRect.maxY + 24, width: heroW, height: 76), align: .center)
                }
            }

        case 2:
            let second = others[0]
            let secondId = "photo::\(second.assetToken)"
            photoMap[secondId] = second.assetToken
            let secondNote = notesByToken[second.assetToken]

            if isLandscapeHero {
                let heroNoteH: Double = heroNote != nil ? 62 : 0
                let heroH = min(690, usableH * 0.56)
                let heroRect = CGRect(x: 68, y: contentTopY, width: 1064, height: heroH)
                nodes.append(.photo(makePhotoNode(frame: heroFrame, id: heroId, rect: heroRect, isHero: true)))
                if let note = heroNote {
                    appendNote(note, forToken: heroFrame.assetToken, rect: CGRect(x: 68, y: heroRect.maxY + 14, width: 1064, height: 48), align: .start)
                }

                let rowY = heroRect.maxY + 24 + heroNoteH
                let remH = max(280, usableBottomY - rowY)
                let secondW = secondNote != nil ? 620.0 : 720.0
                let secondRect = CGRect(x: 68, y: rowY, width: secondW, height: remH)
                nodes.append(.photo(makePhotoNode(frame: second, id: secondId, rect: secondRect)))
                if let note = secondNote {
                    appendNote(note, forToken: second.assetToken, rect: CGRect(x: secondRect.maxX + 32, y: rowY + 12, width: 1132 - (secondRect.maxX + 32), height: min(180, remH - 12)), align: .start)
                }
            } else {
                // Vertical portrait hero on the left, supporting photo cleanly stacked on the right column
                let heroNoteH: Double = heroNote != nil ? 76 : 0
                let heroRect = CGRect(x: 68, y: contentTopY, width: 642, height: usableH - heroNoteH)
                nodes.append(.photo(makePhotoNode(frame: heroFrame, id: heroId, rect: heroRect, isHero: true)))
                if let note = heroNote {
                    appendNote(note, forToken: heroFrame.assetToken, rect: CGRect(x: 68, y: heroRect.maxY + 16, width: 642, height: 64), align: .start)
                }

                let sideX: Double = 738
                let sideW: Double = 394
                let sideH = min(560, usableH * 0.52)
                let sideRect = CGRect(x: sideX, y: contentTopY + 48, width: sideW, height: sideH)
                nodes.append(.photo(makePhotoNode(frame: second, id: secondId, rect: sideRect)))
                if let note = secondNote {
                    appendNote(note, forToken: second.assetToken, rect: CGRect(x: sideX, y: sideRect.maxY + 20, width: sideW, height: 120), align: .start)
                }
            }

        case 3:
            if isLandscapeHero {
                let heroNoteH: Double = heroNote != nil ? 60 : 0
                let heroH = min(680, usableH * 0.55)
                let heroRect = CGRect(x: 68, y: contentTopY, width: 1064, height: heroH)
                nodes.append(.photo(makePhotoNode(frame: heroFrame, id: heroId, rect: heroRect, isHero: true)))
                if let note = heroNote {
                    appendNote(note, forToken: heroFrame.assetToken, rect: CGRect(x: 68, y: heroRect.maxY + 12, width: 1064, height: 48), align: .start)
                }

                let rowY = heroRect.maxY + 24 + heroNoteH
                let anySubNote = others.contains { notesByToken[$0.assetToken] != nil }
                let subNoteH: Double = anySubNote ? 66 : 0
                let subH = max(260, usableBottomY - rowY - subNoteH)
                let gap: Double = 24
                let subW = (1064.0 - gap) * 0.5
                for (idx, sub) in others.prefix(2).enumerated() {
                    let sx = 68.0 + Double(idx) * (subW + gap)
                    let subId = "photo::\(sub.assetToken)"
                    photoMap[subId] = sub.assetToken
                    let sRect = CGRect(x: sx, y: rowY, width: subW, height: subH)
                    nodes.append(.photo(makePhotoNode(frame: sub, id: subId, rect: sRect)))
                    if let note = notesByToken[sub.assetToken] {
                        appendNote(note, forToken: sub.assetToken, rect: CGRect(x: sx, y: sRect.maxY + 12, width: subW, height: 56), align: .start)
                    }
                }
            } else {
                // Portrait hero on left + 2 stacked supporting fragments in right sidebar
                let heroNoteH: Double = heroNote != nil ? 76 : 0
                let heroRect = CGRect(x: 68, y: contentTopY, width: 626, height: usableH - heroNoteH)
                nodes.append(.photo(makePhotoNode(frame: heroFrame, id: heroId, rect: heroRect, isHero: true)))
                if let note = heroNote {
                    appendNote(note, forToken: heroFrame.assetToken, rect: CGRect(x: 68, y: heroRect.maxY + 16, width: 626, height: 64), align: .start)
                }

                let sideX: Double = 722
                let sideW: Double = 410
                let gap: Double = 22
                let slotCount = 2.0
                let totalNotesH = others.prefix(2).reduce(0.0) { $0 + (notesByToken[$1.assetToken] != nil ? 58.0 : 0.0) }
                let eachH = max(240, (usableH - gap - totalNotesH) / slotCount)
                var curY = contentTopY
                for sub in others.prefix(2) {
                    let subId = "photo::\(sub.assetToken)"
                    photoMap[subId] = sub.assetToken
                    let sRect = CGRect(x: sideX, y: curY, width: sideW, height: eachH)
                    nodes.append(.photo(makePhotoNode(frame: sub, id: subId, rect: sRect)))
                    curY = sRect.maxY
                    if let note = notesByToken[sub.assetToken] {
                        appendNote(note, forToken: sub.assetToken, rect: CGRect(x: sideX, y: curY + 8, width: sideW, height: 50), align: .start)
                        curY += 58
                    }
                    curY += gap
                }
            }

        default:
            // 4 photos: wide horizontal spread for landscape hero vs tall portrait hero + 3-slot right sidebar!
            if isLandscapeHero {
                let heroNoteH: Double = heroNote != nil ? 58 : 0
                let anySubNote = others.prefix(3).contains { notesByToken[$0.assetToken] != nil }
                let subNoteH: Double = anySubNote ? 68 : 0
                let heroH = min(650, (usableH - heroNoteH - subNoteH - 26) * 0.58)
                let heroRect = CGRect(x: 68, y: contentTopY, width: 1064, height: heroH)
                nodes.append(.photo(makePhotoNode(frame: heroFrame, id: heroId, rect: heroRect, isHero: true)))
                if let note = heroNote {
                    appendNote(note, forToken: heroFrame.assetToken, rect: CGRect(x: 68, y: heroRect.maxY + 12, width: 1064, height: 48), align: .start)
                }

                let rowY = heroRect.maxY + 24 + heroNoteH
                let subH = max(240, usableBottomY - rowY - subNoteH)
                let gap: Double = 20
                let subW = (1064.0 - gap * 2) / 3.0
                for (idx, sub) in others.prefix(3).enumerated() {
                    let sx = 68.0 + Double(idx) * (subW + gap)
                    let subId = "photo::\(sub.assetToken)"
                    photoMap[subId] = sub.assetToken
                    let sRect = CGRect(x: sx, y: rowY, width: subW, height: subH)
                    nodes.append(.photo(makePhotoNode(frame: sub, id: subId, rect: sRect)))
                    if let note = notesByToken[sub.assetToken] {
                        appendNote(note, forToken: sub.assetToken, rect: CGRect(x: sx, y: sRect.maxY + 10, width: subW, height: 58), align: .start)
                    }
                }
            } else {
                // Tall portrait hero on left + 3 supporting fragments stacked along the right sidebar
                let heroNoteH: Double = heroNote != nil ? 76 : 0
                let heroRect = CGRect(x: 68, y: contentTopY, width: 612, height: usableH - heroNoteH)
                nodes.append(.photo(makePhotoNode(frame: heroFrame, id: heroId, rect: heroRect, isHero: true)))
                if let note = heroNote {
                    appendNote(note, forToken: heroFrame.assetToken, rect: CGRect(x: 68, y: heroRect.maxY + 16, width: 612, height: 64), align: .start)
                }

                let sideX: Double = 708
                let sideW: Double = 424
                let gap: Double = 18
                let totalNotesH = others.prefix(3).reduce(0.0) { $0 + (notesByToken[$1.assetToken] != nil ? 52.0 : 0.0) }
                let eachH = max(180, (usableH - gap * 2 - totalNotesH) / 3.0)
                var curY = contentTopY
                for sub in others.prefix(3) {
                    let subId = "photo::\(sub.assetToken)"
                    photoMap[subId] = sub.assetToken
                    let sRect = CGRect(x: sideX, y: curY, width: sideW, height: eachH)
                    nodes.append(.photo(makePhotoNode(frame: sub, id: subId, rect: sRect)))
                    curY = sRect.maxY
                    if let note = notesByToken[sub.assetToken] {
                        appendNote(note, forToken: sub.assetToken, rect: CGRect(x: sideX, y: curY + 6, width: sideW, height: 46), align: .start)
                        curY += 52
                    }
                    curY += gap
                }
            }
        }

        // Signature ticket-stub footer (factual index + verified date if any + optional user footnote)
        nodes.append(.line(ArtboardLineNode(
            id: "ticket::perforation",
            role: .decor,
            x1: 68,
            y1: ticketTopY,
            x2: 1132,
            y2: ticketTopY,
            stroke: "rule",
            strokeWidth: 2,
            dash: [10, 8]
        )))
        nodes.append(.rect(ArtboardRectNode(
            id: "ticket::surface",
            role: .decor,
            x: 68,
            y: ticketTopY + 16,
            w: 1064,
            h: 112,
            r: 10,
            fill: "card",
            stroke: "rule",
            strokeWidth: 1.5
        )))
        nodes.append(.text(ArtboardTextNode(
            id: "ticket::index",
            role: .label,
            x: 96,
            y: ticketTopY + 46,
            w: 220,
            h: 48,
            text: String(format: "NO.%02d / %02d", heroIndexOneBased, frames.count),
            style: "monoAccent",
            align: .start,
            vAlign: .middle,
            maxLines: 1
        )))

        if let foot = userFootNote {
            let footId = "ticket::footnote"
            nodes.append(.text(ArtboardTextNode(
                id: footId,
                role: .caption,
                x: 332,
                y: ticketTopY + 40,
                w: 540,
                h: 64,
                text: foot,
                style: "subtitle",
                align: .center,
                vAlign: .middle,
                maxLines: 2
            )))
            textMap[footId] = .footNote
        } else if let date = authenticDate {
            nodes.append(.text(ArtboardTextNode(
                id: "ticket::date_center",
                role: .label,
                x: 360,
                y: ticketTopY + 48,
                w: 480,
                h: 46,
                text: formatAuthenticDateTime(date),
                style: "mono",
                align: .center,
                vAlign: .middle,
                maxLines: 1
            )))
        }

        // Compact real pigment swatches on ticket stub right
        let swatchCount = min(4, paletteSpec.swatchHexes.count)
        if swatchCount > 0 {
            let swSize: Double = 20
            let swGap: Double = 10
            let startX = 1104.0 - Double(swatchCount) * swSize - Double(max(0, swatchCount - 1)) * swGap
            for (idx, hex) in paletteSpec.swatchHexes.prefix(swatchCount).enumerated() {
                nodes.append(.rect(ArtboardRectNode(
                    id: "ticket::swatch_\(idx)",
                    role: .decor,
                    x: startX + Double(idx) * (swSize + swGap),
                    y: ticketTopY + 62,
                    w: swSize,
                    h: swSize,
                    r: 4,
                    fill: hex
                )))
            }
        }

        return BuiltLayout(nodes: nodes, photoMap: photoMap, textMap: textMap)
    }

    // MARK: - Layout ②: 「从头看」 (Chronological / Sequential Storyboard · Hero Pauses Larger In Place)

    private static func buildFromStartNodes(
        frames: [SemanticFrame],
        heroFrame: SemanticFrame,
        assets: [String: ArtboardAssetMeta],
        snapshot: FolioSnapshot,
        paletteSpec: DerivedPaletteSpec,
        userTitle: String?,
        authenticDate: Date?,
        notesByToken: [String: String]
    ) -> BuiltLayout {
        var nodes: [ArtboardNode] = []
        var photoMap: [String: String] = [:]
        var textMap: [String: ArtboardEditableTextTarget] = [:]

        // Sort strictly by authentic capture timestamp when >=2 frames have reliable EXIF times; else keep selection order
        let reliableTimes = frames.compactMap { f -> (String, TimeInterval)? in
            guard let m = snapshot.frameLocalMetadata[f.assetToken], m.hasReliableCaptureTime, let ts = m.capturedTimestamp else {
                return nil
            }
            return (f.assetToken, ts)
        }
        let orderedFrames: [SemanticFrame] = {
            if reliableTimes.count >= 2 {
                let tsMap = Dictionary(uniqueKeysWithValues: reliableTimes)
                return frames.enumerated().sorted { a, b in
                    let ta = tsMap[a.element.assetToken]
                    let tb = tsMap[b.element.assetToken]
                    if let ta, let tb, abs(ta - tb) > 0.5 { return ta < tb }
                    return a.offset < b.offset
                }.map(\.element)
            }
            return frames
        }()

        var topY: Double = 72
        if let title = userTitle {
            let titleId = "poster::title"
            nodes.append(.text(ArtboardTextNode(
                id: titleId,
                role: .title,
                x: 72,
                y: 56,
                w: 780,
                h: 64,
                text: title,
                style: "title",
                align: .start,
                vAlign: .middle,
                maxLines: 1
            )))
            textMap[titleId] = .posterTitle
            topY = 148
        }
        if let date = authenticDate {
            nodes.append(.text(ArtboardTextNode(
                id: "story::date",
                role: .label,
                x: 860,
                y: 70,
                w: 272,
                h: 36,
                text: formatAuthenticDate(date),
                style: "mono",
                align: .end,
                vAlign: .middle,
                maxLines: 1
            )))
            topY = max(topY, 134)
        }

        let bottomLimit: Double = 1524
        let totalSpan = bottomLimit - topY
        let gap: Double = 24
        let count = orderedFrames.count

        // Vertical timeline spine on left margin
        nodes.append(.line(ArtboardLineNode(
            id: "story::spine",
            role: .decor,
            x1: 88,
            y1: topY + 12,
            x2: 88,
            y2: bottomLimit - 12,
            stroke: "rule",
            strokeWidth: 2
        )))

        // Weight hero slot ~1.75x taller so user clearly feels the narrative pause on their chosen hero
        let weights: [Double] = orderedFrames.map { $0.assetToken == heroFrame.assetToken ? 1.78 : 1.0 }
        let weightSum = max(1.0, weights.reduce(0, +))
        let netPhotoSpan = totalSpan - gap * Double(max(0, count - 1))

        var curY = topY
        for (idx, frame) in orderedFrames.enumerated() {
            let isHero = frame.assetToken == heroFrame.assetToken
            let slotH = max(170, netPhotoSpan * (weights[idx] / weightSum))
            let hasNote = notesByToken[frame.assetToken] != nil
            let photoId = "photo::\(frame.assetToken)"
            photoMap[photoId] = frame.assetToken

            // Timeline beat dot & sequence number
            nodes.append(.ellipse(ArtboardEllipseNode(
                id: "story::dot_\(idx)",
                role: .decor,
                cx: 88,
                cy: curY + 24,
                rx: isHero ? 8 : 5,
                ry: isHero ? 8 : 5,
                fill: isHero ? "accent" : "muted"
            )))
            nodes.append(.text(ArtboardTextNode(
                id: "story::num_\(idx)",
                role: .label,
                x: 112,
                y: curY + 8,
                w: 74,
                h: 34,
                text: String(format: "%02d", idx + 1),
                style: isHero ? "monoAccent" : "mono",
                align: .start,
                vAlign: .middle,
                maxLines: 1
            )))

            let contentX: Double = 188
            let contentMaxW: Double = 944
            let hasFaces = !(assets[frame.assetToken]?.faces.isEmpty ?? true)

            if isHero {
                let heroNoteH: Double = hasNote ? 58 : 0
                let rawPH = max(210, slotH - heroNoteH)
                let pW = frame.aspectRatio < 0.85 ? min(contentMaxW, rawPH * max(0.75, frame.aspectRatio) * 1.15) : contentMaxW
                // Cap height sensibly for landscape photos when count is small (1-2) so we preserve natural framing & avoid R1 upscaling
                let naturalMaxH = frame.aspectRatio > 1.05 ? (pW / max(1.0, frame.aspectRatio)) * 1.28 : rawPH
                let pH = min(rawPH, max(320, naturalMaxH))
                let pRect = CGRect(x: contentX, y: curY, width: pW, height: pH)
                nodes.append(.photo(ArtboardPhotoNode(
                    id: photoId,
                    role: .hero,
                    x: pRect.minX,
                    y: pRect.minY,
                    w: pRect.width,
                    h: pRect.height,
                    asset: frame.assetToken,
                    mask: ArtboardPhotoMask(shape: .roundedRect, radius: 8),
                    cropIntent: hasFaces ? .keepAllFaces : .salientCenter,
                    grade: photoGrade(for: frame, isMono: snapshot.monochromeAssets.contains(frame.assetToken)),
                    shadow: ArtboardShadow(dx: 0, dy: 8, blur: 18, color: "#000000", opacity: paletteSpec.isDark ? 0.34 : 0.10)
                )))

                if let note = notesByToken[frame.assetToken] {
                    let noteId = "note::\(frame.assetToken)"
                    if pW < contentMaxW - 220 {
                        // Tall portrait hero in storyboard -> note sits beside it on the right!
                        nodes.append(.text(ArtboardTextNode(
                            id: noteId,
                            role: .caption,
                            x: pRect.maxX + 26,
                            y: curY + 14,
                            w: contentX + contentMaxW - (pRect.maxX + 26),
                            h: min(220, pH - 20),
                            text: note,
                            style: "subtitle",
                            align: .start,
                            vAlign: .top,
                            maxLines: 4
                        )))
                    } else {
                        nodes.append(.text(ArtboardTextNode(
                            id: noteId,
                            role: .caption,
                            x: contentX,
                            y: pRect.maxY + 10,
                            w: contentMaxW,
                            h: 50,
                            text: note,
                            style: "subtitle",
                            align: .start,
                            vAlign: .top,
                            maxLines: 2
                        )))
                    }
                    textMap[noteId] = .photoNote(assetToken: frame.assetToken)
                }
            } else {
                // Non-hero storyboard frame: compact photo + dedicated note column beside it when note exists
                let pW: Double = hasNote ? 560 : (frame.aspectRatio > 1.1 ? 760 : 520)
                let pRect = CGRect(x: contentX, y: curY, width: pW, height: slotH)
                nodes.append(.photo(ArtboardPhotoNode(
                    id: photoId,
                    role: .support,
                    x: pRect.minX,
                    y: pRect.minY,
                    w: pRect.width,
                    h: pRect.height,
                    asset: frame.assetToken,
                    mask: ArtboardPhotoMask(shape: .roundedRect, radius: 6),
                    cropIntent: hasFaces ? .keepAllFaces : .salientCenter,
                    grade: photoGrade(for: frame, isMono: snapshot.monochromeAssets.contains(frame.assetToken)),
                    shadow: ArtboardShadow(dx: 0, dy: 6, blur: 14, color: "#000000", opacity: paletteSpec.isDark ? 0.28 : 0.08)
                )))
                if let note = notesByToken[frame.assetToken] {
                    let noteId = "note::\(frame.assetToken)"
                    nodes.append(.text(ArtboardTextNode(
                        id: noteId,
                        role: .caption,
                        x: pRect.maxX + 26,
                        y: curY + 8,
                        w: contentX + contentMaxW - (pRect.maxX + 26),
                        h: max(60, slotH - 16),
                        text: note,
                        style: "note",
                        align: .start,
                        vAlign: .middle,
                        maxLines: 3
                    )))
                    textMap[noteId] = .photoNote(assetToken: frame.assetToken)
                } else if let m = snapshot.frameLocalMetadata[frame.assetToken],
                          m.hasReliableCaptureTime,
                          let ts = m.capturedTimestamp
                {
                    nodes.append(.text(ArtboardTextNode(
                        id: "story::time_\(idx)",
                        role: .label,
                        x: pRect.maxX + 24,
                        y: curY + slotH - 42,
                        w: contentX + contentMaxW - (pRect.maxX + 24),
                        h: 34,
                        text: formatAuthenticTime(Date(timeIntervalSince1970: ts)),
                        style: "mono",
                        align: .start,
                        vAlign: .bottom,
                        maxLines: 1
                    )))
                }
            }

            curY += slotH + gap
        }

        return BuiltLayout(nodes: nodes, photoMap: photoMap, textMap: textMap)
    }

    // MARK: - Layout ③: 「画刊页」 (Cinema Still / Magazine Cover / Polaroid Hand-Journal / Swiss Spread)

    private static func buildMagazinePageNodes(
        frames: [SemanticFrame],
        heroFrame: SemanticFrame,
        assets: [String: ArtboardAssetMeta],
        snapshot: FolioSnapshot,
        paletteSpec: DerivedPaletteSpec,
        userTitle: String?,
        authenticDate: Date?,
        notesByToken: [String: String]
    ) -> BuiltLayout {
        var nodes: [ArtboardNode] = []
        var photoMap: [String: String] = [:]
        var textMap: [String: ArtboardEditableTextTarget] = [:]

        // Single photo: Cinema-still (landscape) or Editorial Magazine Cover (portrait)
        if frames.count == 1 {
            let photoId = "photo::\(heroFrame.assetToken)"
            photoMap[photoId] = heroFrame.assetToken
            let hasFaces = !(assets[heroFrame.assetToken]?.faces.isEmpty ?? true)
            let isLandscape = heroFrame.aspectRatio > 1.12

            // Outer editorial frame hairline
            nodes.append(.rect(ArtboardRectNode(
                id: "mag::frame_border",
                role: .decor,
                x: 44,
                y: 44,
                w: 1112,
                h: 1512,
                r: 2,
                fill: "none",
                stroke: "rule",
                strokeWidth: 1.5
            )))

            if isLandscape {
                // Cinema-still letterbox spread
                let frameH: Double = 640
                let frameY: Double = 420
                nodes.append(.rect(ArtboardRectNode(
                    id: "mag::cinema_mat",
                    role: .decor,
                    x: 72,
                    y: frameY - 22,
                    w: 1056,
                    h: frameH + 44,
                    fill: "card",
                    stroke: "rule",
                    strokeWidth: 1
                )))
                nodes.append(.photo(ArtboardPhotoNode(
                    id: photoId,
                    role: .hero,
                    x: 92,
                    y: frameY,
                    w: 1016,
                    h: frameH,
                    asset: heroFrame.assetToken,
                    mask: ArtboardPhotoMask(shape: .rect),
                    cropIntent: hasFaces ? .keepAllFaces : .salientCenter,
                    grade: photoGrade(for: heroFrame, isMono: snapshot.monochromeAssets.contains(heroFrame.assetToken))
                )))
                if let title = userTitle {
                    let tid = "poster::title"
                    nodes.append(.text(ArtboardTextNode(
                        id: tid,
                        role: .title,
                        x: 92,
                        y: 268,
                        w: 1016,
                        h: 78,
                        text: title,
                        style: "title",
                        align: .center,
                        vAlign: .bottom,
                        maxLines: 1
                    )))
                    textMap[tid] = .posterTitle
                }
                if let note = notesByToken[heroFrame.assetToken] {
                    let nid = "note::\(heroFrame.assetToken)"
                    nodes.append(.text(ArtboardTextNode(
                        id: nid,
                        role: .caption,
                        x: 130,
                        y: frameY + frameH + 54,
                        w: 940,
                        h: 96,
                        text: note,
                        style: "subtitle",
                        align: .center,
                        vAlign: .top,
                        maxLines: 2
                    )))
                    textMap[nid] = .photoNote(assetToken: heroFrame.assetToken)
                }
            } else {
                // Magazine portrait cover
                var topY: Double = 88
                if let title = userTitle {
                    let tid = "poster::title"
                    nodes.append(.text(ArtboardTextNode(
                        id: tid,
                        role: .title,
                        x: 84,
                        y: 78,
                        w: 1032,
                        h: 72,
                        text: title,
                        style: "title",
                        align: .center,
                        vAlign: .middle,
                        maxLines: 1
                    )))
                    textMap[tid] = .posterTitle
                    topY = 174
                }
                let hasNote = notesByToken[heroFrame.assetToken] != nil
                let photoH = 1448.0 - topY - (hasNote ? 104 : 36)
                nodes.append(.photo(ArtboardPhotoNode(
                    id: photoId,
                    role: .hero,
                    x: 88,
                    y: topY,
                    w: 1024,
                    h: photoH,
                    asset: heroFrame.assetToken,
                    mask: ArtboardPhotoMask(shape: .rect),
                    cropIntent: hasFaces ? .keepAllFaces : .salientCenter,
                    grade: photoGrade(for: heroFrame, isMono: snapshot.monochromeAssets.contains(heroFrame.assetToken)),
                    shadow: ArtboardShadow(dx: 0, dy: 10, blur: 24, color: "#000000", opacity: paletteSpec.isDark ? 0.35 : 0.10)
                )))
                if let note = notesByToken[heroFrame.assetToken] {
                    let nid = "note::\(heroFrame.assetToken)"
                    nodes.append(.text(ArtboardTextNode(
                        id: nid,
                        role: .caption,
                        x: 104,
                        y: topY + photoH + 26,
                        w: 992,
                        h: 72,
                        text: note,
                        style: "subtitle",
                        align: .center,
                        vAlign: .top,
                        maxLines: 2
                    )))
                    textMap[nid] = .photoNote(assetToken: heroFrame.assetToken)
                }
            }

            // Bottom subtle pigment swatch strip + authentic date (when present)
            appendMagazineFooter(nodes: &nodes, paletteSpec: paletteSpec, authenticDate: authenticDate, count: 1)
            return BuiltLayout(nodes: nodes, photoMap: photoMap, textMap: textMap)
        }

        // Multi-photo (2...4): Polaroid hand-journal OR crisp Swiss two-column magazine spread
        let others = frames.filter { $0.assetToken != heroFrame.assetToken }
        let ordered = [heroFrame] + others

        if paletteSpec.prefersPolaroid {
            // Tactile Polaroid hand-journal spread — photo-bound notes sit right on each Polaroid's white chin!
            var topY: Double = 78
            if let title = userTitle {
                let tid = "poster::title"
                nodes.append(.text(ArtboardTextNode(
                    id: tid,
                    role: .title,
                    x: 72,
                    y: 56,
                    w: 780,
                    h: 64,
                    text: title,
                    style: "title",
                    align: .start,
                    vAlign: .middle,
                    maxLines: 1
                )))
                textMap[tid] = .posterTitle
                topY = 142
            }

            let rectsAndAngles: [(CGRect, Double)] = {
                switch ordered.count {
                case 2:
                    return [
                        (CGRect(x: 92, y: topY + 12, width: 700, height: 740), -2.2),
                        (CGRect(x: 470, y: topY + 560, width: 620, height: 670), 2.4),
                    ]
                case 3:
                    return [
                        (CGRect(x: 96, y: topY + 12, width: 690, height: 720), -1.8),
                        (CGRect(x: 640, y: topY + 410, width: 472, height: 530), 2.5),
                        (CGRect(x: 112, y: topY + 756, width: 510, height: 540), -1.4),
                    ]
                default:
                    return [
                        (CGRect(x: 78, y: topY + 8, width: 616, height: 660), -2.0),
                        (CGRect(x: 684, y: topY + 64, width: 448, height: 520), 2.2),
                        (CGRect(x: 102, y: topY + 706, width: 476, height: 560), 1.6),
                        (CGRect(x: 622, y: topY + 664, width: 500, height: 590), -1.8),
                    ]
                }
            }()

            for (idx, frame) in ordered.prefix(rectsAndAngles.count).enumerated() {
                let (rect, angle) = rectsAndAngles[idx]
                let photoId = "photo::\(frame.assetToken)"
                photoMap[photoId] = frame.assetToken
                let hasFaces = !(assets[frame.assetToken]?.faces.isEmpty ?? true)
                let bottomChin: Double = 84

                // Polaroid uses rectangular inner window -> face-safe!
                let polaroidNode = ArtboardPhotoNode(
                    id: photoId,
                    role: idx == 0 ? .hero : .support,
                    rotate: angle,
                    x: rect.minX,
                    y: rect.minY,
                    w: rect.width,
                    h: rect.height,
                    asset: frame.assetToken,
                    mask: ArtboardPhotoMask(shape: .polaroid, border: 20, bottom: bottomChin, frameFill: "card"),
                    cropIntent: hasFaces ? .keepAllFaces : .salientCenter,
                    grade: photoGrade(for: frame, isMono: snapshot.monochromeAssets.contains(frame.assetToken)),
                    shadow: ArtboardShadow(dx: 0, dy: 12, blur: 24, color: "#000000", opacity: 0.14)
                )
                nodes.append(.photo(polaroidNode))

                if let note = notesByToken[frame.assetToken] {
                    let noteId = "note::\(frame.assetToken)"
                    nodes.append(.text(ArtboardTextNode(
                        id: noteId,
                        rotate: angle,
                        role: .caption,
                        x: rect.minX + 26,
                        y: rect.maxY - bottomChin + 14,
                        w: rect.width - 52,
                        h: bottomChin - 20,
                        text: note,
                        style: "caption",
                        align: .center,
                        vAlign: .middle,
                        maxLines: 2
                    )))
                    textMap[noteId] = .photoNote(assetToken: frame.assetToken)
                }
            }

            appendMagazineFooter(nodes: &nodes, paletteSpec: paletteSpec, authenticDate: authenticDate, count: ordered.count)
        } else {
            // Crisp Swiss two-column editorial magazine spread
            nodes.append(.rect(ArtboardRectNode(
                id: "mag::outer_rule",
                role: .decor,
                x: 44,
                y: 44,
                w: 1112,
                h: 1512,
                fill: "none",
                stroke: "rule",
                strokeWidth: 1.5
            )))

            var topY: Double = 84
            if let title = userTitle {
                let tid = "poster::title"
                nodes.append(.text(ArtboardTextNode(
                    id: tid,
                    role: .title,
                    x: 78,
                    y: 72,
                    w: 760,
                    h: 64,
                    text: title,
                    style: "title",
                    align: .start,
                    vAlign: .middle,
                    maxLines: 1
                )))
                textMap[tid] = .posterTitle
                nodes.append(.line(ArtboardLineNode(
                    id: "mag::header_rule",
                    role: .decor,
                    x1: 78,
                    y1: 150,
                    x2: 1122,
                    y2: 150,
                    stroke: "rule",
                    strokeWidth: 1.5
                )))
                topY = 178
            }

            let bottomY: Double = 1450
            let colGap: Double = 28
            let leftColW: Double = 590
            let rightColX: Double = 78 + leftColW + colGap
            let rightColW: Double = 1122 - rightColX

            // Left column: Hero + optional 3rd photo
            let leftFrames: [SemanticFrame] = ordered.count == 4 ? [ordered[0], ordered[2]] : [ordered[0]]
            let rightFrames: [SemanticFrame] = ordered.count == 4 ? [ordered[1], ordered[3]] : Array(ordered.dropFirst())

            func layoutColumn(_ colFrames: [SemanticFrame], x: Double, width: Double, startY: Double, endY: Double, isLeft: Bool) {
                let n = colFrames.count
                guard n > 0 else { return }
                let rowGap: Double = 26
                let totalNotesH = colFrames.reduce(0.0) { $0 + (notesByToken[$1.assetToken] != nil ? 62.0 : 0.0) }
                let netH = (endY - startY) - rowGap * Double(max(0, n - 1)) - totalNotesH
                var y = startY
                for (i, frame) in colFrames.enumerated() {
                    let weight: Double = (n == 2 && isLeft) ? (i == 0 ? 0.62 : 0.38) : (n == 2 ? (i == 0 ? 0.42 : 0.58) : 1.0)
                    let rawH = max(210, netH * weight)
                    let maxNaturalH = (n == 1 && frame.aspectRatio > 1.05) ? min(rawH, width * 1.45) : min(rawH, 1260)
                    let h = max(210, maxNaturalH)
                    let yOffset = (n == 1 && h < rawH) ? (rawH - h) * 0.38 : 0
                    let pid = "photo::\(frame.assetToken)"
                    photoMap[pid] = frame.assetToken
                    let hasFaces = !(assets[frame.assetToken]?.faces.isEmpty ?? true)
                    nodes.append(.photo(ArtboardPhotoNode(
                        id: pid,
                        role: (isLeft && i == 0) ? .hero : .support,
                        x: x,
                        y: y + yOffset,
                        w: width,
                        h: h,
                        asset: frame.assetToken,
                        mask: ArtboardPhotoMask(shape: .roundedRect, radius: 4),
                        cropIntent: hasFaces ? .keepAllFaces : .salientCenter,
                        grade: photoGrade(for: frame, isMono: snapshot.monochromeAssets.contains(frame.assetToken))
                    )))
                    y += yOffset + h
                    if let note = notesByToken[frame.assetToken] {
                        let nid = "note::\(frame.assetToken)"
                        nodes.append(.text(ArtboardTextNode(
                            id: nid,
                            role: .caption,
                            x: x,
                            y: y + 10,
                            w: width,
                            h: 52,
                            text: note,
                            style: "note",
                            align: .start,
                            vAlign: .top,
                            maxLines: 2
                        )))
                        textMap[nid] = .photoNote(assetToken: frame.assetToken)
                        y += 62
                    }
                    y += rowGap
                }
            }

            layoutColumn(leftFrames, x: 78, width: leftColW, startY: topY, endY: bottomY, isLeft: true)
            layoutColumn(rightFrames, x: rightColX, width: rightColW, startY: topY, endY: bottomY, isLeft: false)
            appendMagazineFooter(nodes: &nodes, paletteSpec: paletteSpec, authenticDate: authenticDate, count: ordered.count)
        }

        return BuiltLayout(nodes: nodes, photoMap: photoMap, textMap: textMap)
    }

    private static func appendMagazineFooter(
        nodes: inout [ArtboardNode],
        paletteSpec: DerivedPaletteSpec,
        authenticDate: Date?,
        count: Int
    ) {
        let footY: Double = 1486
        let swatchCount = min(5, paletteSpec.swatchHexes.count)
        if swatchCount > 0 {
            let swW: Double = 28
            let swH: Double = 12
            let gap: Double = 8
            for (idx, hex) in paletteSpec.swatchHexes.prefix(swatchCount).enumerated() {
                nodes.append(.rect(ArtboardRectNode(
                    id: "mag::swatch_\(idx)",
                    role: .decor,
                    x: 78 + Double(idx) * (swW + gap),
                    y: footY + 10,
                    w: swW,
                    h: swH,
                    r: 2,
                    fill: hex
                )))
            }
        }
        let metaText: String = {
            if let d = authenticDate {
                return "\(formatAuthenticDate(d)) · \(count) FRAMES"
            }
            return String(format: "%02d FRAMES", count)
        }()
        nodes.append(.text(ArtboardTextNode(
            id: "mag::footer_meta",
            role: .label,
            x: 680,
            y: footY,
            w: 442,
            h: 36,
            text: metaText,
            style: "mono",
            align: .end,
            vAlign: .middle,
            maxLines: 1
        )))
    }

    // MARK: - Helpers (Authentic Date, Grading Bridge)

    private static func resolveAuthenticPosterDate(
        frames: [SemanticFrame],
        heroToken: String,
        localMetadata: [String: FrameLocalMetadata],
        assetStore: LocalAssetStore
    ) -> Date? {
        if let meta = localMetadata[heroToken], meta.hasReliableCaptureTime, let ts = meta.capturedTimestamp {
            return Date(timeIntervalSince1970: ts)
        }
        if let authentic = assetStore.authenticCaptureDate(for: heroToken) {
            return authentic
        }
        for frame in frames {
            if let meta = localMetadata[frame.assetToken], meta.hasReliableCaptureTime, let ts = meta.capturedTimestamp {
                return Date(timeIntervalSince1970: ts)
            }
        }
        return nil
    }

    private static func formatAuthenticDate(_ date: Date) -> String {
        let fmt = DateFormatter()
        fmt.locale = Locale(identifier: "en_US_POSIX")
        fmt.dateFormat = "yyyy.MM.dd"
        return fmt.string(from: date)
    }

    private static func formatAuthenticTime(_ date: Date) -> String {
        let fmt = DateFormatter()
        fmt.locale = Locale(identifier: "en_US_POSIX")
        fmt.dateFormat = "HH:mm"
        return fmt.string(from: date)
    }

    private static func formatAuthenticDateTime(_ date: Date) -> String {
        let fmt = DateFormatter()
        fmt.locale = Locale(identifier: "en_US_POSIX")
        fmt.dateFormat = "yyyy.MM.dd · HH:mm"
        return fmt.string(from: date)
    }

    private static func photoGrade(for frame: SemanticFrame, isMono: Bool) -> ArtboardPhotoGrade? {
        let g = frame.manualGrade
        if !isMono && (g == nil || g?.isNeutral == true) {
            return nil
        }
        let exposure = g?.exposureEv.map { max(-0.5, min(0.5, $0)) }
        let temp = g.map { max(-1000.0, min(1000.0, Double($0.tempDeltaK))) }
        let sat: Double? = isMono ? 0.0 : nil
        let contrast = g.map { max(0.85, min(1.2, 1.0 + $0.contrast * 0.6)) }
        let fade = g.map { max(0.0, min(0.25, $0.fade)) }
        return ArtboardPhotoGrade(
            exposure: exposure,
            temperature: temp,
            tint: nil,
            saturation: sat,
            contrast: contrast,
            fade: fade
        )
    }

    private static func gradeSignature(for frame: SemanticFrame, isMono: Bool) -> String {
        let g = frame.manualGrade ?? .neutral
        return "\(isMono ? 1 : 0),\(g.tempDeltaK),\(String(format: "%.2f", g.contrast)),\(String(format: "%.2f", g.fade)),\(String(format: "%.2f", g.exposureEv ?? 0))"
    }
}
