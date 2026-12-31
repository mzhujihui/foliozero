import CoreGraphics
import Foundation
#if canImport(FoundationModels)
import FoundationModels
#endif

// MARK: - Unified Artboard Art Director Seam (Free-Form LLM DSL / Apple Foundation Models / Offline Fallback)

/// Identifies which Artboard Art Director engine produced a `foliozero.artboard.v1` AG-UI event stream.
/// All backends converge onto the exact same `SurfaceStore.applyEventBatchAtomically` transaction gate
/// and on-device `ArtboardConstraintSolver` (R1–R4) + Display P3 `ArtboardNativeRenderer`.
public enum ArtboardDirectorBackendKind: String, Codable, Sendable, CaseIterable {
    case offlineSceneBrief = "offline_scene_brief"
    case onDeviceFoundationModels = "on_device_foundation_models"
    case remoteBYOK = "remote_byok"

    public var displayName: String {
        switch self {
        case .offlineSceneBrief:
            return fzL("director.provider.offline")
        case .onDeviceFoundationModels:
            return fzL("director.provider.apple")
        case .remoteBYOK:
            return fzL("director.provider.remote")
        }
    }
}

public enum ArtboardDirectorError: Error, LocalizedError, Equatable {
    case noEligibleFrames
    case onDeviceFoundationModelUnavailable(String)
    case generationFailed(String)

    public var errorDescription: String? {
        switch self {
        case .noEligibleFrames:
            return fzL("director.error.no_frames")
        case .onDeviceFoundationModelUnavailable(let reason):
            return fzL("director.error.fm_unavail", reason)
        case .generationFailed(let detail):
            return fzL("director.error.failed", detail)
        }
    }
}

/// Unified input passed to any `ArtboardDirectorProvider`.
/// Note: `sceneBrief` (`CollectionSceneBrief`) stays 100% local on-device for `.offlineSceneBrief` and
/// `.onDeviceFoundationModels`; `.remoteBYOK` strictly transmits only `outboundPayload` audited by `PrivacyFirewall`.
public struct ArtboardDirectorInput: Sendable {
    public let snapshot: FolioSnapshot
    public let sceneBrief: CollectionSceneBrief
    public let outboundPayload: OutboundPrivacyPayload
    public let userPrompt: String?
    public let serverBaseURL: String
    public let existingRunId: String?
    public let consentGrant: ConsentGrant?
    public let requireConsentGrant: Bool

    public init(
        snapshot: FolioSnapshot,
        sceneBrief: CollectionSceneBrief,
        outboundPayload: OutboundPrivacyPayload,
        userPrompt: String? = nil,
        serverBaseURL: String,
        existingRunId: String? = nil,
        consentGrant: ConsentGrant? = nil,
        requireConsentGrant: Bool = false
    ) {
        self.snapshot = snapshot
        self.sceneBrief = sceneBrief
        self.outboundPayload = outboundPayload
        self.userPrompt = userPrompt
        self.serverBaseURL = serverBaseURL
        self.existingRunId = existingRunId
        self.consentGrant = consentGrant
        self.requireConsentGrant = requireConsentGrant
    }
}

/// Canonical AG-UI 1.0 event batch emitted by any `ArtboardDirectorProvider`.
public struct ArtboardDirectorRunOutput: Sendable {
    public let backend: ArtboardDirectorBackendKind
    public let runId: String?
    public let events: [AgUiEvent]
    /// Always `0` for `.offlineSceneBrief` and `.onDeviceFoundationModels`; audited JSON byte count for `.remoteBYOK`.
    public let sentWireBytes: Int

    public init(
        backend: ArtboardDirectorBackendKind,
        runId: String?,
        events: [AgUiEvent],
        sentWireBytes: Int
    ) {
        self.backend = backend
        self.runId = runId
        self.events = events
        self.sentWireBytes = sentWireBytes
    }
}

/// Unrestricted free-form `foliozero.artboard/1.0` output directly authored by an LLM (zero preset scene enum ceiling).
public struct OnDeviceFreeformArtboardOutput: Codable, Sendable, Equatable {
    public var document: ArtboardDocument
    public let reasoningSummary: String
    public let assistantSummary: String

    public init(
        document: ArtboardDocument,
        reasoningSummary: String,
        assistantSummary: String
    ) {
        self.document = document
        self.reasoningSummary = reasoningSummary
        self.assistantSummary = assistantSummary
    }
}

/// Parametric primitive composition spec for compact 3B on-device models (e.g. Apple `SystemLanguageModel`)
/// when emitting compact design tokens instead of a full multi-kilobyte JSON node tree — still 100% free of fixed scene templates!
public struct OnDevicePrimitiveCompositionSpec: Codable, Sendable, Equatable {
    public let conceptTitle: String
    public let writingMode: ArtboardWritingMode
    public let headlineFont: ArtboardFontFamily
    public let maskShape: ArtboardMaskShape
    public let textureKind: ArtboardTextureKind
    public let paperHex: String
    public let inkHex: String
    public let accentHex: String
    public let ornamentKind: String // e.g. "contour", "monograph", "polaroid", "ticket", "minimal"
    public let headline: String?
    public let deckNote: String?
    public let reasoningSummary: String
    public let assistantSummary: String

    public init(
        conceptTitle: String,
        writingMode: ArtboardWritingMode = .horizontalTB,
        headlineFont: ArtboardFontFamily = .SongtiSC,
        maskShape: ArtboardMaskShape = .roundedRect,
        textureKind: ArtboardTextureKind = .paperFiber,
        paperHex: String = "#F4EFE6",
        inkHex: String = "#221E1A",
        accentHex: String = "#B54935",
        ornamentKind: String = "monograph",
        headline: String? = nil,
        deckNote: String? = nil,
        reasoningSummary: String,
        assistantSummary: String
    ) {
        self.conceptTitle = conceptTitle
        self.writingMode = writingMode
        self.headlineFont = headlineFont
        self.maskShape = maskShape
        self.textureKind = textureKind
        self.paperHex = paperHex
        self.inkHex = inkHex
        self.accentHex = accentHex
        self.ornamentKind = ornamentKind
        self.headline = headline
        self.deckNote = deckNote
        self.reasoningSummary = reasoningSummary
        self.assistantSummary = assistantSummary
    }
}

/// Legacy lightweight fallback plan kept for backward-compatible offline tests.
public struct OnDeviceArtboardCreativePlan: Codable, Sendable, Equatable {
    public let layoutKind: RealPhotoArtboardLayoutKind
    public let toneVariantIndex: Int
    public let headline: String?
    public let footNote: String?
    public let reasoningSummary: String
    public let assistantSummary: String

    public init(
        layoutKind: RealPhotoArtboardLayoutKind,
        toneVariantIndex: Int = 0,
        headline: String? = nil,
        footNote: String? = nil,
        reasoningSummary: String,
        assistantSummary: String
    ) {
        self.layoutKind = layoutKind
        self.toneVariantIndex = toneVariantIndex
        self.headline = headline
        self.footNote = footNote
        self.reasoningSummary = reasoningSummary
        self.assistantSummary = assistantSummary
    }
}

/// Unrestricted free-form multi-page `foliozero.artboard-deck/1.0` output directly authored by an LLM.
public struct OnDeviceFreeformArtboardDeckOutput: Codable, Sendable, Equatable {
    public var deck: ArtboardDeck
    public let reasoningSummary: String
    public let assistantSummary: String

    public init(
        deck: ArtboardDeck,
        reasoningSummary: String,
        assistantSummary: String
    ) {
        self.deck = deck
        self.reasoningSummary = reasoningSummary
        self.assistantSummary = assistantSummary
    }
}

/// Unified Artboard Art Director protocol seam.
public protocol ArtboardDirectorProvider: Sendable {
    var backendKind: ArtboardDirectorBackendKind { get }
    var isAvailable: Bool { get }
    func directArtboard(input: ArtboardDirectorInput) async throws -> ArtboardDirectorRunOutput
}

/// Unified Multi-Page Zine Deck (`foliozero.artboard-deck/1.0`) Art Director protocol seam.
public protocol ArtboardDeckDirectorProvider: Sendable {
    var backendKind: ArtboardDirectorBackendKind { get }
    var isAvailable: Bool { get }
    func directArtboardDeck(input: ArtboardDirectorInput) async throws -> ArtboardDirectorRunOutput
}

// MARK: - Shared AG-UI Event Stream Envelope & Free-Form Primitive Synthesizer

enum ArtboardAgUiEnvelopeBuilder {
    struct ParsedOfflineDirective: Equatable {
        let layout: RealPhotoArtboardLayoutKind?
        let stylePack: FolioStylePack?
        let toneVariant: Int?
        let density: ArtboardDensity?
        let preferVerticalTitle: Bool
    }

    static func parseRequestedLayout(from prompt: String?) -> ParsedOfflineDirective {
        guard let raw = prompt?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else {
            return ParsedOfflineDirective(layout: nil, stylePack: nil, toneVariant: nil, density: nil, preferVerticalTitle: false)
        }
        let lower = raw.lowercased()
        let preferVertical = lower.contains("竖排") || lower.contains("纵排") || lower.contains("vertical")
        let density: ArtboardDensity? = {
            if lower.contains("大留白") || lower.contains("留白") || lower.contains("呼吸") || lower.contains("airy") {
                return .airy
            }
            if lower.contains("更满") || lower.contains("满幅") || lower.contains("紧凑") || lower.contains("dense") {
                return .dense
            }
            return nil
        }()
        let stylePack: FolioStylePack? = {
            if lower.contains("银盐") || lower.contains("宽幅") || lower.contains("宽银幕") || lower.contains("电影") || lower.contains("cinema") {
                return .silverScope
            }
            if lower.contains("暗房") || lower.contains("黑刊") || lower.contains("darkroom") || lower.contains("noir") {
                return .darkroomNoir
            }
            if lower.contains("日光") || lower.contains("白瓷") || lower.contains("高白") || lower.contains("daylight") || lower.contains("porcelain") {
                return .daylightPress
            }
            if lower.contains("素棉") || lower.contains("棉纸") || lower.contains("日刊") || lower.contains("warm") {
                return .warmCotton
            }
            return nil
        }()
        let tone: Int? = {
            if lower.contains("暗") || lower.contains("夜") || lower.contains("黑刊") || lower.contains("dark") || lower.contains("night") {
                return 2
            }
            if lower.contains("冷") || lower.contains("矿石") || lower.contains("cool") {
                return 1
            }
            if lower.contains("暖") || lower.contains("棉纸") || lower.contains("素棉") || lower.contains("warm") {
                return 0
            }
            return stylePack?.defaultToneVariant
        }()
        let layout: RealPhotoArtboardLayoutKind? = {
            if lower.contains("日光") || lower.contains("白瓷") || lower.contains("高白") || lower.contains("daylight") {
                return .daylightEditorial
            }
            if lower.contains("色场") || lower.contains("期色") || lower.contains("撞色") || lower.contains("color") {
                return .colorField
            }
            if lower.contains("标本") || lower.contains("方阵") || lower.contains("网格") || lower.contains("typology") {
                return .typologyGrid
            }
            if lower.contains("电影") || lower.contains("宽银幕") || lower.contains("宽幅") || lower.contains("银盐") || lower.contains("cinema") || lower.contains("剧照") {
                return .cinemaSequence
            }
            if lower.contains("满版") || lower.contains("满幅") || lower.contains("封面") || lower.contains("bleed") || lower.contains("cover") {
                return .coverBleed
            }
            if lower.contains("白边") || lower.contains("polaroid") {
                return .polaroidNote
            }
            if lower.contains("双联") || lower.contains("不对称") || lower.contains("对页") || lower.contains("diptych") {
                return .editorialDiptych
            }
            if lower.contains("印样") || lower.contains("接触") || lower.contains("底片") || lower.contains("contact") {
                return .contactSheet
            }
            if lower.contains("暗房") || lower.contains("黑刊") {
                return .atmosphericPlate
            }
            if lower.contains("从头") || lower.contains("序幕") || lower.contains("时间线") || lower.contains("分镜") {
                return .fromStart
            }
            if lower.contains("白墙") || lower.contains("素棉") || lower.contains("棉纸") || lower.contains("画刊") || lower.contains("杂志") || lower.contains("magazine") || lower.contains("gallery") {
                return .magazinePage
            }
            if lower.contains("这一刻") || lower.contains("留白") || lower.contains("minimal") {
                return .magazinePage
            }
            return stylePack?.primaryLayout
        }()
        return ParsedOfflineDirective(
            layout: layout,
            stylePack: stylePack,
            toneVariant: tone,
            density: density,
            preferVerticalTitle: preferVertical
        )
    }

    /// Enforces locked hero ownership on any free-form LLM-generated `ArtboardDocument` so `userLockedCoverToken` is never hijacked,
    /// keeping any `matte: .person` foreground overlay aligned 1:1 (or pruning it if swapped onto a non-portrait frame).
    static func enforceLockedHero(
        in rawDoc: ArtboardDocument,
        lockedHeroToken: String?,
        eligibleFrames: [SemanticFrame]
    ) -> (document: ArtboardDocument, heroToken: String) {
        var doc = rawDoc
        let eligibleByToken = Dictionary(uniqueKeysWithValues: eligibleFrames.map { ($0.assetToken, $0) })

        var foundHeroToken: String?
        func findFirstHero(_ list: [ArtboardNode]) {
            for n in list where foundHeroToken == nil {
                switch n {
                case .photo(let p) where p.role == .hero && p.matte != .person:
                    foundHeroToken = p.asset
                case .group(let g):
                    findFirstHero(g.children)
                default:
                    break
                }
            }
        }
        findFirstHero(doc.nodes)

        if foundHeroToken == nil {
            for idx in doc.nodes.indices {
                if case .photo(var p) = doc.nodes[idx], p.matte != .person {
                    p.role = .hero
                    doc.nodes[idx] = .photo(p)
                    foundHeroToken = p.asset
                    break
                }
            }
        }

        if let locked = lockedHeroToken, let lockedFrame = eligibleByToken[locked], foundHeroToken != locked {
            let displaced = foundHeroToken
            let lockedSupportsMatte = (lockedFrame.supportsPersonMatte == true) || (lockedFrame.containsPortrait == true)
            var heroSwapped = false
            func swapLockedIntoHero(_ list: [ArtboardNode]) -> [ArtboardNode] {
                list.compactMap { node in
                    switch node {
                    case .photo(var p):
                        if p.matte == .person && p.asset == displaced {
                            guard lockedSupportsMatte else { return nil }
                            p.asset = locked
                            return .photo(p)
                        }
                        if !heroSwapped && p.matte != .person && (p.role == .hero || displaced == nil) {
                            heroSwapped = true
                            p.role = .hero
                            p.asset = locked
                            return .photo(p)
                        } else if p.matte != .person, p.asset == locked, let disp = displaced {
                            p.asset = disp
                            return .photo(p)
                        }
                        return .photo(p)
                    case .group(var g):
                        g.children = swapLockedIntoHero(g.children)
                        return g.children.isEmpty ? nil : .group(g)
                    default:
                        return node
                    }
                }
            }
            doc.nodes = swapLockedIntoHero(doc.nodes)
            foundHeroToken = locked
        }

        return (doc, foundHeroToken ?? lockedHeroToken ?? eligibleFrames.first?.assetToken ?? "")
    }

    /// Enforces `lockedHeroToken` strictly on Page 1 (`pages[0]`) of a multi-page `ArtboardDeck`.
    static func enforceLockedCoverOnDeck(
        in rawDeck: ArtboardDeck,
        lockedHeroToken: String?,
        eligibleFrames: [SemanticFrame]
    ) -> (deck: ArtboardDeck, coverToken: String) {
        var deck = rawDeck
        guard !deck.pages.isEmpty else {
            return (deck, lockedHeroToken ?? eligibleFrames.first?.assetToken ?? "")
        }
        let enforcedPage0 = enforceLockedHero(
            in: deck.pages[0],
            lockedHeroToken: lockedHeroToken,
            eligibleFrames: eligibleFrames
        )
        deck.pages[0] = enforcedPage0.document
        return (deck, enforcedPage0.heroToken)
    }

    /// Synthesizes a genuinely bespoke free-form `ArtboardDocument` from open-ended graphic primitives
    /// (vertical-rl vs horizontal-tb, arbitrary font family, arbitrary paper/ink/accent hexes, contour/monograph ornaments).
    static func synthesizeFreeformDocument(
        spec: OnDevicePrimitiveCompositionSpec,
        snapshot: FolioSnapshot
    ) throws -> (document: ArtboardDocument, heroToken: String) {
        let draft = snapshot.resolvedArtboardDraft()
        let (selectedFrames, heroToken) = RealPhotoArtboardEngine.selectPosterFrames(from: snapshot, draft: draft)
        guard !selectedFrames.isEmpty else {
            throw ArtboardDirectorError.noEligibleFrames
        }
        let heroFrame = selectedFrames.first(where: { $0.assetToken == heroToken }) ?? selectedFrames[0]
        let supportFrames = selectedFrames.filter { $0.assetToken != heroFrame.assetToken }

        let paperHex = ArtboardColor.parse(spec.paperHex) != nil ? spec.paperHex : "#F4EFE6"
        let inkHex = ArtboardColor.parse(spec.inkHex) != nil ? spec.inkHex : "#201D1A"
        let accentHex = ArtboardColor.parse(spec.accentHex) != nil ? spec.accentHex : (heroFrame.dominantPalette.first ?? "#B54935")
        let paperLum = ArtboardColor.parse(paperHex)?.relativeLuminance ?? 0.85
        let isDark = paperLum < 0.22
        let mutedHex = isDark ? "#9CA6B2" : "#696158"
        let ruleHex = isDark ? "#333A42" : "#D8CFC2"
        let cardHex = isDark ? "#1C2127" : "#FCF9F3"

        let validHeadlineWeight: ArtboardFontWeight = {
            if ArtboardFontRegistry.isWeightAvailable(.bold, for: spec.headlineFont) { return .bold }
            if ArtboardFontRegistry.isWeightAvailable(.semibold, for: spec.headlineFont) { return .semibold }
            if ArtboardFontRegistry.isWeightAvailable(.medium, for: spec.headlineFont) { return .medium }
            return .regular
        }()

        let designSystem = ArtboardDesignSystem(
            palette: [
                "paper": paperHex,
                "card": cardHex,
                "ink": inkHex,
                "muted": mutedHex,
                "rule": ruleHex,
                "accent": accentHex,
            ],
            fonts: [
                "headline": ArtboardFontStyle(
                    family: spec.headlineFont,
                    weight: validHeadlineWeight,
                    size: spec.writingMode == .verticalRL ? 56 : 52,
                    letterSpacing: spec.writingMode == .verticalRL ? 3.5 : 1.8,
                    lineHeight: 1.24,
                    fill: "ink"
                ),
                "body": ArtboardFontStyle(family: .PingFangSC, weight: .regular, size: 24, lineHeight: 1.38, fill: "muted"),
                "mono": ArtboardFontStyle(family: .Menlo, weight: .regular, size: 20, letterSpacing: 1.6, fill: "accent"),
            ],
            textures: [
                ArtboardCanvasTexture(kind: spec.textureKind, intensity: isDark ? 0.16 : 0.20, seed: 23, layer: .under),
            ]
        )

        var nodes: [ArtboardNode] = []

        // Free-form vector ornament layer
        if spec.ornamentKind == "contour" {
            nodes.append(.path(ArtboardPathNode(
                id: "ornament_contour_1",
                opacity: 0.65,
                role: .decor,
                d: "M 56 220 Q 380 140 720 250 T 1144 190",
                fill: "none",
                stroke: "rule",
                strokeWidth: 2,
                dash: [8, 6]
            )))
        } else {
            nodes.append(.rect(ArtboardRectNode(
                id: "ornament_frame",
                role: .decor,
                x: 48,
                y: 48,
                w: 1104,
                h: 1504,
                r: 14,
                fill: "card",
                stroke: "rule",
                strokeWidth: 1.5
            )))
        }

        let mask: ArtboardPhotoMask = {
            switch spec.maskShape {
            case .polaroid:
                return ArtboardPhotoMask(shape: .polaroid, border: 22, bottom: 88, frameFill: cardHex)
            case .stampNotch:
                return ArtboardPhotoMask(shape: .stampNotch, notch: 9, step: 26, border: 18, frameFill: cardHex)
            case .tornEdge:
                return ArtboardPhotoMask(shape: .tornEdge, step: 18, amplitude: 8, seed: 11)
            case .circle:
                return ArtboardPhotoMask(shape: .circle)
            case .rect:
                return ArtboardPhotoMask(shape: .rect)
            case .roundedRect:
                return ArtboardPhotoMask(shape: .roundedRect, radius: 12)
            }
        }()

        let resolvedHeadline = spec.headline?.trimmingCharacters(in: .whitespacesAndNewlines)
        let titleText = (resolvedHeadline?.isEmpty == false ? resolvedHeadline! : (snapshot.narrativeAnchor ?? spec.conceptTitle))

        if spec.writingMode == .verticalRL {
            // Vertical CJK asymmetric composition: tall hero on left, vertical masthead column on top-right
            let heroH: Double = supportFrames.isEmpty ? 1140 : 880
            nodes.append(.photo(ArtboardPhotoNode(
                id: "freeform_hero",
                role: .hero,
                x: 84,
                y: 108,
                w: 848,
                h: heroH,
                asset: heroFrame.assetToken,
                mask: mask,
                cropIntent: heroFrame.containsPortrait == true ? .keepAllFaces : .salientCenter,
                shadow: ArtboardShadow(dx: 0, dy: 12, blur: 26, color: "#000000", opacity: isDark ? 0.35 : 0.12)
            )))
            nodes.append(.text(ArtboardTextNode(
                id: "freeform_headline",
                role: .headline,
                x: 968,
                y: 116,
                w: 140,
                h: 760,
                text: titleText,
                style: "headline",
                writingMode: .verticalRL,
                bind: ArtboardTextBind(key: .userTitle)
            )))
            if let sub = supportFrames.first {
                nodes.append(.photo(ArtboardPhotoNode(
                    id: "freeform_support_1",
                    role: .support,
                    x: 84,
                    y: 1024,
                    w: 460,
                    h: 440,
                    asset: sub.assetToken,
                    mask: ArtboardPhotoMask(shape: .roundedRect, radius: 10),
                    cropIntent: sub.containsPortrait == true ? .keepAllFaces : .salientCenter
                )))
            }
            if let note = spec.deckNote, !note.isEmpty {
                nodes.append(.text(ArtboardTextNode(
                    id: "freeform_deck",
                    role: .caption,
                    x: supportFrames.isEmpty ? 84 : 580,
                    y: supportFrames.isEmpty ? 1290 : 1080,
                    w: supportFrames.isEmpty ? 840 : 520,
                    h: 160,
                    text: note,
                    style: "body",
                    maxLines: 3
                )))
            }
        } else {
            let heroH: Double = supportFrames.isEmpty ? 980 : 720
            nodes.append(.text(ArtboardTextNode(
                id: "freeform_kicker",
                role: .label,
                x: 92,
                y: 88,
                w: 680,
                h: 32,
                text: spec.conceptTitle.uppercased(),
                style: "mono"
            )))
            nodes.append(.photo(ArtboardPhotoNode(
                id: "freeform_hero",
                role: .hero,
                x: 92,
                y: 144,
                w: 1016,
                h: heroH,
                asset: heroFrame.assetToken,
                mask: mask,
                cropIntent: heroFrame.containsPortrait == true ? .keepAllFaces : .salientCenter,
                shadow: ArtboardShadow(dx: 0, dy: 12, blur: 26, color: "#000000", opacity: isDark ? 0.35 : 0.12)
            )))
            var nextY = 144 + heroH + 32
            if !supportFrames.isEmpty {
                let subs = Array(supportFrames.prefix(2))
                let gap: Double = 24
                let eachW = (1016.0 - gap * Double(subs.count - 1)) / Double(subs.count)
                for (i, sf) in subs.enumerated() {
                    nodes.append(.photo(ArtboardPhotoNode(
                        id: "freeform_support_\(i + 1)",
                        role: .support,
                        x: 92 + Double(i) * (eachW + gap),
                        y: nextY,
                        w: eachW,
                        h: 300,
                        asset: sf.assetToken,
                        mask: ArtboardPhotoMask(shape: .roundedRect, radius: 10),
                        cropIntent: sf.containsPortrait == true ? .keepAllFaces : .salientCenter
                    )))
                }
                nextY += 332
            }
            nodes.append(.text(ArtboardTextNode(
                id: "freeform_headline",
                role: .headline,
                x: 92,
                y: min(1330, nextY),
                w: 1016,
                h: 82,
                text: titleText,
                style: "headline",
                maxLines: 1,
                bind: ArtboardTextBind(key: .userTitle)
            )))
            if let note = spec.deckNote, !note.isEmpty {
                nodes.append(.text(ArtboardTextNode(
                    id: "freeform_deck",
                    role: .caption,
                    x: 92,
                    y: min(1420, nextY + 88),
                    w: 760,
                    h: 80,
                    text: note,
                    style: "body",
                    maxLines: 2
                )))
            }
        }

        nodes.append(.text(ArtboardTextNode(
            id: "freeform_date_bind",
            role: .label,
            x: 820,
            y: 1492,
            w: 288,
            h: 34,
            text: "\(selectedFrames.count) FRAMES",
            style: "mono",
            align: .end,
            bind: ArtboardTextBind(key: .exifDate)
        )))

        let doc = ArtboardDocument(
            id: "freeform_\(snapshot.tripId)_\(abs(Int(Date().timeIntervalSince1970 * 1000)) % 100_000)",
            direction: ArtboardDirection(
                title: titleText,
                concept: spec.conceptTitle,
                voice: spec.ornamentKind,
                why: spec.reasoningSummary,
                axes: ArtboardDirectionAxes(
                    layout: "\(spec.ornamentKind)_\(spec.writingMode.rawValue)",
                    palette: paperHex,
                    type: "\(spec.headlineFont.rawValue) + PingFangSC",
                    material: spec.textureKind.rawValue,
                    density: supportFrames.isEmpty ? .airy : .balanced,
                    voice: spec.conceptTitle
                )
            ),
            canvas: ArtboardCanvas(width: 1200, height: 1600, publishMode: .carousel34, background: "paper", safeInset: 48),
            designSystem: designSystem,
            nodes: nodes
        )
        return enforceLockedHero(in: doc, lockedHeroToken: snapshot.userLockedCoverToken, eligibleFrames: snapshot.eligibleFrames)
    }

    static func wrapDocumentAsAgUiStream(
        snapshot: FolioSnapshot,
        document: ArtboardDocument,
        heroToken: String,
        reasoning: String,
        assistantMessage: String,
        runIdPrefix: String
    ) throws -> (runId: String, events: [AgUiEvent]) {
        let docJSON = try JSONValue.fromEncodable(document)
        let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
        let runId = "\(runIdPrefix)_\(abs(nowMs) % 1_000_000)"
        let msgId = "msg_\(runId)"

        var lockedObj: [String: JSONValue] = [:]
        for (tok, rec) in snapshot.lockedAssets where rec.locked {
            if let encoded = try? JSONValue.fromEncodable(rec) {
                lockedObj[tok] = encoded
            }
        }
        if let pinned = snapshot.userLockedCoverToken, lockedObj[pinned] == nil {
            let grade = snapshot.frames.first(where: { $0.assetToken == pinned })?.manualGrade
            let rec = LockedAssetRecord(locked: true, role: "cover", manualGrade: grade)
            if let encoded = try? JSONValue.fromEncodable(rec) {
                lockedObj[pinned] = encoded
            }
        }

        let events: [AgUiEvent] = [
            AgUiEvent(type: "RUN_STARTED", seq: 1, timestamp: nowMs, threadId: snapshot.threadId, runId: runId),
            AgUiEvent(
                type: "CUSTOM",
                seq: 2,
                timestamp: nowMs + 10,
                threadId: snapshot.threadId,
                runId: runId,
                name: CatalogRegistry.reasoningNamespace,
                value: .object(["delta": .string(reasoning)])
            ),
            AgUiEvent(
                type: "TEXT_MESSAGE_START",
                seq: 3,
                timestamp: nowMs + 20,
                threadId: snapshot.threadId,
                runId: runId,
                messageId: msgId,
                role: "assistant"
            ),
            AgUiEvent(
                type: "TEXT_MESSAGE_CONTENT",
                seq: 4,
                timestamp: nowMs + 30,
                threadId: snapshot.threadId,
                runId: runId,
                messageId: msgId,
                delta: .string(assistantMessage)
            ),
            AgUiEvent(
                type: "TEXT_MESSAGE_END",
                seq: 5,
                timestamp: nowMs + 40,
                threadId: snapshot.threadId,
                runId: runId,
                messageId: msgId
            ),
            AgUiEvent(
                type: "STATE_SNAPSHOT",
                seq: 6,
                timestamp: nowMs + 50,
                threadId: snapshot.threadId,
                runId: runId,
                snapshot: .object([
                    "tripId": .string(snapshot.tripId),
                    "surfaceId": .string(snapshot.surfaceId),
                    "status": .string("projecting"),
                    "artboardLayoutConcept": .string(document.direction.axes.layout),
                    "artboardPaletteConcept": .string(document.direction.axes.palette),
                    "coverAssetToken": .string(heroToken),
                    "lockedAssets": .object(lockedObj),
                ])
            ),
            AgUiEvent(
                type: "CUSTOM",
                seq: 7,
                timestamp: nowMs + 60,
                threadId: snapshot.threadId,
                runId: runId,
                name: CatalogRegistry.artboardNamespace,
                value: .object([
                    "updateArtboard": .object([
                        "surfaceId": .string(snapshot.surfaceId),
                        "document": docJSON,
                    ]),
                ])
            ),
            AgUiEvent(
                type: "STATE_DELTA",
                seq: 8,
                timestamp: nowMs + 70,
                threadId: snapshot.threadId,
                runId: runId,
                delta: .array([
                    .object([
                        "op": .string("replace"),
                        "path": .string("/status"),
                        "value": .string("ready"),
                    ]),
                ])
            ),
            AgUiEvent(type: "RUN_FINISHED", seq: 9, timestamp: nowMs + 80, threadId: snapshot.threadId, runId: runId),
        ]
        return (runId, events)
    }

    static func wrapDeckAsAgUiStream(
        snapshot: FolioSnapshot,
        deck: ArtboardDeck,
        coverToken: String,
        reasoning: String,
        assistantMessage: String,
        runIdPrefix: String
    ) throws -> (runId: String, events: [AgUiEvent]) {
        let deckJSON = try JSONValue.fromEncodable(deck)
        let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
        let runId = "\(runIdPrefix)_\(abs(nowMs) % 1_000_000)"
        let msgId = "msg_\(runId)"

        var lockedObj: [String: JSONValue] = [:]
        for (tok, rec) in snapshot.lockedAssets where rec.locked {
            if let encoded = try? JSONValue.fromEncodable(rec) {
                lockedObj[tok] = encoded
            }
        }
        if let pinned = snapshot.userLockedCoverToken, lockedObj[pinned] == nil {
            let grade = snapshot.frames.first(where: { $0.assetToken == pinned })?.manualGrade
            let rec = LockedAssetRecord(locked: true, role: "cover", manualGrade: grade)
            if let encoded = try? JSONValue.fromEncodable(rec) {
                lockedObj[pinned] = encoded
            }
        }

        let events: [AgUiEvent] = [
            AgUiEvent(type: "RUN_STARTED", seq: 1, timestamp: nowMs, threadId: snapshot.threadId, runId: runId),
            AgUiEvent(
                type: "CUSTOM",
                seq: 2,
                timestamp: nowMs + 10,
                threadId: snapshot.threadId,
                runId: runId,
                name: CatalogRegistry.reasoningNamespace,
                value: .object(["delta": .string(reasoning)])
            ),
            AgUiEvent(
                type: "TEXT_MESSAGE_START",
                seq: 3,
                timestamp: nowMs + 20,
                threadId: snapshot.threadId,
                runId: runId,
                messageId: msgId,
                role: "assistant"
            ),
            AgUiEvent(
                type: "TEXT_MESSAGE_CONTENT",
                seq: 4,
                timestamp: nowMs + 30,
                threadId: snapshot.threadId,
                runId: runId,
                messageId: msgId,
                delta: .string(assistantMessage)
            ),
            AgUiEvent(
                type: "TEXT_MESSAGE_END",
                seq: 5,
                timestamp: nowMs + 40,
                threadId: snapshot.threadId,
                runId: runId,
                messageId: msgId
            ),
            AgUiEvent(
                type: "STATE_SNAPSHOT",
                seq: 6,
                timestamp: nowMs + 50,
                threadId: snapshot.threadId,
                runId: runId,
                snapshot: .object([
                    "tripId": .string(snapshot.tripId),
                    "surfaceId": .string(snapshot.surfaceId),
                    "status": .string("projecting"),
                    "artboardDeckConcept": .string(deck.concept),
                    "artboardDeckPageCount": .int(deck.pages.count),
                    "coverAssetToken": .string(coverToken),
                    "lockedAssets": .object(lockedObj),
                ])
            ),
            AgUiEvent(
                type: "CUSTOM",
                seq: 7,
                timestamp: nowMs + 60,
                threadId: snapshot.threadId,
                runId: runId,
                name: CatalogRegistry.artboardNamespace,
                value: .object([
                    "updateArtboardDeck": .object([
                        "surfaceId": .string(snapshot.surfaceId),
                        "deck": deckJSON,
                    ]),
                ])
            ),
            AgUiEvent(
                type: "STATE_DELTA",
                seq: 8,
                timestamp: nowMs + 70,
                threadId: snapshot.threadId,
                runId: runId,
                delta: .array([
                    .object([
                        "op": .string("replace"),
                        "path": .string("/status"),
                        "value": .string("ready"),
                    ]),
                ])
            ),
            AgUiEvent(type: "RUN_FINISHED", seq: 9, timestamp: nowMs + 80, threadId: snapshot.threadId, runId: runId),
        ]
        return (runId, events)
    }
}

// MARK: - 1. Offline Zero-Network Fallback Director (Airplane-Mode Only)

public struct OfflineSceneBriefArtboardDirector: ArtboardDirectorProvider {
    public let backendKind: ArtboardDirectorBackendKind = .offlineSceneBrief
    public var isAvailable: Bool { true }
    private let assetStore: LocalAssetStore

    public init(assetStore: LocalAssetStore = .shared) {
        self.assetStore = assetStore
    }

    public func directArtboard(input: ArtboardDirectorInput) async throws -> ArtboardDirectorRunOutput {
        guard !input.snapshot.eligibleFrames.isEmpty else {
            throw ArtboardDirectorError.noEligibleFrames
        }

        let detected = RealPhotoArtboardEngine.detectScene(from: input.snapshot)
        let parsed = ArtboardAgUiEnvelopeBuilder.parseRequestedLayout(from: input.userPrompt)

        var workingSnap = input.snapshot
        var draft = workingSnap.resolvedArtboardDraft()
        if let pack = parsed.stylePack {
            draft.stylePack = pack
        }
        draft.layoutKind = parsed.layout ?? parsed.stylePack?.primaryLayout ?? detected.recommendedLayout
        if let tone = parsed.toneVariant {
            draft.toneVariantIndex = tone
        }
        if let density = parsed.density {
            draft.layoutDensity = density
        }
        if parsed.preferVerticalTitle {
            draft.preferVerticalTitle = true
            if draft.customTitle == nil && (workingSnap.narrativeAnchor?.isEmpty ?? true) {
                let candidates = RealPhotoArtboardEngine.generateFactualTitleCandidates(
                    frames: workingSnap.eligibleFrames,
                    heroFrame: workingSnap.eligibleFrames[0],
                    localMetadata: workingSnap.frameLocalMetadata,
                    authenticDate: nil,
                    detectedScene: detected
                )
                draft.customTitle = candidates.first
            }
        }
        workingSnap.artboardDraft = draft

        guard let built = RealPhotoArtboardEngine.buildArtboard(
            from: workingSnap,
            layoutOverride: draft.layoutKind,
            stylePackOverride: parsed.stylePack,
            densityOverride: parsed.density,
            preferVerticalTitleOverride: parsed.preferVerticalTitle ? true : nil,
            ignoreCuratedDocument: true,
            assetStore: assetStore
        ) else {
            throw ArtboardDirectorError.noEligibleFrames
        }

        let topLabels = input.sceneBrief.topAggregatedLabels.prefix(3).map(\.identifier).joined(separator: ", ")
        let verticalNote = parsed.preferVerticalTitle ? fzL("director.note.vertical") : ""
        let reasoning = "本机离线编排（0 字节外发）：聚合端侧标签 [\(topLabels)]，采用「\(built.layoutKind.displayTitle)」版式与「\(built.usedToneName)」纸面\(verticalNote)。"
        let assistant = fzL("director.offline.poster_done", verticalNote)

        let wrapped = try ArtboardAgUiEnvelopeBuilder.wrapDocumentAsAgUiStream(
            snapshot: workingSnap,
            document: built.document,
            heroToken: built.heroToken,
            reasoning: reasoning,
            assistantMessage: assistant,
            runIdPrefix: "run_offline_artboard"
        )
        return ArtboardDirectorRunOutput(
            backend: .offlineSceneBrief,
            runId: wrapped.runId,
            events: wrapped.events,
            sentWireBytes: 0
        )
    }
}

// MARK: - 2. On-Device Apple Foundation Models / Custom Local LLM Free-Form Artboard Director (0 Wire Bytes)

/// Pluggable seam for on-device LLMs (`FoundationModels` / MLX / custom local model).
/// Supports direct, unrestricted `ArtboardDocument` node-tree generation (`FreeformDocumentGenerator`)
/// as well as open-ended primitive composition for compact 3B models — zero preset scene ceiling!
public struct OnDeviceFoundationModelArtboardDirector: ArtboardDirectorProvider {
    public typealias FreeformDocumentGenerator = @Sendable (
        _ brief: CollectionSceneBrief,
        _ frames: [SemanticFrame],
        _ userPrompt: String?,
        _ lockedHeroToken: String?
    ) async throws -> OnDeviceFreeformArtboardOutput

    public typealias StructuredPlanGenerator = @Sendable (
        _ brief: CollectionSceneBrief,
        _ detected: RealPhotoSceneDetection,
        _ userPrompt: String?,
        _ lockedHeroToken: String?
    ) async throws -> OnDeviceArtboardCreativePlan

    public let backendKind: ArtboardDirectorBackendKind = .onDeviceFoundationModels
    private let freeformGenerator: FreeformDocumentGenerator?
    private let customGenerator: StructuredPlanGenerator?
    private let fallbackToOfflineWhenUnavailable: Bool
    private let assetStore: LocalAssetStore

    /// Primary initializer for unrestricted free-form `ArtboardDocument` generation.
    public init(
        assetStore: LocalAssetStore = .shared,
        fallbackToOfflineWhenUnavailable: Bool = false,
        freeformGenerator: @escaping FreeformDocumentGenerator
    ) {
        self.assetStore = assetStore
        self.fallbackToOfflineWhenUnavailable = fallbackToOfflineWhenUnavailable
        self.freeformGenerator = freeformGenerator
        self.customGenerator = nil
    }

    public init(
        assetStore: LocalAssetStore = .shared,
        fallbackToOfflineWhenUnavailable: Bool = true,
        customGenerator: StructuredPlanGenerator? = nil
    ) {
        self.assetStore = assetStore
        self.fallbackToOfflineWhenUnavailable = fallbackToOfflineWhenUnavailable
        self.freeformGenerator = nil
        self.customGenerator = customGenerator
    }

    public static var isSystemFoundationModelAvailable: Bool {
        #if canImport(FoundationModels)
        if #available(iOS 26.0, macOS 26.0, *) {
            return SystemLanguageModel.default.isAvailable
        }
        #endif
        return false
    }

    public var isAvailable: Bool {
        freeformGenerator != nil || customGenerator != nil || Self.isSystemFoundationModelAvailable
    }

    public func directArtboard(input: ArtboardDirectorInput) async throws -> ArtboardDirectorRunOutput {
        let eligible = input.snapshot.eligibleFrames
        guard !eligible.isEmpty else {
            throw ArtboardDirectorError.noEligibleFrames
        }
        let lockedHero = input.snapshot.userLockedCoverToken

        // Path A: Direct unrestricted free-form `ArtboardDocument` generator (zero preset scene ceiling!)
        if let freeformGenerator {
            let output = try await freeformGenerator(input.sceneBrief, eligible, input.userPrompt, lockedHero)
            let enforced = ArtboardAgUiEnvelopeBuilder.enforceLockedHero(
                in: output.document,
                lockedHeroToken: lockedHero,
                eligibleFrames: eligible
            )
            let wrapped = try ArtboardAgUiEnvelopeBuilder.wrapDocumentAsAgUiStream(
                snapshot: input.snapshot,
                document: enforced.document,
                heroToken: enforced.heroToken,
                reasoning: output.reasoningSummary,
                assistantMessage: output.assistantSummary,
                runIdPrefix: "run_ondevice_freeform"
            )
            return ArtboardDirectorRunOutput(
                backend: .onDeviceFoundationModels,
                runId: wrapped.runId,
                events: wrapped.events,
                sentWireBytes: 0
            )
        }

        // Path B: Apple `SystemLanguageModel` (`FoundationModels`) free-form primitive composition (zero preset 6-enum!)
        if customGenerator == nil,
           let primitiveSpec = try await runAppleFoundationModelFreeformIfAvailable(
               brief: input.sceneBrief,
               frames: eligible,
               userPrompt: input.userPrompt
           )
        {
            let synthesized = try ArtboardAgUiEnvelopeBuilder.synthesizeFreeformDocument(
                spec: primitiveSpec,
                snapshot: input.snapshot
            )
            let wrapped = try ArtboardAgUiEnvelopeBuilder.wrapDocumentAsAgUiStream(
                snapshot: input.snapshot,
                document: synthesized.document,
                heroToken: synthesized.heroToken,
                reasoning: primitiveSpec.reasoningSummary,
                assistantMessage: primitiveSpec.assistantSummary,
                runIdPrefix: "run_ondevice_fm"
            )
            return ArtboardDirectorRunOutput(
                backend: .onDeviceFoundationModels,
                runId: wrapped.runId,
                events: wrapped.events,
                sentWireBytes: 0
            )
        }

        // Path C: Legacy injected plan generator or offline airplane-mode fallback
        let detected = RealPhotoArtboardEngine.detectScene(from: input.snapshot)
        if let generator = customGenerator {
            let plan = try await generator(input.sceneBrief, detected, input.userPrompt, lockedHero)
            var workingSnap = input.snapshot
            var draft = workingSnap.resolvedArtboardDraft()
            draft.layoutKind = plan.layoutKind
            draft.toneVariantIndex = ((plan.toneVariantIndex % 3) + 3) % 3
            if let headline = plan.headline?.trimmingCharacters(in: .whitespacesAndNewlines),
               !headline.isEmpty,
               PrivacyFirewall.validateSensitiveText(headline, fieldLabel: "headline", maxLength: 32).isEmpty
            {
                draft.customTitle = headline
            }
            if let foot = plan.footNote?.trimmingCharacters(in: .whitespacesAndNewlines),
               !foot.isEmpty,
               PrivacyFirewall.validateSensitiveText(foot, fieldLabel: "footNote", maxLength: 36).isEmpty
            {
                draft.customFootNote = foot
            }
            workingSnap.artboardDraft = draft

            guard let built = RealPhotoArtboardEngine.buildArtboard(
                from: workingSnap,
                layoutOverride: plan.layoutKind,
                ignoreCuratedDocument: true,
                assetStore: assetStore
            ) else {
                throw ArtboardDirectorError.noEligibleFrames
            }
            if let lockedHero, built.heroToken != lockedHero {
                throw ArtboardDirectorError.generationFailed("LOCKED_FRAME_OVERWRITE_FORBIDDEN:\(lockedHero)")
            }
            let wrapped = try ArtboardAgUiEnvelopeBuilder.wrapDocumentAsAgUiStream(
                snapshot: workingSnap,
                document: built.document,
                heroToken: built.heroToken,
                reasoning: plan.reasoningSummary,
                assistantMessage: plan.assistantSummary,
                runIdPrefix: "run_ondevice_plan"
            )
            return ArtboardDirectorRunOutput(
                backend: .onDeviceFoundationModels,
                runId: wrapped.runId,
                events: wrapped.events,
                sentWireBytes: 0
            )
        }

        if fallbackToOfflineWhenUnavailable {
            return try await OfflineSceneBriefArtboardDirector(assetStore: assetStore).directArtboard(input: input)
        }
        throw ArtboardDirectorError.onDeviceFoundationModelUnavailable(fzL("director.fm.not_enabled"))
    }

    private func runAppleFoundationModelFreeformIfAvailable(
        brief: CollectionSceneBrief,
        frames: [SemanticFrame],
        userPrompt: String?
    ) async throws -> OnDevicePrimitiveCompositionSpec? {
        #if canImport(FoundationModels)
        if #available(iOS 26.0, macOS 26.0, *), SystemLanguageModel.default.isAvailable {
            let labels = brief.topAggregatedLabels.prefix(6).map(\.identifier).joined(separator: ", ")
            let ocr = brief.ocrKeywords.prefix(3).joined(separator: ", ")
            let palette = Array(frames.flatMap(\.dominantPalette).prefix(5)).joined(separator: ", ")
            let session = LanguageModelSession(
                instructions: """
                你是「零印 · FolioZero」本机自由画报艺术总监。不套任何固定场景模板，根据照片视觉标签、主色卡和用户想法自由构思版式：
                只输出一行竖线分隔参数：
                概念名称|排版方向(horizontal-tb或vertical-rl)|字体(SongtiSC/KaitiSC/PingFangSC/Didot/Futura/Menlo)|照片遮罩(rect/roundedRect/polaroid/stampNotch/tornEdge)|纸张纹理(paperFiber/newsprint/filmGrain/halftone/linen)|底色Hex|墨色Hex|点缀Hex|装饰风格(monograph/contour)|标题(<=14字)|简短注脚(<=28字，绝不编造店名价格日期)
                """
            )
            let promptText = "画面标签:\(labels); 现场词:\(ocr); 实采主色:\(palette); 用户需求:\(userPrompt ?? "读懂画面自由发挥")"
            let response = try await session.respond(to: promptText)
            let parts = response.content
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .split(separator: "|", omittingEmptySubsequences: false)
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }

            let concept = parts.first.flatMap { $0.isEmpty ? nil : String($0.prefix(24)) } ?? "自由现画单页"
            let wMode = (parts.count > 1 ? ArtboardWritingMode(rawValue: parts[1]) : nil) ?? .horizontalTB
            let font = (parts.count > 2 ? ArtboardFontFamily(rawValue: parts[2]) : nil) ?? .SongtiSC
            let mask = (parts.count > 3 ? ArtboardMaskShape(rawValue: parts[3]) : nil) ?? .roundedRect
            let tex = (parts.count > 4 ? ArtboardTextureKind(rawValue: parts[4]) : nil) ?? .paperFiber
            let paper = parts.count > 5 && parts[5].hasPrefix("#") ? parts[5] : "#F4EFE6"
            let ink = parts.count > 6 && parts[6].hasPrefix("#") ? parts[6] : "#201D1A"
            let accent = parts.count > 7 && parts[7].hasPrefix("#") ? parts[7] : (frames.first?.dominantPalette.first ?? "#B54935")
            let ornament = parts.count > 8 && !parts[8].isEmpty ? parts[8] : "monograph"
            let headline = parts.count > 9 && !parts[9].isEmpty ? String(parts[9].prefix(20)) : nil
            let deck = parts.count > 10 && !parts[10].isEmpty ? String(parts[10].prefix(40)) : nil

            let safeHeadline = headline.flatMap {
                PrivacyFirewall.validateSensitiveText($0, fieldLabel: "headline", maxLength: 32).isEmpty ? $0 : nil
            }
            let safeDeck = deck.flatMap {
                PrivacyFirewall.validateSensitiveText($0, fieldLabel: "deckNote", maxLength: 64).isEmpty ? $0 : nil
            }

            return OnDevicePrimitiveCompositionSpec(
                conceptTitle: concept,
                writingMode: wMode,
                headlineFont: font,
                maskShape: mask,
                textureKind: tex,
                paperHex: paper,
                inkHex: ink,
                accentHex: accent,
                ornamentKind: ornament,
                headline: safeHeadline,
                deckNote: safeDeck,
                reasoningSummary: "本机 Apple Foundation Models 自由构图（0 字节离机）：「\(concept)」· \(wMode.rawValue) · \(font.rawValue)。",
                assistantSummary: "已由本机模型为你自由现画「\(concept)」画报。"
            )
        }
        #endif
        return nil
    }
}

public extension RealPhotoArtboardLayoutKind {
    /// Resolves offline fallback layout identifiers when present.
    static func fromProtocolIdentifier(_ raw: String) -> RealPhotoArtboardLayoutKind? {
        if let direct = RealPhotoArtboardLayoutKind(rawValue: raw) {
            return direct
        }
        switch raw {
        case "thisMoment": return .thisMoment
        case "coverBleed": return .coverBleed
        case "atmosphericPlate": return .atmosphericPlate
        case "colorField": return .colorField
        case "typologyGrid": return .typologyGrid
        case "cinemaSequence": return .cinemaSequence
        case "polaroidNote": return .polaroidNote
        case "editorialDiptych": return .editorialDiptych
        case "contactSheet": return .contactSheet
        case "diningReceipt": return .magazinePage
        case "petJournal": return .thisMoment
        case "outingTicket": return .fromStart
        case "fromStart": return .fromStart
        case "magazinePage": return .magazinePage
        case "daylightEditorial": return .daylightEditorial
        default: return nil
        }
    }
}

// MARK: - 3. Remote BYOK Free-Form AG-UI Artboard Director (0 Raw Pixels, Direct `foliozero.artboard/1.0` Node Tree)

public struct RemoteAgUiArtboardDirector: ArtboardDirectorProvider {
    public let backendKind: ArtboardDirectorBackendKind = .remoteBYOK
    public var isAvailable: Bool { true }
    private let client: AgUiClient

    public init(client: AgUiClient = AgUiClient()) {
        self.client = client
    }

    public func directArtboard(input: ArtboardDirectorInput) async throws -> ArtboardDirectorRunOutput {
        let trimmedBase = input.serverBaseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedBase.isEmpty else {
            throw AgUiClient.ClientError.invalidURL(input.serverBaseURL)
        }

        // Incremental RFC 6902 `patchArtboard` relayout when an active remote run & prompt exist
        if let runId = input.existingRunId, !runId.isEmpty,
           let prompt = input.userPrompt?.trimmingCharacters(in: .whitespacesAndNewlines), !prompt.isEmpty
        {
            let res = try await client.sendArtboardRelayoutActionWithMetrics(
                baseURLString: trimmedBase,
                runId: runId,
                threadId: input.snapshot.threadId,
                surfaceId: input.snapshot.surfaceId,
                prompt: prompt,
                userConfirmed: input.outboundPayload.userConfirmedAudit,
                consentGrant: input.consentGrant,
                requireConsentGrant: input.requireConsentGrant
            )
            return ArtboardDirectorRunOutput(
                backend: .remoteBYOK,
                runId: runId,
                events: res.events,
                sentWireBytes: res.sentBytes
            )
        }

        // Full streaming zero-pixel free-form curation via POST /v1/artboards/stream
        var payload = input.outboundPayload
        if let prompt = input.userPrompt?.trimmingCharacters(in: .whitespacesAndNewlines), !prompt.isEmpty {
            payload.editorialGoal = prompt
        }
        let res = try await client.streamArtboardRun(
            baseURLString: trimmedBase,
            payload: payload,
            consentGrant: input.consentGrant,
            requireConsentGrant: input.requireConsentGrant
        )
        return ArtboardDirectorRunOutput(
            backend: .remoteBYOK,
            runId: res.runId,
            events: res.events,
            sentWireBytes: res.audit.structuredPayloadBytes
        )
    }
}

// MARK: - Multi-Page Zine Deck Directors (`foliozero.artboard-deck/1.0`)

public struct OfflineSceneBriefArtboardDeckDirector: ArtboardDeckDirectorProvider {
    public let backendKind: ArtboardDirectorBackendKind = .offlineSceneBrief
    public var isAvailable: Bool { true }
    private let assetStore: LocalAssetStore

    public init(assetStore: LocalAssetStore = .shared) {
        self.assetStore = assetStore
    }

    public func directArtboardDeck(input: ArtboardDirectorInput) async throws -> ArtboardDirectorRunOutput {
        let eligible = input.snapshot.eligibleFrames
        guard !eligible.isEmpty else {
            throw ArtboardDirectorError.noEligibleFrames
        }

        let parsed = ArtboardAgUiEnvelopeBuilder.parseRequestedLayout(from: input.userPrompt)
        guard let builtDeck = RealPhotoArtboardEngine.buildOfflineNativeDeck(
            from: input.snapshot,
            minimumPhotoCount: 1,
            toneVariantOverride: parsed.toneVariant,
            coverLayoutOverride: parsed.layout,
            stylePackOverride: parsed.stylePack,
            densityOverride: parsed.density,
            preferVerticalTitleOverride: parsed.preferVerticalTitle ? true : nil,
            assetStore: assetStore
        ) else {
            throw ArtboardDirectorError.noEligibleFrames
        }

        let enforced = ArtboardAgUiEnvelopeBuilder.enforceLockedCoverOnDeck(
            in: builtDeck.deck,
            lockedHeroToken: input.snapshot.userLockedCoverToken,
            eligibleFrames: eligible
        )
        let crossNote = builtDeck.crossSpreadPlacements.isEmpty ? "" : fzL("director.note.cross_spread")
        let verticalNote = parsed.preferVerticalTitle ? fzL("director.note.vertical") : ""
        let wrapped = try ArtboardAgUiEnvelopeBuilder.wrapDeckAsAgUiStream(
            snapshot: input.snapshot,
            deck: enforced.deck,
            coverToken: enforced.coverToken,
            reasoning: "本机离线多页画刊引擎（0 字节外发）：将 \(builtDeck.renderedPhotoCount)/\(min(RealPhotoArtboardEngine.offlineDeckMaxPhotoCount, eligible.count)) 帧编排为 \(builtDeck.deck.pages.count) 页画刊\(crossNote)\(verticalNote)，全本统一 \(builtDeck.unifiedFilmLUT.displayName)。",
            assistantMessage: fzL("director.offline.deck_done", builtDeck.deck.pages.count, crossNote, verticalNote),
            runIdPrefix: "run_offline_deck"
        )
        return ArtboardDirectorRunOutput(
            backend: .offlineSceneBrief,
            runId: wrapped.runId,
            events: wrapped.events,
            sentWireBytes: 0
        )
    }
}

public struct OnDeviceFoundationModelArtboardDeckDirector: ArtboardDeckDirectorProvider {
    public typealias FreeformDeckGenerator = @Sendable (
        _ brief: CollectionSceneBrief,
        _ frames: [SemanticFrame],
        _ userPrompt: String?,
        _ lockedHeroToken: String?
    ) async throws -> OnDeviceFreeformArtboardDeckOutput

    public let backendKind: ArtboardDirectorBackendKind = .onDeviceFoundationModels
    private let freeformDeckGenerator: FreeformDeckGenerator?
    private let fallbackToOfflineWhenUnavailable: Bool
    private let assetStore: LocalAssetStore

    public init(
        assetStore: LocalAssetStore = .shared,
        fallbackToOfflineWhenUnavailable: Bool = true,
        freeformDeckGenerator: FreeformDeckGenerator? = nil
    ) {
        self.assetStore = assetStore
        self.fallbackToOfflineWhenUnavailable = fallbackToOfflineWhenUnavailable
        self.freeformDeckGenerator = freeformDeckGenerator
    }

    public var isAvailable: Bool {
        freeformDeckGenerator != nil
    }

    public func directArtboardDeck(input: ArtboardDirectorInput) async throws -> ArtboardDirectorRunOutput {
        let eligible = input.snapshot.eligibleFrames
        guard !eligible.isEmpty else {
            throw ArtboardDirectorError.noEligibleFrames
        }
        if let freeformDeckGenerator {
            let output = try await freeformDeckGenerator(
                input.sceneBrief,
                eligible,
                input.userPrompt,
                input.snapshot.userLockedCoverToken
            )
            let enforced = ArtboardAgUiEnvelopeBuilder.enforceLockedCoverOnDeck(
                in: output.deck,
                lockedHeroToken: input.snapshot.userLockedCoverToken,
                eligibleFrames: eligible
            )
            let wrapped = try ArtboardAgUiEnvelopeBuilder.wrapDeckAsAgUiStream(
                snapshot: input.snapshot,
                deck: enforced.deck,
                coverToken: enforced.coverToken,
                reasoning: output.reasoningSummary,
                assistantMessage: output.assistantSummary,
                runIdPrefix: "run_ondevice_deck"
            )
            return ArtboardDirectorRunOutput(
                backend: .onDeviceFoundationModels,
                runId: wrapped.runId,
                events: wrapped.events,
                sentWireBytes: 0
            )
        }
        if fallbackToOfflineWhenUnavailable {
            return try await OfflineSceneBriefArtboardDeckDirector(assetStore: assetStore).directArtboardDeck(input: input)
        }
        throw ArtboardDirectorError.onDeviceFoundationModelUnavailable(fzL("director.fm.no_deck_model"))
    }
}

public struct RemoteAgUiArtboardDeckDirector: ArtboardDeckDirectorProvider {
    public let backendKind: ArtboardDirectorBackendKind = .remoteBYOK
    public var isAvailable: Bool { true }
    private let client: AgUiClient

    public init(client: AgUiClient = AgUiClient()) {
        self.client = client
    }

    public func directArtboardDeck(input: ArtboardDirectorInput) async throws -> ArtboardDirectorRunOutput {
        let trimmedBase = input.serverBaseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedBase.isEmpty else {
            throw AgUiClient.ClientError.invalidURL(input.serverBaseURL)
        }

        if let runId = input.existingRunId, !runId.isEmpty,
           let prompt = input.userPrompt?.trimmingCharacters(in: .whitespacesAndNewlines), !prompt.isEmpty
        {
            let res = try await client.sendArtboardDeckRelayoutActionWithMetrics(
                baseURLString: trimmedBase,
                runId: runId,
                threadId: input.snapshot.threadId,
                surfaceId: input.snapshot.surfaceId,
                prompt: prompt,
                userConfirmed: input.outboundPayload.userConfirmedAudit,
                consentGrant: input.consentGrant,
                requireConsentGrant: input.requireConsentGrant
            )
            return ArtboardDirectorRunOutput(
                backend: .remoteBYOK,
                runId: runId,
                events: res.events,
                sentWireBytes: res.sentBytes
            )
        }

        var payload = input.outboundPayload
        if let prompt = input.userPrompt?.trimmingCharacters(in: .whitespacesAndNewlines), !prompt.isEmpty {
            payload.editorialGoal = prompt
        }
        let res = try await client.streamArtboardDeckRun(
            baseURLString: trimmedBase,
            payload: payload,
            consentGrant: input.consentGrant,
            requireConsentGrant: input.requireConsentGrant
        )
        return ArtboardDirectorRunOutput(
            backend: .remoteBYOK,
            runId: res.runId,
            events: res.events,
            sentWireBytes: res.audit.structuredPayloadBytes
        )
    }
}

// MARK: - Unified Artboard Director Router

public struct ArtboardDirectorRouter: Sendable {
    public let offlineDirector: OfflineSceneBriefArtboardDirector
    public let onDeviceDirector: OnDeviceFoundationModelArtboardDirector
    public let remoteDirector: RemoteAgUiArtboardDirector
    public let offlineDeckDirector: OfflineSceneBriefArtboardDeckDirector
    public let onDeviceDeckDirector: OnDeviceFoundationModelArtboardDeckDirector
    public let remoteDeckDirector: RemoteAgUiArtboardDeckDirector

    public init(
        offlineDirector: OfflineSceneBriefArtboardDirector = OfflineSceneBriefArtboardDirector(),
        onDeviceDirector: OnDeviceFoundationModelArtboardDirector = OnDeviceFoundationModelArtboardDirector(fallbackToOfflineWhenUnavailable: true),
        remoteDirector: RemoteAgUiArtboardDirector = RemoteAgUiArtboardDirector(),
        offlineDeckDirector: OfflineSceneBriefArtboardDeckDirector = OfflineSceneBriefArtboardDeckDirector(),
        onDeviceDeckDirector: OnDeviceFoundationModelArtboardDeckDirector = OnDeviceFoundationModelArtboardDeckDirector(fallbackToOfflineWhenUnavailable: true),
        remoteDeckDirector: RemoteAgUiArtboardDeckDirector = RemoteAgUiArtboardDeckDirector()
    ) {
        self.offlineDirector = offlineDirector
        self.onDeviceDirector = onDeviceDirector
        self.remoteDirector = remoteDirector
        self.offlineDeckDirector = offlineDeckDirector
        self.onDeviceDeckDirector = onDeviceDeckDirector
        self.remoteDeckDirector = remoteDeckDirector
    }

    public func selectDirector(preferRemoteBYOK: Bool = false) -> any ArtboardDirectorProvider {
        if preferRemoteBYOK {
            return remoteDirector
        }
        if onDeviceDirector.isAvailable {
            return onDeviceDirector
        }
        return offlineDirector
    }

    public func selectDeckDirector(preferRemoteBYOK: Bool = false) -> any ArtboardDeckDirectorProvider {
        if preferRemoteBYOK {
            return remoteDeckDirector
        }
        if onDeviceDeckDirector.isAvailable {
            return onDeviceDeckDirector
        }
        return offlineDeckDirector
    }
}
