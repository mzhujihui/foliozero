import CoreGraphics
import CoreText
import Foundation
import ImageIO

// MARK: - Top-level Pack & Scene Models (foliozero.artboard-pack/1.0 & foliozero.artboard/1.0)

public struct ArtboardPack: Codable, Sendable, Identifiable, Equatable {
    public let schema: String
    public let scene: ArtboardSceneMeta
    public let assets: [String: ArtboardAssetMeta]
    public let documents: [ArtboardDocument]

    public var id: String { scene.id }

    public init(
        schema: String = "foliozero.artboard-pack/1.0",
        scene: ArtboardSceneMeta,
        assets: [String: ArtboardAssetMeta],
        documents: [ArtboardDocument]
    ) {
        self.schema = schema
        self.scene = scene
        self.assets = assets
        self.documents = documents
    }
}

public struct ArtboardSceneMeta: Codable, Sendable, Equatable {
    public let id: String
    public let title: String
    public let honesty: String?

    public init(id: String, title: String, honesty: String? = nil) {
        self.id = id
        self.title = title
        self.honesty = honesty
    }
}

public enum ArtboardFaceKind: String, Codable, Sendable {
    case human
    case pet
}

public struct ArtboardFaceBox: Codable, Sendable, Equatable {
    /// Normalized [x, y, w, h] in 0...1 top-left coordinate space.
    public let box: [Double]
    public let kind: ArtboardFaceKind
    public let minor: Bool?
    public let note: String?

    public var isMinor: Bool { minor ?? false }

    public var normalizedRect: CGRect {
        guard box.count == 4 else { return .zero }
        return CGRect(x: box[0], y: box[1], width: box[2], height: box[3])
    }

    public init(box: [Double], kind: ArtboardFaceKind, minor: Bool? = nil, note: String? = nil) {
        self.box = box
        self.kind = kind
        self.minor = minor
        self.note = note
    }
}

public struct ArtboardSalientBox: Codable, Sendable, Equatable {
    public let label: String
    public let box: [Double]

    public var normalizedRect: CGRect {
        guard box.count == 4 else { return .zero }
        return CGRect(x: box[0], y: box[1], width: box[2], height: box[3])
    }

    public init(label: String, box: [Double]) {
        self.label = label
        self.box = box
    }
}

public struct ArtboardAssetMeta: Codable, Sendable, Equatable {
    public let file: String
    public let pixelSize: [Int]
    public let originalPixelSize: [Int]?
    public let faces: [ArtboardFaceBox]
    public let salient: [ArtboardSalientBox]
    public let observed: [String]

    public var cgPixelSize: CGSize {
        guard pixelSize.count == 2 else { return CGSize(width: 1, height: 1) }
        return CGSize(width: max(1, pixelSize[0]), height: max(1, pixelSize[1]))
    }

    public var cgOriginalPixelSize: CGSize {
        if let orig = originalPixelSize, orig.count == 2 {
            return CGSize(width: max(1, orig[0]), height: max(1, orig[1]))
        }
        return cgPixelSize
    }

    public init(
        file: String,
        pixelSize: [Int],
        originalPixelSize: [Int]? = nil,
        faces: [ArtboardFaceBox] = [],
        salient: [ArtboardSalientBox] = [],
        observed: [String] = []
    ) {
        self.file = file
        self.pixelSize = pixelSize
        self.originalPixelSize = originalPixelSize
        self.faces = faces
        self.salient = salient
        self.observed = observed
    }
}

// MARK: - ArtboardDocument

public struct ArtboardDocument: Codable, Sendable, Identifiable, Equatable {
    public let schema: String
    public let id: String
    public let direction: ArtboardDirection
    public var canvas: ArtboardCanvas
    public var designSystem: ArtboardDesignSystem
    public var nodes: [ArtboardNode]
    public let post: ArtboardPost?

    public init(
        schema: String = "foliozero.artboard/1.0",
        id: String,
        direction: ArtboardDirection,
        canvas: ArtboardCanvas,
        designSystem: ArtboardDesignSystem,
        nodes: [ArtboardNode],
        post: ArtboardPost? = nil
    ) {
        self.schema = schema
        self.id = id
        self.direction = direction
        self.canvas = canvas
        self.designSystem = designSystem
        self.nodes = nodes
        self.post = post
    }
}

public struct ArtboardDirection: Codable, Sendable, Equatable {
    public let title: String
    public let concept: String
    public let voice: String
    public let why: String
    public let axes: ArtboardDirectionAxes

    public init(title: String, concept: String, voice: String, why: String, axes: ArtboardDirectionAxes) {
        self.title = title
        self.concept = concept
        self.voice = voice
        self.why = why
        self.axes = axes
    }
}

public enum ArtboardDensity: String, Codable, Sendable {
    case airy
    case balanced
    case dense
}

public struct ArtboardDirectionAxes: Codable, Sendable, Equatable {
    public let layout: String
    public let palette: String
    public let type: String
    public let material: String
    public let density: ArtboardDensity
    public let voice: String

    public init(
        layout: String,
        palette: String,
        type: String,
        material: String,
        density: ArtboardDensity,
        voice: String
    ) {
        self.layout = layout
        self.palette = palette
        self.type = type
        self.material = material
        self.density = density
        self.voice = voice
    }
}

public enum ArtboardPublishMode: String, Codable, Sendable {
    case carousel34
    case grid11
    case long
}

public struct ArtboardCanvas: Codable, Sendable, Equatable {
    public let width: Double
    public var height: Double
    public let publishMode: ArtboardPublishMode
    public let background: String
    public let safeInset: Double?

    public var resolvedSafeInset: Double { safeInset ?? 40 }

    public init(
        width: Double = 1200,
        height: Double = 1600,
        publishMode: ArtboardPublishMode = .carousel34,
        background: String,
        safeInset: Double? = nil
    ) {
        self.width = width
        self.height = height
        self.publishMode = publishMode
        self.background = background
        self.safeInset = safeInset
    }
}

public struct ArtboardPost: Codable, Sendable, Equatable {
    public let caption: String
    public let hashtags: [String]?

    public init(caption: String, hashtags: [String]? = nil) {
        self.caption = caption
        self.hashtags = hashtags
    }

    public var formattedSocialCopy: String {
        let base = caption.trimmingCharacters(in: .whitespacesAndNewlines)
        let tags = (hashtags ?? [])
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .map { $0.hasPrefix("#") ? $0 : "#\($0)" }
        guard !tags.isEmpty else { return base }
        return base.isEmpty ? tags.joined(separator: " ") : "\(base)\n\(tags.joined(separator: " "))"
    }
}

// MARK: - Multi-Page Free-Form Zine Deck (`foliozero.artboard-deck/1.0`)

public struct ArtboardDeckPost: Codable, Sendable, Equatable {
    public let title: String?
    public let caption: String
    public let hashtags: [String]?

    public init(title: String? = nil, caption: String, hashtags: [String]? = nil) {
        self.title = title
        self.caption = caption
        self.hashtags = hashtags
    }

    public var formattedSocialCopy: String {
        var lines: [String] = []
        if let t = title?.trimmingCharacters(in: .whitespacesAndNewlines), !t.isEmpty {
            lines.append(t)
        }
        let body = caption.trimmingCharacters(in: .whitespacesAndNewlines)
        if !body.isEmpty && body != lines.first {
            lines.append(body)
        }
        let tags = (hashtags ?? [])
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .map { $0.hasPrefix("#") ? $0 : "#\($0)" }
        if !tags.isEmpty {
            lines.append(tags.joined(separator: " "))
        }
        return lines.joined(separator: "\n")
    }
}

public struct ArtboardDeck: Codable, Sendable, Identifiable, Equatable {
    public let schema: String
    public let id: String
    public var title: String
    public var concept: String
    public var pages: [ArtboardDocument]
    public var post: ArtboardDeckPost?

    public init(
        schema: String = CatalogRegistry.artboardDeckSchemaId,
        id: String,
        title: String,
        concept: String,
        pages: [ArtboardDocument],
        post: ArtboardDeckPost? = nil
    ) {
        self.schema = schema
        self.id = id
        self.title = title
        self.concept = concept
        self.pages = pages
        self.post = post
    }
}

// MARK: - DesignSystem

public struct ArtboardDesignSystem: Codable, Sendable, Equatable {
    public var palette: [String: String]
    public var gradients: [String: ArtboardGradient]?
    public var fonts: [String: ArtboardFontStyle]
    public var symbols: [String: ArtboardNode]?
    public var textures: [ArtboardCanvasTexture]?

    public init(
        palette: [String: String],
        gradients: [String: ArtboardGradient]? = nil,
        fonts: [String: ArtboardFontStyle],
        symbols: [String: ArtboardNode]? = nil,
        textures: [ArtboardCanvasTexture]? = nil
    ) {
        self.palette = palette
        self.gradients = gradients
        self.fonts = fonts
        self.symbols = symbols
        self.textures = textures
    }
}

public struct ArtboardGradient: Codable, Sendable, Equatable {
    public let type: String
    public let x1: Double
    public let y1: Double
    public let x2: Double
    public let y2: Double
    public let stops: [ArtboardGradientStop]

    public init(type: String = "linearGradient", x1: Double, y1: Double, x2: Double, y2: Double, stops: [ArtboardGradientStop]) {
        self.type = type
        self.x1 = x1
        self.y1 = y1
        self.x2 = x2
        self.y2 = y2
        self.stops = stops
    }
}

public struct ArtboardGradientStop: Codable, Sendable, Equatable {
    public let offset: Double
    public let color: String
    public let opacity: Double?

    public init(offset: Double, color: String, opacity: Double? = nil) {
        self.offset = offset
        self.color = color
        self.opacity = opacity
    }
}

public enum ArtboardFontFamily: String, Codable, Sendable, CaseIterable {
    case PingFangSC
    case SongtiSC
    case KaitiSC
    case SmileySans
    case InstrumentSerif
    case JetBrainsMono
    case HelveticaNeue
    case AvenirNext
    case AvenirNextCondensed
    case Georgia
    case Didot
    case Baskerville
    case Futura
    case AmericanTypewriter
    case Copperplate
    case Menlo
    case CourierNew
    case SnellRoundhand
    case Noteworthy
    case MarkerFelt
    case ChalkboardSE
}

public enum ArtboardFontWeight: String, Codable, Sendable, CaseIterable {
    case ultralight
    case thin
    case light
    case regular
    case medium
    case semibold
    case bold
    case heavy
    case black

    public var cssWeight: Int {
        switch self {
        case .ultralight: return 100
        case .thin: return 200
        case .light: return 300
        case .regular: return 400
        case .medium: return 500
        case .semibold: return 600
        case .bold: return 700
        case .heavy: return 800
        case .black: return 900
        }
    }
}

public struct ArtboardFontStyle: Codable, Sendable, Equatable {
    public let family: ArtboardFontFamily
    public let weight: ArtboardFontWeight?
    public let italic: Bool?
    public let size: Double
    public let letterSpacing: Double?
    public let lineHeight: Double?
    public let fill: String?

    public init(
        family: ArtboardFontFamily,
        weight: ArtboardFontWeight? = nil,
        italic: Bool? = nil,
        size: Double,
        letterSpacing: Double? = nil,
        lineHeight: Double? = nil,
        fill: String? = nil
    ) {
        self.family = family
        self.weight = weight
        self.italic = italic
        self.size = size
        self.letterSpacing = letterSpacing
        self.lineHeight = lineHeight
        self.fill = fill
    }
}

public enum ArtboardTextureKind: String, Codable, Sendable, CaseIterable {
    case paperFiber
    case newsprint
    case filmGrain
    case halftone
    case linen
}

public enum ArtboardTextureLayer: String, Codable, Sendable {
    case under
    case over
}

public struct ArtboardTexture: Codable, Sendable, Equatable {
    public let kind: ArtboardTextureKind
    public let intensity: Double
    public let scale: Double?
    public let color: String?
    public let seed: Int?

    public init(kind: ArtboardTextureKind, intensity: Double, scale: Double? = nil, color: String? = nil, seed: Int? = nil) {
        self.kind = kind
        self.intensity = intensity
        self.scale = scale
        self.color = color
        self.seed = seed
    }
}

public struct ArtboardCanvasTexture: Codable, Sendable, Equatable {
    public let kind: ArtboardTextureKind
    public let intensity: Double
    public let scale: Double?
    public let color: String?
    public let seed: Int?
    public let layer: ArtboardTextureLayer

    public var asNodeTexture: ArtboardTexture {
        ArtboardTexture(kind: kind, intensity: intensity, scale: scale, color: color, seed: seed)
    }

    public init(
        kind: ArtboardTextureKind,
        intensity: Double,
        scale: Double? = nil,
        color: String? = nil,
        seed: Int? = nil,
        layer: ArtboardTextureLayer
    ) {
        self.kind = kind
        self.intensity = intensity
        self.scale = scale
        self.color = color
        self.seed = seed
        self.layer = layer
    }
}

// MARK: - Common Node Types & Styling

public enum ArtboardBlendMode: String, Codable, Sendable {
    case normal
    case multiply
    case screen
    case overlay
    case softLight

    public var cgBlendMode: CGBlendMode {
        switch self {
        case .normal: return .normal
        case .multiply: return .multiply
        case .screen: return .screen
        case .overlay: return .overlay
        case .softLight: return .softLight
        }
    }
}

public enum ArtboardPin: String, Codable, Sendable {
    case top
    case center
    case bottom
    case scale
}

public enum ArtboardRole: String, Codable, Sendable {
    case hero
    case support
    case detail
    case headline
    case title
    case body
    case caption
    case label
    case decor
}

public enum ArtboardLineCap: String, Codable, Sendable {
    case butt
    case round
    case square

    public var cgLineCap: CGLineCap {
        switch self {
        case .butt: return .butt
        case .round: return .round
        case .square: return .square
        }
    }
}

public enum ArtboardLineJoin: String, Codable, Sendable {
    case miter
    case round
    case bevel

    public var cgLineJoin: CGLineJoin {
        switch self {
        case .miter: return .miter
        case .round: return .round
        case .bevel: return .bevel
        }
    }
}

public enum ArtboardFillRule: String, Codable, Sendable {
    case nonzero
    case evenodd

    public var cgFillRule: CGPathFillRule {
        switch self {
        case .nonzero: return .winding
        case .evenodd: return .evenOdd
        }
    }
}

public struct ArtboardShadow: Codable, Sendable, Equatable {
    public let dx: Double?
    public let dy: Double
    public let blur: Double
    public let color: String?
    public let opacity: Double?

    public init(dx: Double? = nil, dy: Double, blur: Double, color: String? = nil, opacity: Double? = nil) {
        self.dx = dx
        self.dy = dy
        self.blur = blur
        self.color = color
        self.opacity = opacity
    }
}

// MARK: - 8 Whitelisted Node Types

public struct ArtboardRectNode: Codable, Sendable, Equatable {
    public var type: String = "rect"
    public var id: String?
    public var opacity: Double?
    public var blend: ArtboardBlendMode?
    public var rotate: Double?
    public var pin: ArtboardPin?
    public var role: ArtboardRole?

    public var x: Double
    public var y: Double
    public var w: Double
    public var h: Double
    public var r: Double?

    public var fill: String?
    public var stroke: String?
    public var strokeWidth: Double?
    public var dash: [Double]?
    public var shadow: ArtboardShadow?
    public var texture: ArtboardTexture?

    public init(
        id: String? = nil,
        opacity: Double? = nil,
        blend: ArtboardBlendMode? = nil,
        rotate: Double? = nil,
        pin: ArtboardPin? = nil,
        role: ArtboardRole? = nil,
        x: Double,
        y: Double,
        w: Double,
        h: Double,
        r: Double? = nil,
        fill: String? = nil,
        stroke: String? = nil,
        strokeWidth: Double? = nil,
        dash: [Double]? = nil,
        shadow: ArtboardShadow? = nil,
        texture: ArtboardTexture? = nil
    ) {
        self.id = id
        self.opacity = opacity
        self.blend = blend
        self.rotate = rotate
        self.pin = pin
        self.role = role
        self.x = x
        self.y = y
        self.w = w
        self.h = h
        self.r = r
        self.fill = fill
        self.stroke = stroke
        self.strokeWidth = strokeWidth
        self.dash = dash
        self.shadow = shadow
        self.texture = texture
    }
}

public struct ArtboardEllipseNode: Codable, Sendable, Equatable {
    public var type: String = "ellipse"
    public var id: String?
    public var opacity: Double?
    public var blend: ArtboardBlendMode?
    public var rotate: Double?
    public var pin: ArtboardPin?
    public var role: ArtboardRole?

    public var cx: Double
    public var cy: Double
    public var rx: Double
    public var ry: Double

    public var fill: String?
    public var stroke: String?
    public var strokeWidth: Double?
    public var dash: [Double]?
    public var shadow: ArtboardShadow?

    public init(
        id: String? = nil,
        opacity: Double? = nil,
        blend: ArtboardBlendMode? = nil,
        rotate: Double? = nil,
        pin: ArtboardPin? = nil,
        role: ArtboardRole? = nil,
        cx: Double,
        cy: Double,
        rx: Double,
        ry: Double,
        fill: String? = nil,
        stroke: String? = nil,
        strokeWidth: Double? = nil,
        dash: [Double]? = nil,
        shadow: ArtboardShadow? = nil
    ) {
        self.id = id
        self.opacity = opacity
        self.blend = blend
        self.rotate = rotate
        self.pin = pin
        self.role = role
        self.cx = cx
        self.cy = cy
        self.rx = rx
        self.ry = ry
        self.fill = fill
        self.stroke = stroke
        self.strokeWidth = strokeWidth
        self.dash = dash
        self.shadow = shadow
    }
}

public struct ArtboardLineNode: Codable, Sendable, Equatable {
    public var type: String = "line"
    public var id: String?
    public var opacity: Double?
    public var blend: ArtboardBlendMode?
    public var rotate: Double?
    public var pin: ArtboardPin?
    public var role: ArtboardRole?

    public var x1: Double
    public var y1: Double
    public var x2: Double
    public var y2: Double
    public var stroke: String
    public var strokeWidth: Double?
    public var dash: [Double]?
    public var cap: ArtboardLineCap?

    public init(
        id: String? = nil,
        opacity: Double? = nil,
        blend: ArtboardBlendMode? = nil,
        rotate: Double? = nil,
        pin: ArtboardPin? = nil,
        role: ArtboardRole? = nil,
        x1: Double,
        y1: Double,
        x2: Double,
        y2: Double,
        stroke: String,
        strokeWidth: Double? = nil,
        dash: [Double]? = nil,
        cap: ArtboardLineCap? = nil
    ) {
        self.id = id
        self.opacity = opacity
        self.blend = blend
        self.rotate = rotate
        self.pin = pin
        self.role = role
        self.x1 = x1
        self.y1 = y1
        self.x2 = x2
        self.y2 = y2
        self.stroke = stroke
        self.strokeWidth = strokeWidth
        self.dash = dash
        self.cap = cap
    }
}

public struct ArtboardPathNode: Codable, Sendable, Equatable {
    public var type: String = "path"
    public var id: String?
    public var opacity: Double?
    public var blend: ArtboardBlendMode?
    public var rotate: Double?
    public var pin: ArtboardPin?
    public var role: ArtboardRole?

    public var d: String
    public var fill: String?
    public var stroke: String?
    public var strokeWidth: Double?
    public var dash: [Double]?
    public var shadow: ArtboardShadow?
    public var fillRule: ArtboardFillRule?
    public var cap: ArtboardLineCap?
    public var join: ArtboardLineJoin?
    public var texture: ArtboardTexture?

    public init(
        id: String? = nil,
        opacity: Double? = nil,
        blend: ArtboardBlendMode? = nil,
        rotate: Double? = nil,
        pin: ArtboardPin? = nil,
        role: ArtboardRole? = nil,
        d: String,
        fill: String? = nil,
        stroke: String? = nil,
        strokeWidth: Double? = nil,
        dash: [Double]? = nil,
        shadow: ArtboardShadow? = nil,
        fillRule: ArtboardFillRule? = nil,
        cap: ArtboardLineCap? = nil,
        join: ArtboardLineJoin? = nil,
        texture: ArtboardTexture? = nil
    ) {
        self.id = id
        self.opacity = opacity
        self.blend = blend
        self.rotate = rotate
        self.pin = pin
        self.role = role
        self.d = d
        self.fill = fill
        self.stroke = stroke
        self.strokeWidth = strokeWidth
        self.dash = dash
        self.shadow = shadow
        self.fillRule = fillRule
        self.cap = cap
        self.join = join
        self.texture = texture
    }
}

public enum ArtboardTextAlign: String, Codable, Sendable {
    case start
    case center
    case end
    case justify
}

public enum ArtboardVerticalAlign: String, Codable, Sendable {
    case top
    case middle
    case bottom
}

public enum ArtboardWritingMode: String, Codable, Sendable {
    case horizontalTB = "horizontal-tb"
    case verticalRL = "vertical-rl"
}

public struct ArtboardTextStroke: Codable, Sendable, Equatable {
    public let color: String
    public let width: Double

    public init(color: String, width: Double) {
        self.color = color
        self.width = width
    }
}

public struct ArtboardTextBadge: Codable, Sendable, Equatable {
    public var fill: String
    public var stroke: String?
    public var strokeWidth: Double?
    public var padX: Double?
    public var padY: Double?
    public var radius: Double?

    public init(
        fill: String,
        stroke: String? = nil,
        strokeWidth: Double? = nil,
        padX: Double? = nil,
        padY: Double? = nil,
        radius: Double? = nil
    ) {
        self.fill = fill
        self.stroke = stroke
        self.strokeWidth = strokeWidth
        self.padX = padX
        self.padY = padY
        self.radius = radius
    }
}

public enum ArtboardBindKey: String, Codable, Sendable {
    case exifDate = "exif.date"
    case exifTime = "exif.time"
    case exifWeekday = "exif.weekday"
    case userPlace = "user.place"
    case userTitle = "user.title"
    case peopleCount = "people.count"
}

public struct ArtboardTextBind: Codable, Sendable, Equatable {
    public let key: ArtboardBindKey
    public let format: String?

    public init(key: ArtboardBindKey, format: String? = nil) {
        self.key = key
        self.format = format
    }
}

public struct ArtboardTextNode: Codable, Sendable, Equatable {
    public var type: String = "text"
    public var id: String?
    public var opacity: Double?
    public var blend: ArtboardBlendMode?
    public var rotate: Double?
    public var pin: ArtboardPin?
    public var role: ArtboardRole?

    public var x: Double
    public var y: Double
    public var w: Double
    public var h: Double

    public var text: String
    public var style: String
    public var fill: String?
    public var size: Double?
    public var weight: ArtboardFontWeight?
    public var letterSpacing: Double?
    public var lineHeight: Double?
    public var align: ArtboardTextAlign?
    public var vAlign: ArtboardVerticalAlign?
    public var writingMode: ArtboardWritingMode?
    public var maxLines: Int?
    public var minScale: Double?
    public var stroke: ArtboardTextStroke?
    public var badge: ArtboardTextBadge?
    public var shadow: ArtboardShadow?
    public var bind: ArtboardTextBind?

    public init(
        id: String? = nil,
        opacity: Double? = nil,
        blend: ArtboardBlendMode? = nil,
        rotate: Double? = nil,
        pin: ArtboardPin? = nil,
        role: ArtboardRole? = nil,
        x: Double,
        y: Double,
        w: Double,
        h: Double,
        text: String,
        style: String,
        fill: String? = nil,
        size: Double? = nil,
        weight: ArtboardFontWeight? = nil,
        letterSpacing: Double? = nil,
        lineHeight: Double? = nil,
        align: ArtboardTextAlign? = nil,
        vAlign: ArtboardVerticalAlign? = nil,
        writingMode: ArtboardWritingMode? = nil,
        maxLines: Int? = nil,
        minScale: Double? = nil,
        stroke: ArtboardTextStroke? = nil,
        badge: ArtboardTextBadge? = nil,
        shadow: ArtboardShadow? = nil,
        bind: ArtboardTextBind? = nil
    ) {
        self.id = id
        self.opacity = opacity
        self.blend = blend
        self.rotate = rotate
        self.pin = pin
        self.role = role
        self.x = x
        self.y = y
        self.w = w
        self.h = h
        self.text = text
        self.style = style
        self.fill = fill
        self.size = size
        self.weight = weight
        self.letterSpacing = letterSpacing
        self.lineHeight = lineHeight
        self.align = align
        self.vAlign = vAlign
        self.writingMode = writingMode
        self.maxLines = maxLines
        self.minScale = minScale
        self.stroke = stroke
        self.badge = badge
        self.shadow = shadow
        self.bind = bind
    }
}

public enum ArtboardMaskShape: String, Codable, Sendable {
    case rect
    case roundedRect
    case circle
    case stampNotch
    case polaroid
    case tornEdge
}

public enum ArtboardMaskEdge: String, Codable, Sendable, CaseIterable {
    case top
    case right
    case bottom
    case left
}

public struct ArtboardPhotoMask: Codable, Sendable, Equatable {
    public let shape: ArtboardMaskShape
    public let radius: Double?
    public let notch: Double?
    public let step: Double?
    public let border: Double?
    public let bottom: Double?
    public let frameFill: String?
    public let amplitude: Double?
    public let seed: Int?
    public let edges: [ArtboardMaskEdge]?

    public init(
        shape: ArtboardMaskShape,
        radius: Double? = nil,
        notch: Double? = nil,
        step: Double? = nil,
        border: Double? = nil,
        bottom: Double? = nil,
        frameFill: String? = nil,
        amplitude: Double? = nil,
        seed: Int? = nil,
        edges: [ArtboardMaskEdge]? = nil
    ) {
        self.shape = shape
        self.radius = radius
        self.notch = notch
        self.step = step
        self.border = border
        self.bottom = bottom
        self.frameFill = frameFill
        self.amplitude = amplitude
        self.seed = seed
        self.edges = edges
    }
}

public enum ArtboardCropIntent: String, Codable, Sendable {
    case keepAllFaces
    case salientCenter
    case fill
    /// Preserves 100% of the source photo inside the slot via clean aspect-fit paper margins (zero subject cropping).
    case fitWhole
}

public struct ArtboardFocusPoint: Codable, Sendable, Equatable {
    public let x: Double
    public let y: Double

    public init(x: Double, y: Double) {
        self.x = x
        self.y = y
    }
}

public enum ArtboardFilmLUT: String, Codable, Sendable, CaseIterable {
    case fujiClassicNeg = "fuji_classic_neg"
    case daylightPorcelain = "daylight_porcelain"
    case kodakPortra400 = "kodak_portra_400"
    case cinema2383TealAmber = "cinema_2383_teal_amber"
    case kinfolkAiryMist = "kinfolk_airy_mist"
    case ilfordHP5Darkroom = "ilford_hp5_darkroom"
    // Legacy aliases preserved for 100% backward compatibility with persisted drafts & protocol specs
    case portraWarm = "portra_warm"
    case fujiClean = "fuji_clean"
    case kodakCinema = "kodak_cinema"

    /// Canonical 6 flagship film stocks exposed in modern UI & Style Packs.
    public static let flagshipStocks: [ArtboardFilmLUT] = [
        .fujiClassicNeg,
        .daylightPorcelain,
        .kodakPortra400,
        .cinema2383TealAmber,
        .kinfolkAiryMist,
        .ilfordHP5Darkroom,
    ]

    /// Maps legacy enum aliases onto their canonical flagship stock for clean display & persistence parity.
    public var canonicalFlagshipStock: ArtboardFilmLUT {
        switch self {
        case .fujiClassicNeg, .fujiClean: return .fujiClassicNeg
        case .daylightPorcelain: return .daylightPorcelain
        case .kodakPortra400, .portraWarm: return .kodakPortra400
        case .cinema2383TealAmber, .kodakCinema: return .cinema2383TealAmber
        case .kinfolkAiryMist: return .kinfolkAiryMist
        case .ilfordHP5Darkroom: return .ilfordHP5Darkroom
        }
    }

    /// Maps legacy enum aliases smoothly onto the newly baked high-character 33^3 Display P3 LUT files.
    public var resolvedCubeFileName: String {
        switch self {
        case .fujiClassicNeg, .fujiClean: return "fuji_classic_neg"
        case .daylightPorcelain: return "daylight_porcelain"
        case .kodakPortra400, .portraWarm: return "kodak_portra_400"
        case .cinema2383TealAmber, .kodakCinema: return "cinema_2383_teal_amber"
        case .kinfolkAiryMist: return "kinfolk_airy_mist"
        case .ilfordHP5Darkroom: return "ilford_hp5_darkroom"
        }
    }

    public var displayName: String {
        switch self {
        case .fujiClassicNeg, .fujiClean: return "零印 01 · 清负"
        case .daylightPorcelain: return "零印 06 · 日光"
        case .kodakPortra400, .portraWarm: return "零印 02 · 暖肤"
        case .cinema2383TealAmber, .kodakCinema: return "零印 03 · 银盐"
        case .kinfolkAiryMist: return "零印 04 · 雾白"
        case .ilfordHP5Darkroom: return "零印 05 · 黑白"
        }
    }

    public var folioRecipeCode: String {
        switch self {
        case .fujiClassicNeg, .fujiClean: return "FZ-01"
        case .kodakPortra400, .portraWarm: return "FZ-02"
        case .cinema2383TealAmber, .kodakCinema: return "FZ-03"
        case .kinfolkAiryMist: return "FZ-04"
        case .ilfordHP5Darkroom: return "FZ-05"
        case .daylightPorcelain: return "FZ-06"
        }
    }

    public var isMonochromeFilm: Bool {
        self == .ilfordHP5Darkroom
    }
}

public struct ArtboardPhotoGrade: Codable, Sendable, Equatable {
    public let exposure: Double?
    public let temperature: Double?
    public let tint: Double?
    public let saturation: Double?
    public let contrast: Double?
    public let fade: Double?
    public let lut: ArtboardFilmLUT?
    public let lutIntensity: Double?
    /// External film strength multiplier (0.0...1.0, default 1.0) wired for darkroom dial tuning.
    public let lutStrengthScale: Double?
    /// Pre-LUT optical Pro-Mist highlight bloom (0...1) that washes out harsh smartphone digital sharpening.
    public let proMistBloom: Double?
    public let agxRollOff: Double?
    /// Pre-LUT dynamic shadow recovery (0...1) for backlit faces & crushed night shadows.
    public let shadowLift: Double?
    /// Pre-LUT highlight protection (0...1) to preserve bright sky / specular detail.
    public let highlightProtect: Double?
    /// Post-LUT film halation warm red-orange highlight bloom (0...1).
    public let halation: Double?
    /// Highlight extraction threshold for halation (default 0.78; lowered to 0.72 for cinema darkroom packs).
    public let halationThreshold: Double?
    /// Post-LUT restrained optical lens vignette (0...1, typical 0.08...0.12).
    public let vignette: Double?
    /// Post-LUT luminance-weighted silver halide film grain applied to photo pixels (0...1).
    public let grain: Double?
    /// Optional atmospheric full-bleed blur plate radius (e.g. 68px) for diffused color-bleed backdrops.
    public let atmosphericBlurRadius: Double?
    /// Phase 2A: On-device Vision subject local relight strength (0...1).
    /// Applies +0.12 EV highlight-safe lift to subject and -0.14 EV / -10% desaturation to background via wide-feathered mask,
    /// strictly gated by balanced subject coverage & `haloRisk <= 0.45`.
    public let subjectRelight: Double?
    /// Preferred foreground segmentation mode for subject relight (`.person` or `.subject`).
    public let subjectRelightMode: ArtboardMatteMode?
    /// Phase 2A: Authentic 35mm overscan film gate black border & subtle amber edge mark intensity (0...1; darkroom packs only).
    public let filmGate: Double?
    /// Phase 2A: Organic procedural corner warm-amber light leak intensity (0...1; CIScreenBlendMode, avoids face quadrants).
    public let cornerLightLeak: Double?
    /// Deterministic photo-hash seed choosing a face-safe corner for `cornerLightLeak` & `filmGate` organic edges.
    public let cornerLightLeakSeed: Int?
    /// Phase 2A: Authentic EXIF-only quartz date imprint (e.g. `’26  5 14`). MUST be `nil` when photo has no reliable EXIF date or user turns it off.
    public let quartzDateText: String?

    public init(
        exposure: Double? = nil,
        temperature: Double? = nil,
        tint: Double? = nil,
        saturation: Double? = nil,
        contrast: Double? = nil,
        fade: Double? = nil,
        lut: ArtboardFilmLUT? = nil,
        lutIntensity: Double? = nil,
        lutStrengthScale: Double? = nil,
        proMistBloom: Double? = nil,
        agxRollOff: Double? = nil,
        shadowLift: Double? = nil,
        highlightProtect: Double? = nil,
        halation: Double? = nil,
        halationThreshold: Double? = nil,
        vignette: Double? = nil,
        grain: Double? = nil,
        atmosphericBlurRadius: Double? = nil,
        subjectRelight: Double? = nil,
        subjectRelightMode: ArtboardMatteMode? = nil,
        filmGate: Double? = nil,
        cornerLightLeak: Double? = nil,
        cornerLightLeakSeed: Int? = nil,
        quartzDateText: String? = nil
    ) {
        self.exposure = exposure
        self.temperature = temperature
        self.tint = tint
        self.saturation = saturation
        self.contrast = contrast
        self.fade = fade
        self.lut = lut
        self.lutIntensity = lutIntensity
        self.lutStrengthScale = lutStrengthScale
        self.proMistBloom = proMistBloom
        self.agxRollOff = agxRollOff
        self.shadowLift = shadowLift
        self.highlightProtect = highlightProtect
        self.halation = halation
        self.halationThreshold = halationThreshold
        self.vignette = vignette
        self.grain = grain
        self.atmosphericBlurRadius = atmosphericBlurRadius
        self.subjectRelight = subjectRelight
        self.subjectRelightMode = subjectRelightMode
        self.filmGate = filmGate
        self.cornerLightLeak = cornerLightLeak
        self.cornerLightLeakSeed = cornerLightLeakSeed
        self.quartzDateText = quartzDateText
    }
}

public enum ArtboardMatteMode: String, Codable, Sendable {
    case none
    case person
    case subject
}

public struct ArtboardPhotoNode: Codable, Sendable, Equatable {
    public var type: String = "photo"
    public var id: String?
    public var role: ArtboardRole?
    public var rotate: Double?
    public var pin: ArtboardPin?

    public var x: Double
    public var y: Double
    public var w: Double
    public var h: Double

    public var asset: String
    public var mask: ArtboardPhotoMask?
    public var cropIntent: ArtboardCropIntent
    public var focus: ArtboardFocusPoint?
    public var zoom: Double?
    public var grade: ArtboardPhotoGrade?
    public var matte: ArtboardMatteMode?
    public var stroke: String?
    public var strokeWidth: Double?
    public var shadow: ArtboardShadow?

    public init(
        id: String? = nil,
        role: ArtboardRole? = nil,
        rotate: Double? = nil,
        pin: ArtboardPin? = nil,
        x: Double,
        y: Double,
        w: Double,
        h: Double,
        asset: String,
        mask: ArtboardPhotoMask? = nil,
        cropIntent: ArtboardCropIntent,
        focus: ArtboardFocusPoint? = nil,
        zoom: Double? = nil,
        grade: ArtboardPhotoGrade? = nil,
        matte: ArtboardMatteMode? = nil,
        stroke: String? = nil,
        strokeWidth: Double? = nil,
        shadow: ArtboardShadow? = nil
    ) {
        self.id = id
        self.role = role
        self.rotate = rotate
        self.pin = pin
        self.x = x
        self.y = y
        self.w = w
        self.h = h
        self.asset = asset
        self.mask = mask
        self.cropIntent = cropIntent
        self.focus = focus
        self.zoom = zoom
        self.grade = grade
        self.matte = matte
        self.stroke = stroke
        self.strokeWidth = strokeWidth
        self.shadow = shadow
    }
}

public struct ArtboardGroupNode: Codable, Sendable, Equatable {
    public var type: String = "group"
    public var id: String?
    public var opacity: Double?
    public var blend: ArtboardBlendMode?
    public var rotate: Double?
    public var pin: ArtboardPin?
    public var role: ArtboardRole?

    public var x: Double?
    public var y: Double?
    public var scale: Double?
    public var shadow: ArtboardShadow?
    public var clip: String?
    public var children: [ArtboardNode]

    public init(
        id: String? = nil,
        opacity: Double? = nil,
        blend: ArtboardBlendMode? = nil,
        rotate: Double? = nil,
        pin: ArtboardPin? = nil,
        role: ArtboardRole? = nil,
        x: Double? = nil,
        y: Double? = nil,
        scale: Double? = nil,
        shadow: ArtboardShadow? = nil,
        clip: String? = nil,
        children: [ArtboardNode]
    ) {
        self.id = id
        self.opacity = opacity
        self.blend = blend
        self.rotate = rotate
        self.pin = pin
        self.role = role
        self.x = x
        self.y = y
        self.scale = scale
        self.shadow = shadow
        self.clip = clip
        self.children = children
    }
}

public struct ArtboardUseNode: Codable, Sendable, Equatable {
    public var type: String = "use"
    public var id: String?
    public var opacity: Double?
    public var blend: ArtboardBlendMode?
    public var rotate: Double?
    public var pin: ArtboardPin?
    public var role: ArtboardRole?

    public var symbol: String
    public var x: Double
    public var y: Double
    public var scale: Double?
    public var color: String?

    public init(
        id: String? = nil,
        opacity: Double? = nil,
        blend: ArtboardBlendMode? = nil,
        rotate: Double? = nil,
        pin: ArtboardPin? = nil,
        role: ArtboardRole? = nil,
        symbol: String,
        x: Double,
        y: Double,
        scale: Double? = nil,
        color: String? = nil
    ) {
        self.id = id
        self.opacity = opacity
        self.blend = blend
        self.rotate = rotate
        self.pin = pin
        self.role = role
        self.symbol = symbol
        self.x = x
        self.y = y
        self.scale = scale
        self.color = color
    }
}

public enum ArtboardNode: Codable, Sendable, Equatable {
    case rect(ArtboardRectNode)
    case ellipse(ArtboardEllipseNode)
    case line(ArtboardLineNode)
    case path(ArtboardPathNode)
    case text(ArtboardTextNode)
    case photo(ArtboardPhotoNode)
    case group(ArtboardGroupNode)
    case use(ArtboardUseNode)

    private enum DiscriminatorKey: String, CodingKey {
        case type
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: DiscriminatorKey.self)
        let type = try container.decode(String.self, forKey: .type)
        switch type {
        case "rect":
            self = .rect(try ArtboardRectNode(from: decoder))
        case "ellipse":
            self = .ellipse(try ArtboardEllipseNode(from: decoder))
        case "line":
            self = .line(try ArtboardLineNode(from: decoder))
        case "path":
            self = .path(try ArtboardPathNode(from: decoder))
        case "text":
            self = .text(try ArtboardTextNode(from: decoder))
        case "photo":
            self = .photo(try ArtboardPhotoNode(from: decoder))
        case "group":
            self = .group(try ArtboardGroupNode(from: decoder))
        case "use":
            self = .use(try ArtboardUseNode(from: decoder))
        default:
            throw DecodingError.dataCorruptedError(
                forKey: .type,
                in: container,
                debugDescription: "Unknown ArtboardNode type '\(type)'"
            )
        }
    }

    public func encode(to encoder: Encoder) throws {
        switch self {
        case .rect(let n): try n.encode(to: encoder)
        case .ellipse(let n): try n.encode(to: encoder)
        case .line(let n): try n.encode(to: encoder)
        case .path(let n): try n.encode(to: encoder)
        case .text(let n): try n.encode(to: encoder)
        case .photo(let n): try n.encode(to: encoder)
        case .group(let n): try n.encode(to: encoder)
        case .use(let n): try n.encode(to: encoder)
        }
    }

    public var id: String? {
        switch self {
        case .rect(let n): return n.id
        case .ellipse(let n): return n.id
        case .line(let n): return n.id
        case .path(let n): return n.id
        case .text(let n): return n.id
        case .photo(let n): return n.id
        case .group(let n): return n.id
        case .use(let n): return n.id
        }
    }

    public var opacity: Double {
        switch self {
        case .rect(let n): return n.opacity ?? 1
        case .ellipse(let n): return n.opacity ?? 1
        case .line(let n): return n.opacity ?? 1
        case .path(let n): return n.opacity ?? 1
        case .text(let n): return n.opacity ?? 1
        case .photo: return 1
        case .group(let n): return n.opacity ?? 1
        case .use(let n): return n.opacity ?? 1
        }
    }

    public var blend: ArtboardBlendMode {
        switch self {
        case .rect(let n): return n.blend ?? .normal
        case .ellipse(let n): return n.blend ?? .normal
        case .line(let n): return n.blend ?? .normal
        case .path(let n): return n.blend ?? .normal
        case .text(let n): return n.blend ?? .normal
        case .photo: return .normal
        case .group(let n): return n.blend ?? .normal
        case .use(let n): return n.blend ?? .normal
        }
    }

    public var rotate: Double {
        switch self {
        case .rect(let n): return n.rotate ?? 0
        case .ellipse(let n): return n.rotate ?? 0
        case .line(let n): return n.rotate ?? 0
        case .path(let n): return n.rotate ?? 0
        case .text(let n): return n.rotate ?? 0
        case .photo(let n): return n.rotate ?? 0
        case .group(let n): return n.rotate ?? 0
        case .use(let n): return n.rotate ?? 0
        }
    }

    public var role: ArtboardRole? {
        switch self {
        case .rect(let n): return n.role
        case .ellipse(let n): return n.role
        case .line(let n): return n.role
        case .path(let n): return n.role
        case .text(let n): return n.role
        case .photo(let n): return n.role
        case .group(let n): return n.role
        case .use(let n): return n.role
        }
    }

    public var nodeTypeName: String {
        switch self {
        case .rect: return "rect"
        case .ellipse: return "ellipse"
        case .line: return "line"
        case .path: return "path"
        case .text: return "text"
        case .photo: return "photo"
        case .group: return "group"
        case .use: return "use"
        }
    }
}

// MARK: - Device Bind Context (Honest Device Facts)

public struct ArtboardBindContext: Sendable, Equatable {
    public var exifDate: Date?
    public var userPlace: String?
    public var userTitle: String?
    public var peopleCount: Int?

    public init(
        exifDate: Date? = nil,
        userPlace: String? = nil,
        userTitle: String? = nil,
        peopleCount: Int? = nil
    ) {
        self.exifDate = exifDate
        self.userPlace = userPlace
        self.userTitle = userTitle
        self.peopleCount = peopleCount
    }

    public static let empty = ArtboardBindContext()

    public func resolveText(for node: ArtboardTextNode) -> String {
        guard let bind = node.bind else { return node.text }
        switch bind.key {
        case .exifDate:
            guard let date = exifDate else { return node.text }
            let fmt = DateFormatter()
            fmt.locale = Locale(identifier: "zh_Hans_CN")
            fmt.dateFormat = bind.format ?? "yyyy.MM.dd"
            return fmt.string(from: date)
        case .exifTime:
            guard let date = exifDate else { return node.text }
            let fmt = DateFormatter()
            fmt.locale = Locale(identifier: "zh_Hans_CN")
            fmt.dateFormat = bind.format ?? "HH:mm"
            return fmt.string(from: date)
        case .exifWeekday:
            guard let date = exifDate else { return node.text }
            let fmt = DateFormatter()
            fmt.locale = Locale(identifier: "zh_Hans_CN")
            fmt.dateFormat = bind.format ?? "EEEE"
            return fmt.string(from: date)
        case .userPlace:
            guard let place = userPlace?.trimmingCharacters(in: .whitespacesAndNewlines), !place.isEmpty else {
                return node.text
            }
            return place
        case .userTitle:
            guard let title = userTitle?.trimmingCharacters(in: .whitespacesAndNewlines), !title.isEmpty else {
                return node.text
            }
            return title
        case .peopleCount:
            guard let count = peopleCount, count > 0 else { return node.text }
            return "\(count)人"
        }
    }
}

// MARK: - Display P3 Color & OKLCH Math

public struct ArtboardColor: Sendable, Equatable {
    public enum Space: Sendable, Equatable {
        case srgb
        case displayP3
    }

    public let space: Space
    public let r: Double
    public let g: Double
    public let b: Double
    public let a: Double

    public static let black = ArtboardColor(space: .displayP3, r: 0, g: 0, b: 0, a: 1)
    public static let white = ArtboardColor(space: .displayP3, r: 1, g: 1, b: 1, a: 1)
    public static let clear = ArtboardColor(space: .displayP3, r: 0, g: 0, b: 0, a: 0)

    public init(space: Space, r: Double, g: Double, b: Double, a: Double = 1.0) {
        self.space = space
        self.r = r
        self.g = g
        self.b = b
        self.a = a
    }

    public func withAlpha(_ alpha: Double) -> ArtboardColor {
        ArtboardColor(space: space, r: r, g: g, b: b, a: max(0, min(1, alpha)))
    }

    public static func parse(_ literal: String) -> ArtboardColor? {
        let s = literal.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.hasPrefix("#") {
            let hex = String(s.dropFirst())
            guard hex.count == 6 || hex.count == 8 else { return nil }
            var val: UInt64 = 0
            guard Scanner(string: hex).scanHexInt64(&val) else { return nil }
            if hex.count == 6 {
                let r = Double((val & 0xFF0000) >> 16) / 255.0
                let g = Double((val & 0x00FF00) >> 8) / 255.0
                let b = Double(val & 0x0000FF) / 255.0
                return ArtboardColor(space: .srgb, r: r, g: g, b: b, a: 1.0)
            } else {
                let r = Double((val & 0xFF000000) >> 24) / 255.0
                let g = Double((val & 0x00FF0000) >> 16) / 255.0
                let b = Double((val & 0x0000FF00) >> 8) / 255.0
                let a = Double(val & 0x000000FF) / 255.0
                return ArtboardColor(space: .srgb, r: r, g: g, b: b, a: a)
            }
        }
        if s.hasPrefix("color(display-p3 ") && s.hasSuffix(")") {
            let inner = s.dropFirst("color(display-p3 ".count).dropLast()
            let slashParts = inner.split(separator: "/")
            let rgbTokens = slashParts[0].split(whereSeparator: \.isWhitespace)
            guard rgbTokens.count == 3,
                  let r = Double(rgbTokens[0]),
                  let g = Double(rgbTokens[1]),
                  let b = Double(rgbTokens[2])
            else { return nil }
            var a = 1.0
            if slashParts.count == 2 {
                let aStr = slashParts[1].trimmingCharacters(in: .whitespaces)
                guard let parsedA = Double(aStr) else { return nil }
                a = parsedA
            } else if slashParts.count > 2 {
                return nil
            }
            return ArtboardColor(space: .displayP3, r: r, g: g, b: b, a: a)
        }
        return nil
    }

    public var cssString: String {
        switch space {
        case .displayP3:
            if a < 0.999 {
                return String(format: "color(display-p3 %.3f %.3f %.3f / %.3f)", r, g, b, a)
            }
            return String(format: "color(display-p3 %.3f %.3f %.3f)", r, g, b)
        case .srgb:
            let ri = Int((max(0, min(1, r)) * 255).rounded())
            let gi = Int((max(0, min(1, g)) * 255).rounded())
            let bi = Int((max(0, min(1, b)) * 255).rounded())
            if a < 0.999 {
                let ai = Int((max(0, min(1, a)) * 255).rounded())
                return String(format: "#%02X%02X%02X%02X", ri, gi, bi, ai)
            }
            return String(format: "#%02X%02X%02X", ri, gi, bi)
        }
    }

    public var cgColor: CGColor {
        switch space {
        case .displayP3:
            let cs = CGColorSpace(name: CGColorSpace.displayP3) ?? CGColorSpaceCreateDeviceRGB()
            return CGColor(colorSpace: cs, components: [CGFloat(r), CGFloat(g), CGFloat(b), CGFloat(a)])
                ?? CGColor(red: CGFloat(r), green: CGFloat(g), blue: CGFloat(b), alpha: CGFloat(a))
        case .srgb:
            let srgbCS = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
            let raw = CGColor(colorSpace: srgbCS, components: [CGFloat(r), CGFloat(g), CGFloat(b), CGFloat(a)])
                ?? CGColor(red: CGFloat(r), green: CGFloat(g), blue: CGFloat(b), alpha: CGFloat(a))
            if let p3 = CGColorSpace(name: CGColorSpace.displayP3),
               let converted = raw.converted(to: p3, intent: .defaultIntent, options: nil)
            {
                return converted
            }
            return raw
        }
    }

    // MARK: - Linear sRGB / WCAG Luminance / OKLCH

    private static func linearize(_ c: Double) -> Double {
        c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
    }

    private static func unlinearize(_ c: Double) -> Double {
        let clamped = max(0.0, min(1.0, c))
        return clamped <= 0.0031308 ? 12.92 * clamped : 1.055 * pow(clamped, 1.0 / 2.4) - 0.055
    }

    public func toLinearSRGB() -> (Double, Double, Double) {
        var lr = Self.linearize(r)
        var lg = Self.linearize(g)
        var lb = Self.linearize(b)
        if space == .displayP3 {
            let nr = 1.2249 * lr - 0.2247 * lg
            let ng = -0.0420 * lr + 1.0419 * lg
            let nb = -0.0197 * lr - 0.0786 * lg + 1.0979 * lb
            lr = nr; lg = ng; lb = nb
        }
        return (lr, lg, lb)
    }

    public var relativeLuminance: Double {
        let (lr, lg, lb) = toLinearSRGB()
        return max(0.0, 0.2126 * lr + 0.7152 * lg + 0.0722 * lb)
    }

    public static func contrastRatio(_ l1: Double, _ l2: Double) -> Double {
        let hi = max(l1, l2)
        let lo = min(l1, l2)
        return (hi + 0.05) / (lo + 0.05)
    }

    public static func linearSRGBToOKLab(_ r: Double, _ g: Double, _ b: Double) -> (L: Double, a: Double, b: Double) {
        let lRaw = 0.4122214708 * r + 0.5363325363 * g + 0.0514459929 * b
        let mRaw = 0.2119034982 * r + 0.6806995451 * g + 0.1073969566 * b
        let sRaw = 0.0883024619 * r + 0.2817188376 * g + 0.6299787005 * b
        let l = copysign(pow(abs(lRaw), 1.0 / 3.0), lRaw)
        let m = copysign(pow(abs(mRaw), 1.0 / 3.0), mRaw)
        let s = copysign(pow(abs(sRaw), 1.0 / 3.0), sRaw)
        return (
            0.2104542553 * l + 0.7936177850 * m - 0.0040720468 * s,
            1.9779984951 * l - 2.4285922050 * m + 0.4505937099 * s,
            0.0259040371 * l + 0.7827717662 * m - 0.8086757660 * s
        )
    }

    public static func oklabToLinearSRGB(L: Double, a: Double, b: Double) -> (Double, Double, Double) {
        let l = pow(L + 0.3963377774 * a + 0.2158037573 * b, 3.0)
        let m = pow(L - 0.1055613458 * a - 0.0638541728 * b, 3.0)
        let s = pow(L - 0.0894841775 * a - 1.2914855480 * b, 3.0)
        return (
            4.0767416621 * l - 3.3077115913 * m + 0.2309699292 * s,
            -1.2684380046 * l + 2.6097574011 * m - 0.3413193965 * s,
            -0.0041960863 * l - 0.7034186147 * m + 1.7076147010 * s
        )
    }

    /// R4 OKLCH lightness-preserving adjustment: holds hue constant, minimally moves lightness until
    /// WCAG contrast >= targetRatio, reducing chroma if needed to remain inside Display P3 gamut.
    public func adjustedForContrast(
        against bgLuminance: Double,
        targetRatio: Double,
        allowedDirections: [Double] = [-1.0, 1.0]
    ) -> (deltaL: Double, color: ArtboardColor)? {
        let (lr, lg, lb) = toLinearSRGB()
        let lab = Self.linearSRGBToOKLab(lr, lg, lb)
        let C = hypot(lab.a, lab.b)
        let H = atan2(lab.b, lab.a)

        var best: (Double, ArtboardColor)?
        for dir in allowedDirections {
            var lo = 0.0
            var hi = 1.0
            var lastP3: (Double, Double, Double) = (0, 0, 0)
            var lastLum = 0.0

            for _ in 0..<30 {
                let mid = (lo + hi) * 0.5
                let L2 = min(1.0, max(0.0, lab.L + dir * mid))
                var c2 = C
                var rgb = (0.0, 0.0, 0.0)
                var p3 = (0.0, 0.0, 0.0)
                for _ in 0..<20 {
                    rgb = Self.oklabToLinearSRGB(L: L2, a: c2 * cos(H), b: c2 * sin(H))
                    p3 = (
                        0.8225 * rgb.0 + 0.1774 * rgb.1,
                        0.0332 * rgb.0 + 0.9669 * rgb.1,
                        0.0171 * rgb.0 + 0.0724 * rgb.1 + 0.9108 * rgb.2
                    )
                    if p3.0 >= -1e-4 && p3.0 <= 1.0001 &&
                        p3.1 >= -1e-4 && p3.1 <= 1.0001 &&
                        p3.2 >= -1e-4 && p3.2 <= 1.0001
                    {
                        break
                    }
                    c2 *= 0.9
                }
                let lum = max(0.0, 0.2126 * rgb.0 + 0.7152 * rgb.1 + 0.0722 * rgb.2)
                lastP3 = p3
                lastLum = lum
                if Self.contrastRatio(lum, bgLuminance) >= targetRatio {
                    hi = mid
                } else {
                    lo = mid
                }
            }

            // Recompute exact color at hi
            let Lfinal = min(1.0, max(0.0, lab.L + dir * hi))
            var cFinal = C
            var rgbFinal = (0.0, 0.0, 0.0)
            var p3Final = lastP3
            for _ in 0..<20 {
                rgbFinal = Self.oklabToLinearSRGB(L: Lfinal, a: cFinal * cos(H), b: cFinal * sin(H))
                p3Final = (
                    0.8225 * rgbFinal.0 + 0.1774 * rgbFinal.1,
                    0.0332 * rgbFinal.0 + 0.9669 * rgbFinal.1,
                    0.0171 * rgbFinal.0 + 0.0724 * rgbFinal.1 + 0.9108 * rgbFinal.2
                )
                if p3Final.0 >= -1e-4 && p3Final.0 <= 1.0001 &&
                    p3Final.1 >= -1e-4 && p3Final.1 <= 1.0001 &&
                    p3Final.2 >= -1e-4 && p3Final.2 <= 1.0001
                {
                    break
                }
                cFinal *= 0.9
            }
            let finalLum = max(0.0, 0.2126 * rgbFinal.0 + 0.7152 * rgbFinal.1 + 0.0722 * rgbFinal.2)
            if Self.contrastRatio(finalLum, bgLuminance) >= targetRatio - 0.02 || lastLum >= 0 && hi < 1.0 {
                if Self.contrastRatio(finalLum, bgLuminance) >= targetRatio - 0.02 {
                    let outColor = ArtboardColor(
                        space: .displayP3,
                        r: Self.unlinearize(p3Final.0),
                        g: Self.unlinearize(p3Final.1),
                        b: Self.unlinearize(p3Final.2),
                        a: self.a
                    )
                    if best == nil || hi < best!.0 {
                        best = (hi, outColor)
                    }
                }
            }
        }
        return best
    }
}

public enum ArtboardResolvedPaint: Sendable, Equatable {
    case none
    case solid(ArtboardColor)
    case gradient(ArtboardGradient)
}

public extension ArtboardDesignSystem {
    func resolvePaint(_ token: String?, currentColor: String? = nil) -> ArtboardResolvedPaint {
        guard var key = token, !key.isEmpty, key != "none" else {
            return .none
        }
        if key == "currentColor" {
            key = currentColor ?? "ink"
        }
        if let grad = gradients?[key] {
            return .gradient(grad)
        }
        if let palHex = palette[key], let col = ArtboardColor.parse(palHex) {
            return .solid(col)
        }
        if let col = ArtboardColor.parse(key) {
            return .solid(col)
        }
        return .none
    }

    func resolveSolidColor(_ token: String?, currentColor: String? = nil, fallback: ArtboardColor = .black) -> ArtboardColor {
        switch resolvePaint(token, currentColor: currentColor) {
        case .solid(let c):
            return c
        case .gradient(let g):
            if let first = g.stops.first {
                return resolveSolidColor(first.color, currentColor: currentColor, fallback: fallback)
            }
            return fallback
        case .none:
            return fallback
        }
    }
}

// MARK: - Font Whitelist & Core Text Resolution

public struct ArtboardResolvedTextStyle: Sendable, Equatable {
    public var family: ArtboardFontFamily
    public var weight: ArtboardFontWeight
    public var italic: Bool
    public var size: Double
    public var letterSpacing: Double
    public var lineHeight: Double
    public var fill: String

    public init(
        family: ArtboardFontFamily,
        weight: ArtboardFontWeight,
        italic: Bool,
        size: Double,
        letterSpacing: Double,
        lineHeight: Double,
        fill: String
    ) {
        self.family = family
        self.weight = weight
        self.italic = italic
        self.size = size
        self.letterSpacing = letterSpacing
        self.lineHeight = lineHeight
        self.fill = fill
    }
}

public extension ArtboardDocument {
    func resolveTextStyle(for node: ArtboardTextNode) -> ArtboardResolvedTextStyle {
        let base = designSystem.fonts[node.style]
        return ArtboardResolvedTextStyle(
            family: base?.family ?? .PingFangSC,
            weight: node.weight ?? base?.weight ?? .regular,
            italic: base?.italic ?? false,
            size: node.size ?? base?.size ?? 28,
            letterSpacing: node.letterSpacing ?? base?.letterSpacing ?? 0,
            lineHeight: node.lineHeight ?? base?.lineHeight ?? 1.25,
            fill: node.fill ?? base?.fill ?? "ink"
        )
    }
}

public enum ArtboardFontRegistry {
    public struct FamilySpec: Sendable {
        public let cjkCascade: ArtboardFontFamily?
        public let weights: [ArtboardFontWeight: String]
        public let italicWeights: [ArtboardFontWeight: String]
    }

    public static let specs: [ArtboardFontFamily: FamilySpec] = [
        .PingFangSC: FamilySpec(
            cjkCascade: nil,
            weights: [
                .ultralight: "PingFangSC-Ultralight",
                .thin: "PingFangSC-Thin",
                .light: "PingFangSC-Light",
                .regular: "PingFangSC-Regular",
                .medium: "PingFangSC-Medium",
                .semibold: "PingFangSC-Semibold",
            ],
            italicWeights: [:]
        ),
        .SongtiSC: FamilySpec(
            cjkCascade: nil,
            weights: [
                .light: "STSongti-SC-Light",
                .regular: "STSongti-SC-Regular",
                .medium: "STSongti-SC-Regular",
                .semibold: "STSongti-SC-Bold",
                .bold: "STSongti-SC-Bold",
                .black: "SourceHanSerifSC-Heavy",
            ],
            italicWeights: [:]
        ),
        .KaitiSC: FamilySpec(
            cjkCascade: nil,
            weights: [
                .regular: "STKaiti-SC-Regular",
                .bold: "STKaiti-SC-Bold",
                .black: "STKaiti-SC-Black",
            ],
            italicWeights: [:]
        ),
        .SmileySans: FamilySpec(
            cjkCascade: .PingFangSC,
            weights: [
                .regular: "SmileySans-Oblique",
                .bold: "SmileySans-Oblique",
            ],
            italicWeights: [
                .regular: "SmileySans-Oblique",
                .bold: "SmileySans-Oblique",
            ]
        ),
        .InstrumentSerif: FamilySpec(
            cjkCascade: .SongtiSC,
            weights: [
                .regular: "InstrumentSerif-Regular",
            ],
            italicWeights: [
                .regular: "InstrumentSerif-Italic",
            ]
        ),
        .JetBrainsMono: FamilySpec(
            cjkCascade: .PingFangSC,
            weights: [
                .regular: "JetBrainsMono-Regular",
                .medium: "JetBrainsMono-Medium",
                .bold: "JetBrainsMono-Bold",
            ],
            italicWeights: [:]
        ),
        .HelveticaNeue: FamilySpec(
            cjkCascade: .PingFangSC,
            weights: [
                .ultralight: "HelveticaNeue-UltraLight",
                .thin: "HelveticaNeue-Thin",
                .light: "HelveticaNeue-Light",
                .regular: "HelveticaNeue",
                .medium: "HelveticaNeue-Medium",
                .bold: "HelveticaNeue-Bold",
            ],
            italicWeights: [
                .regular: "HelveticaNeue-Italic",
                .bold: "HelveticaNeue-BoldItalic",
            ]
        ),
        .AvenirNext: FamilySpec(
            cjkCascade: .PingFangSC,
            weights: [
                .regular: "AvenirNext-Regular",
                .medium: "AvenirNext-Medium",
                .semibold: "AvenirNext-DemiBold",
                .bold: "AvenirNext-Bold",
                .heavy: "AvenirNext-Heavy",
            ],
            italicWeights: [
                .regular: "AvenirNext-Italic",
                .medium: "AvenirNext-MediumItalic",
                .semibold: "AvenirNext-DemiBoldItalic",
                .bold: "AvenirNext-BoldItalic",
                .heavy: "AvenirNext-HeavyItalic",
            ]
        ),
        .AvenirNextCondensed: FamilySpec(
            cjkCascade: .PingFangSC,
            weights: [
                .regular: "AvenirNextCondensed-Regular",
                .medium: "AvenirNextCondensed-Medium",
                .semibold: "AvenirNextCondensed-DemiBold",
                .bold: "AvenirNextCondensed-Bold",
                .heavy: "AvenirNextCondensed-Heavy",
            ],
            italicWeights: [
                .regular: "AvenirNextCondensed-Italic",
                .medium: "AvenirNextCondensed-MediumItalic",
                .semibold: "AvenirNextCondensed-DemiBoldItalic",
                .bold: "AvenirNextCondensed-BoldItalic",
                .heavy: "AvenirNextCondensed-HeavyItalic",
            ]
        ),
        .Georgia: FamilySpec(
            cjkCascade: .SongtiSC,
            weights: [
                .regular: "Georgia",
                .bold: "Georgia-Bold",
            ],
            italicWeights: [
                .regular: "Georgia-Italic",
                .bold: "Georgia-BoldItalic",
            ]
        ),
        .Didot: FamilySpec(
            cjkCascade: .SongtiSC,
            weights: [
                .regular: "Didot",
                .bold: "Didot-Bold",
            ],
            italicWeights: [
                .regular: "Didot-Italic",
            ]
        ),
        .Baskerville: FamilySpec(
            cjkCascade: .SongtiSC,
            weights: [
                .regular: "Baskerville",
                .semibold: "Baskerville-SemiBold",
                .bold: "Baskerville-Bold",
            ],
            italicWeights: [
                .regular: "Baskerville-Italic",
                .semibold: "Baskerville-SemiBoldItalic",
                .bold: "Baskerville-BoldItalic",
            ]
        ),
        .Futura: FamilySpec(
            cjkCascade: .PingFangSC,
            weights: [
                .medium: "Futura-Medium",
                .bold: "Futura-Bold",
            ],
            italicWeights: [
                .medium: "Futura-MediumItalic",
            ]
        ),
        .AmericanTypewriter: FamilySpec(
            cjkCascade: .PingFangSC,
            weights: [
                .light: "AmericanTypewriter-Light",
                .regular: "AmericanTypewriter",
                .semibold: "AmericanTypewriter-Semibold",
                .bold: "AmericanTypewriter-Bold",
            ],
            italicWeights: [:]
        ),
        .Copperplate: FamilySpec(
            cjkCascade: .SongtiSC,
            weights: [
                .light: "Copperplate-Light",
                .regular: "Copperplate",
                .bold: "Copperplate-Bold",
            ],
            italicWeights: [:]
        ),
        .Menlo: FamilySpec(
            cjkCascade: .PingFangSC,
            weights: [
                .regular: "Menlo-Regular",
                .bold: "Menlo-Bold",
            ],
            italicWeights: [
                .regular: "Menlo-Italic",
                .bold: "Menlo-BoldItalic",
            ]
        ),
        .CourierNew: FamilySpec(
            cjkCascade: .PingFangSC,
            weights: [
                .regular: "CourierNewPSMT",
                .bold: "CourierNewPS-BoldMT",
            ],
            italicWeights: [
                .regular: "CourierNewPS-ItalicMT",
                .bold: "CourierNewPS-BoldItalicMT",
            ]
        ),
        .SnellRoundhand: FamilySpec(
            cjkCascade: .KaitiSC,
            weights: [
                .regular: "SnellRoundhand",
                .bold: "SnellRoundhand-Bold",
                .black: "SnellRoundhand-Black",
            ],
            italicWeights: [:]
        ),
        .Noteworthy: FamilySpec(
            cjkCascade: .KaitiSC,
            weights: [
                .light: "Noteworthy-Light",
                .bold: "Noteworthy-Bold",
            ],
            italicWeights: [:]
        ),
        .MarkerFelt: FamilySpec(
            cjkCascade: .KaitiSC,
            weights: [
                .thin: "MarkerFelt-Thin",
                .bold: "MarkerFelt-Wide",
            ],
            italicWeights: [:]
        ),
        .ChalkboardSE: FamilySpec(
            cjkCascade: .KaitiSC,
            weights: [
                .light: "ChalkboardSE-Light",
                .regular: "ChalkboardSE-Regular",
                .bold: "ChalkboardSE-Bold",
            ],
            italicWeights: [:]
        ),
    ]

    public static let bundledChineseHeavySerifPostScriptName = "SourceHanSerifSC-Heavy"

    private static let bundledFontFiles: [(baseName: String, ext: String)] = [
        ("SourceHanSerifSC-Heavy-Subset", "otf"),
        ("SmileySans-Oblique", "ttf"),
        ("InstrumentSerif-Regular", "ttf"),
        ("InstrumentSerif-Italic", "ttf"),
        ("JetBrainsMono-Regular", "ttf"),
        ("JetBrainsMono-Medium", "ttf"),
        ("JetBrainsMono-Bold", "ttf"),
    ]

    private static let fontGenLock = NSLock()
    private static var _fontGeneration: Int = 0
    public static var fontGeneration: Int {
        fontGenLock.lock()
        defer { fontGenLock.unlock() }
        return _fontGeneration
    }

    private static let bundledFontsRegistrationOnce: Int = {
        var registeredCount = 0
        let candidateBundles: [Bundle] = [Bundle.module, Bundle.main]
        var registeredPaths = Set<String>()
        for entry in bundledFontFiles {
            for bundle in candidateBundles {
                let url = bundle.url(forResource: entry.baseName, withExtension: entry.ext, subdirectory: "Fonts")
                    ?? bundle.url(forResource: entry.baseName, withExtension: entry.ext)
                if let url, registeredPaths.insert(url.path).inserted {
                    var ok = false
                    if let provider = CGDataProvider(url: url as CFURL),
                       let cgFont = CGFont(provider)
                    {
                        var cfErr: Unmanaged<CFError>?
                        if CTFontManagerRegisterGraphicsFont(cgFont, &cfErr) {
                            ok = true
                        } else if let err = cfErr?.takeRetainedValue() {
                            // kCTFontManagerErrorAlreadyRegistered (105) counts as registered
                            if CFErrorGetCode(err) == 105 {
                                ok = true
                            }
                        }
                    }
                    if !ok {
                        var urlErr: Unmanaged<CFError>?
                        if CTFontManagerRegisterFontsForURL(url as CFURL, .process, &urlErr) {
                            ok = true
                        } else if let err = urlErr?.takeRetainedValue(), CFErrorGetCode(err) == 105 {
                            ok = true
                        }
                    }
                    if ok {
                        registeredCount += 1
                    }
                }
            }
        }
        return registeredCount
    }()

    /// Idempotently registers bundled SIL OFL-1.1 editorial fonts (`SourceHanSerifSC-Heavy`, `SmileySans`,
    /// `InstrumentSerif`, `JetBrainsMono`) in-process via CoreText so both headless SwiftPM and offline iOS devices
    /// render crisp heavy Chinese serif headlines with zero PingFang fallback drift.
    @discardableResult
    public static func ensureBundledFontsRegistered() -> Int {
        bundledFontsRegistrationOnce
    }

    public static func isWeightAvailable(_ weight: ArtboardFontWeight, for family: ArtboardFontFamily) -> Bool {
        specs[family]?.weights[weight] != nil
    }

    /// Registers bundled OFL editorial fonts immediately and triggers silent on-demand Core Text download
    /// of lighter SongtiSC & KaitiSC weights, posting `.folioZeroArtboardFontsDidUpdate` when ready so live canvases refresh.
    public static func prefetchOnDemandChineseFonts() {
        _ = ensureBundledFontsRegistered()
        let names = [
            "STSongti-SC-Regular",
            "STSongti-SC-Bold",
            "STSongti-SC-Black",
            "STKaiti-SC-Regular",
            "STKaiti-SC-Bold",
            "STKaiti-SC-Black",
        ]
        let descriptors = names.map {
            CTFontDescriptorCreateWithNameAndSize($0 as CFString, 0)
        } as CFArray
        CTFontDescriptorMatchFontDescriptorsWithProgressHandler(descriptors, nil) { state, _ in
            if state == .didFinish {
                fontGenLock.lock()
                _fontGeneration &+= 1
                let nextGen = _fontGeneration
                fontGenLock.unlock()
                DispatchQueue.main.async {
                    NotificationCenter.default.post(
                        name: .folioZeroArtboardFontsDidUpdate,
                        object: nil,
                        userInfo: ["generation": nextGen]
                    )
                }
            }
            return true
        }
    }

    private static func pingFangFallbackName(for weight: ArtboardFontWeight) -> String {
        switch weight {
        case .ultralight: return "PingFangSC-Ultralight"
        case .thin: return "PingFangSC-Thin"
        case .light: return "PingFangSC-Light"
        case .regular: return "PingFangSC-Regular"
        case .medium: return "PingFangSC-Medium"
        case .semibold, .bold, .heavy, .black: return "PingFangSC-Semibold"
        }
    }

    public static func isInstalledFont(postScriptName: String) -> Bool {
        _ = ensureBundledFontsRegistered()
        let desc = CTFontDescriptorCreateWithNameAndSize(postScriptName as CFString, 16)
        guard let matched = CTFontDescriptorCreateMatchingFontDescriptor(desc, nil) else {
            return false
        }
        if let name = CTFontDescriptorCopyAttribute(matched, kCTFontNameAttribute) as? String {
            return name.caseInsensitiveCompare(postScriptName) == .orderedSame
        }
        return false
    }

    private static func alternateCandidates(for family: ArtboardFontFamily, weight: ArtboardFontWeight) -> [String] {
        switch family {
        case .SongtiSC:
            switch weight {
            case .light: return ["STSongti-SC-Light", "SongtiSC-Light", "HiraMinProN-W3", "STSong", "PingFangSC-Light"]
            case .regular, .medium: return ["STSongti-SC-Regular", "SongtiSC-Regular", "HiraMinProN-W3", "STSong", "PingFangSC-Regular"]
            case .semibold, .bold: return ["STSongti-SC-Bold", "SongtiSC-Bold", "HiraMinProN-W6", "STSongti-SC-Regular", bundledChineseHeavySerifPostScriptName, "PingFangSC-Medium"]
            case .black: return ["STSongti-SC-Black", "STSongti-SC-Bold", bundledChineseHeavySerifPostScriptName, "HiraMinProN-W6", "PingFangSC-Semibold"]
            default: return ["STSongti-SC-Regular", "HiraMinProN-W3", "PingFangSC-Regular"]
            }
        case .KaitiSC:
            switch weight {
            case .regular: return ["STKaiti-SC-Regular", "KaitiSC-Regular", "STKaiti", "PingFangSC-Regular"]
            case .bold: return ["STKaiti-SC-Bold", "KaitiSC-Bold", "STKaiti", "PingFangSC-Medium"]
            case .black: return ["STKaiti-SC-Black", "KaitiSC-Black", "STKaiti-SC-Bold", "PingFangSC-Semibold"]
            default: return ["STKaiti-SC-Regular", "PingFangSC-Regular"]
            }
        default:
            return []
        }
    }

    /// Creates a Core Text font with CJK cascade list guaranteed to avoid tofu/missing glyphs.
    public static func makeCTFont(
        style: ArtboardResolvedTextStyle,
        didFallback: inout Bool
    ) -> CTFont {
        let size = CGFloat(max(8, style.size))
        let spec = specs[style.family]
        let desiredPS: String = {
            if style.italic, let italicPS = spec?.italicWeights[style.weight] {
                return italicPS
            }
            if let ps = spec?.weights[style.weight] {
                return ps
            }
            return spec?.weights[.regular] ?? pingFangFallbackName(for: style.weight)
        }()

        var resolvedPS = desiredPS
        if !isInstalledFont(postScriptName: desiredPS) {
            let alternates = alternateCandidates(for: style.family, weight: style.weight)
            if let found = alternates.first(where: { isInstalledFont(postScriptName: $0) }) {
                resolvedPS = found
                if found.hasPrefix("PingFang") {
                    didFallback = true
                }
            } else {
                resolvedPS = pingFangFallbackName(for: style.weight)
                didFallback = true
            }
        }

        // Build CJK cascade descriptors so mixed Latin + Chinese strings never show tofu
        var cascadeDescriptors: [CTFontDescriptor] = []
        if let cascadeFamily = spec?.cjkCascade {
            let cascadeCandidates = alternateCandidates(for: cascadeFamily, weight: style.weight)
            for name in cascadeCandidates where isInstalledFont(postScriptName: name) {
                cascadeDescriptors.append(CTFontDescriptorCreateWithNameAndSize(name as CFString, size))
                break
            }
        }
        let pfName = pingFangFallbackName(for: style.weight)
        cascadeDescriptors.append(CTFontDescriptorCreateWithNameAndSize(pfName as CFString, size))
        cascadeDescriptors.append(CTFontDescriptorCreateWithNameAndSize("PingFangSC-Regular" as CFString, size))
        cascadeDescriptors.append(CTFontDescriptorCreateWithNameAndSize("AppleSymbols" as CFString, size))

        let attrs: [CFString: Any] = [
            kCTFontNameAttribute: resolvedPS as CFString,
            kCTFontSizeAttribute: size,
            kCTFontCascadeListAttribute: cascadeDescriptors as CFArray,
        ]
        let descriptor = CTFontDescriptorCreateWithAttributes(attrs as CFDictionary)
        return CTFontCreateWithFontDescriptor(descriptor, size, nil)
    }

    /// Checks whether all non-whitespace characters in `text` have valid glyphs via the font or its cascade list.
    public static func hasFullGlyphCoverage(text: String, font: CTFont) -> Bool {
        for scalar in text.unicodeScalars {
            if CharacterSet.whitespacesAndNewlines.contains(scalar) { continue }
            var utf16 = Array(String(scalar).utf16)
            var glyphs = [CGGlyph](repeating: 0, count: utf16.count)
            if CTFontGetGlyphsForCharacters(font, &utf16, &glyphs, utf16.count) {
                continue
            }
            // Check cascade fallback font for this specific character
            let subStr = String(scalar) as CFString
            let fallback = CTFontCreateForString(font, subStr, CFRange(location: 0, length: utf16.count))
            if !CTFontGetGlyphsForCharacters(fallback, &utf16, &glyphs, utf16.count) {
                return false
            }
        }
        return true
    }
}

public extension Notification.Name {
    /// Posted on main thread whenever on-demand Chinese system fonts finish downloading so live canvases re-render.
    static let folioZeroArtboardFontsDidUpdate = Notification.Name("com.foliozero.artboardFontsDidUpdate")
}

// MARK: - Complete SVG Path `d` Parser (M/m/L/l/H/h/V/v/Q/q/C/c/S/s/T/t/A/a/Z/z)

public enum ArtboardSVGPathError: Error, LocalizedError, Equatable {
    case emptyPath
    case mustStartWithMoveTo
    case invalidToken(String)
    case insufficientArguments(String)

    public var errorDescription: String? {
        switch self {
        case .emptyPath: return "SVG path d is empty"
        case .mustStartWithMoveTo: return "SVG path must start with M/m"
        case .invalidToken(let t): return "Invalid SVG path token '\(t)'"
        case .insufficientArguments(let c): return "Insufficient arguments for SVG command '\(c)'"
        }
    }
}

public struct ArtboardParsedPath: @unchecked Sendable {
    public let cgPath: CGPath
    public let points: [CGPoint]
    public let polygons: [[CGPoint]]
    public let pointCount: Int
    public let isClosed: Bool
}

public enum ArtboardSVGPathParser {
    private static let commandSet = Set("MmLlHhVvQqCcSsTtAaZz")

    public static func parse(_ d: String) throws -> ArtboardParsedPath {
        let tokens = tokenize(d)
        guard !tokens.isEmpty else { throw ArtboardSVGPathError.emptyPath }

        let path = CGMutablePath()
        var points: [CGPoint] = []
        var polygons: [[CGPoint]] = []
        var currentPoly: [CGPoint] = []
        var isClosed = false

        var index = 0
        var command: Character?
        var current = CGPoint.zero
        var subpathStart = CGPoint.zero
        var lastControlCubic: CGPoint?
        var lastControlQuad: CGPoint?
        var hasStarted = false

        func readDouble(_ cmdChar: Character) throws -> CGFloat {
            guard index < tokens.count, let val = Double(tokens[index]) else {
                throw ArtboardSVGPathError.insufficientArguments(String(cmdChar))
            }
            index += 1
            return CGFloat(val)
        }

        func appendPoint(_ pt: CGPoint) {
            points.append(pt)
            currentPoly.append(pt)
        }

        while index < tokens.count {
            let tok = tokens[index]
            if tok.count == 1, let ch = tok.first, commandSet.contains(ch) {
                command = ch
                index += 1
            } else if command == nil {
                throw ArtboardSVGPathError.mustStartWithMoveTo
            }

            guard let cmd = command else { throw ArtboardSVGPathError.mustStartWithMoveTo }
            if !hasStarted && cmd != "M" && cmd != "m" {
                throw ArtboardSVGPathError.mustStartWithMoveTo
            }

            switch cmd {
            case "M", "m":
                let x = try readDouble(cmd)
                let y = try readDouble(cmd)
                let target = (cmd == "m" && hasStarted) ? CGPoint(x: current.x + x, y: current.y + y) : CGPoint(x: x, y: y)
                if currentPoly.count > 2 {
                    polygons.append(currentPoly)
                }
                currentPoly = []
                path.move(to: target)
                current = target
                subpathStart = target
                hasStarted = true
                lastControlCubic = nil
                lastControlQuad = nil
                appendPoint(target)
                // Implicit subsequent coordinate pairs act as LineTo
                command = (cmd == "M") ? "L" : "l"

            case "L", "l":
                let x = try readDouble(cmd)
                let y = try readDouble(cmd)
                let target = (cmd == "l") ? CGPoint(x: current.x + x, y: current.y + y) : CGPoint(x: x, y: y)
                path.addLine(to: target)
                current = target
                lastControlCubic = nil
                lastControlQuad = nil
                appendPoint(target)

            case "H", "h":
                let x = try readDouble(cmd)
                let target = CGPoint(x: cmd == "h" ? current.x + x : x, y: current.y)
                path.addLine(to: target)
                current = target
                lastControlCubic = nil
                lastControlQuad = nil
                appendPoint(target)

            case "V", "v":
                let y = try readDouble(cmd)
                let target = CGPoint(x: current.x, y: cmd == "v" ? current.y + y : y)
                path.addLine(to: target)
                current = target
                lastControlCubic = nil
                lastControlQuad = nil
                appendPoint(target)

            case "Q", "q":
                let cx = try readDouble(cmd)
                let cy = try readDouble(cmd)
                let x = try readDouble(cmd)
                let y = try readDouble(cmd)
                let ctrl = (cmd == "q") ? CGPoint(x: current.x + cx, y: current.y + cy) : CGPoint(x: cx, y: cy)
                let target = (cmd == "q") ? CGPoint(x: current.x + x, y: current.y + y) : CGPoint(x: x, y: y)
                path.addQuadCurve(to: target, control: ctrl)
                points.append(ctrl)
                current = target
                lastControlQuad = ctrl
                lastControlCubic = nil
                appendPoint(target)

            case "T", "t":
                let x = try readDouble(cmd)
                let y = try readDouble(cmd)
                let ctrl: CGPoint
                if let prev = lastControlQuad {
                    ctrl = CGPoint(x: 2 * current.x - prev.x, y: 2 * current.y - prev.y)
                } else {
                    ctrl = current
                }
                let target = (cmd == "t") ? CGPoint(x: current.x + x, y: current.y + y) : CGPoint(x: x, y: y)
                path.addQuadCurve(to: target, control: ctrl)
                points.append(ctrl)
                current = target
                lastControlQuad = ctrl
                lastControlCubic = nil
                appendPoint(target)

            case "C", "c":
                let c1x = try readDouble(cmd)
                let c1y = try readDouble(cmd)
                let c2x = try readDouble(cmd)
                let c2y = try readDouble(cmd)
                let x = try readDouble(cmd)
                let y = try readDouble(cmd)
                let c1 = (cmd == "c") ? CGPoint(x: current.x + c1x, y: current.y + c1y) : CGPoint(x: c1x, y: c1y)
                let c2 = (cmd == "c") ? CGPoint(x: current.x + c2x, y: current.y + c2y) : CGPoint(x: c2x, y: c2y)
                let target = (cmd == "c") ? CGPoint(x: current.x + x, y: current.y + y) : CGPoint(x: x, y: y)
                path.addCurve(to: target, control1: c1, control2: c2)
                points.append(c1)
                points.append(c2)
                current = target
                lastControlCubic = c2
                lastControlQuad = nil
                appendPoint(target)

            case "S", "s":
                let c2x = try readDouble(cmd)
                let c2y = try readDouble(cmd)
                let x = try readDouble(cmd)
                let y = try readDouble(cmd)
                let c1: CGPoint
                if let prev = lastControlCubic {
                    c1 = CGPoint(x: 2 * current.x - prev.x, y: 2 * current.y - prev.y)
                } else {
                    c1 = current
                }
                let c2 = (cmd == "s") ? CGPoint(x: current.x + c2x, y: current.y + c2y) : CGPoint(x: c2x, y: c2y)
                let target = (cmd == "s") ? CGPoint(x: current.x + x, y: current.y + y) : CGPoint(x: x, y: y)
                path.addCurve(to: target, control1: c1, control2: c2)
                points.append(c1)
                points.append(c2)
                current = target
                lastControlCubic = c2
                lastControlQuad = nil
                appendPoint(target)

            case "A", "a":
                let rx = try readDouble(cmd)
                let ry = try readDouble(cmd)
                let rotDeg = try readDouble(cmd)
                let largeArcFlag = try readDouble(cmd)
                let sweepFlag = try readDouble(cmd)
                let x = try readDouble(cmd)
                let y = try readDouble(cmd)
                let target = (cmd == "a") ? CGPoint(x: current.x + x, y: current.y + y) : CGPoint(x: x, y: y)
                addSVGArc(
                    to: path,
                    from: current,
                    to: target,
                    rx: abs(rx),
                    ry: abs(ry),
                    xAxisRotationDegrees: rotDeg,
                    largeArc: largeArcFlag != 0,
                    sweep: sweepFlag != 0,
                    polyOut: &currentPoly,
                    pointsOut: &points
                )
                current = target
                lastControlCubic = nil
                lastControlQuad = nil

            case "Z", "z":
                path.closeSubpath()
                isClosed = true
                if currentPoly.count > 2 {
                    polygons.append(currentPoly)
                }
                currentPoly = []
                current = subpathStart
                lastControlCubic = nil
                lastControlQuad = nil
                command = nil

            default:
                throw ArtboardSVGPathError.invalidToken(String(cmd))
            }
        }

        if currentPoly.count > 2 {
            polygons.append(currentPoly)
        }

        return ArtboardParsedPath(
            cgPath: path,
            points: points,
            polygons: polygons,
            pointCount: points.count,
            isClosed: isClosed
        )
    }

    private static func tokenize(_ d: String) -> [String] {
        var tokens: [String] = []
        let chars = Array(d)
        var i = 0
        while i < chars.count {
            let c = chars[i]
            if c == " " || c == "," || c == "\t" || c == "\n" || c == "\r" {
                i += 1
                continue
            }
            if commandSet.contains(c) {
                tokens.append(String(c))
                i += 1
                continue
            }
            if c == "-" || c == "+" || c == "." || c.isNumber {
                var num = ""
                if c == "-" || c == "+" {
                    num.append(c)
                    i += 1
                }
                var hasDot = false
                var hasExp = false
                while i < chars.count {
                    let ch = chars[i]
                    if ch.isNumber {
                        num.append(ch)
                        i += 1
                    } else if ch == "." && !hasDot && !hasExp {
                        hasDot = true
                        num.append(ch)
                        i += 1
                    } else if (ch == "e" || ch == "E") && !hasExp {
                        hasExp = true
                        num.append(ch)
                        i += 1
                        if i < chars.count && (chars[i] == "+" || chars[i] == "-") {
                            num.append(chars[i])
                            i += 1
                        }
                    } else {
                        break
                    }
                }
                if !num.isEmpty {
                    tokens.append(num)
                }
                continue
            }
            i += 1
        }
        return tokens
    }

    /// Standard SVG 1.1 F.6.5 endpoint-to-center elliptical arc conversion into cubic Beziers.
    private static func addSVGArc(
        to path: CGMutablePath,
        from p1: CGPoint,
        to p2: CGPoint,
        rx rxIn: CGFloat,
        ry ryIn: CGFloat,
        xAxisRotationDegrees phiDeg: CGFloat,
        largeArc: Bool,
        sweep: Bool,
        polyOut: inout [CGPoint],
        pointsOut: inout [CGPoint]
    ) {
        if rxIn < 1e-6 || ryIn < 1e-6 || hypot(p2.x - p1.x, p2.y - p1.y) < 1e-6 {
            path.addLine(to: p2)
            polyOut.append(p2)
            pointsOut.append(p2)
            return
        }
        let phi = phiDeg * .pi / 180.0
        let cosPhi = cos(phi)
        let sinPhi = sin(phi)

        let dx2 = (p1.x - p2.x) * 0.5
        let dy2 = (p1.y - p2.y) * 0.5
        let x1p = cosPhi * dx2 + sinPhi * dy2
        let y1p = -sinPhi * dx2 + cosPhi * dy2

        var rx = rxIn
        var ry = ryIn
        let lambda = (x1p * x1p) / (rx * rx) + (y1p * y1p) / (ry * ry)
        if lambda > 1.0 {
            let s = sqrt(lambda)
            rx *= s
            ry *= s
        }

        let rx2 = rx * rx
        let ry2 = ry * ry
        let x1p2 = x1p * x1p
        let y1p2 = y1p * y1p
        let num = max(0, rx2 * ry2 - rx2 * y1p2 - ry2 * x1p2)
        let den = max(1e-12, rx2 * y1p2 + ry2 * x1p2)
        let sign: CGFloat = (largeArc == sweep) ? -1.0 : 1.0
        let coef = sign * sqrt(num / den)

        let cxp = coef * (rx * y1p / ry)
        let cyp = coef * (-ry * x1p / rx)
        let cx = cosPhi * cxp - sinPhi * cyp + (p1.x + p2.x) * 0.5
        let cy = sinPhi * cxp + cosPhi * cyp + (p1.y + p2.y) * 0.5

        func vecAngle(_ ux: CGFloat, _ uy: CGFloat, _ vx: CGFloat, _ vy: CGFloat) -> CGFloat {
            let dot = ux * vx + uy * vy
            let len = max(1e-12, hypot(ux, uy) * hypot(vx, vy))
            let val = max(-1.0, min(1.0, dot / len))
            let ang = acos(val)
            return (ux * vy - uy * vx) < 0 ? -ang : ang
        }

        let ux = (x1p - cxp) / rx
        let uy = (y1p - cyp) / ry
        let vx = (-x1p - cxp) / rx
        let vy = (-y1p - cyp) / ry
        let theta1 = vecAngle(1, 0, ux, uy)
        var dTheta = vecAngle(ux, uy, vx, vy)
        if !sweep && dTheta > 0 { dTheta -= 2 * .pi }
        if sweep && dTheta < 0 { dTheta += 2 * .pi }

        let segments = max(1, Int(ceil(abs(dTheta) / (.pi * 0.5))))
        let delta = dTheta / CGFloat(segments)
        let alpha = (4.0 / 3.0) * tan(delta * 0.25)

        func mapEllipse(_ angle: CGFloat) -> CGPoint {
            let ex = rx * cos(angle)
            let ey = ry * sin(angle)
            return CGPoint(
                x: cosPhi * ex - sinPhi * ey + cx,
                y: sinPhi * ex + cosPhi * ey + cy
            )
        }

        func mapTangent(_ angle: CGFloat) -> CGPoint {
            let tx = -rx * sin(angle)
            let ty = ry * cos(angle)
            return CGPoint(
                x: cosPhi * tx - sinPhi * ty,
                y: sinPhi * tx + cosPhi * ty
            )
        }

        var t0 = theta1
        var startPt = mapEllipse(t0)
        for _ in 0..<segments {
            let t1 = t0 + delta
            let endPt = mapEllipse(t1)
            let tan0 = mapTangent(t0)
            let tan1 = mapTangent(t1)
            let c1 = CGPoint(x: startPt.x + alpha * tan0.x, y: startPt.y + alpha * tan0.y)
            let c2 = CGPoint(x: endPt.x - alpha * tan1.x, y: endPt.y - alpha * tan1.y)
            path.addCurve(to: endPt, control1: c1, control2: c2)
            polyOut.append(endPt)
            pointsOut.append(endPt)
            startPt = endPt
            t0 = t1
        }
    }
}

// MARK: - Deterministic Procedural Mask Geometry (Matches artboard-spec.md §6.3)

public enum ArtboardMaskGeometry {
    public struct ResolvedMask: Sendable {
        public let shape: ArtboardMaskShape
        public let radius: Double
        public let notch: Double
        public let step: Double
        public let border: Double
        public let bottom: Double
        public let frameFill: String
        public let amplitude: Double
        public let seed: Int
        public let edges: [ArtboardMaskEdge]
    }

    public static func resolvedMask(for photo: ArtboardPhotoNode) -> ResolvedMask {
        let m = photo.mask
        let shape = m?.shape ?? .rect
        let defaultBorder: Double
        let defaultBottom: Double
        let defaultFrameFill: String
        switch shape {
        case .polaroid:
            defaultBorder = m?.border ?? (photo.w * 0.055).rounded()
            defaultBottom = m?.bottom ?? (defaultBorder * 3.2).rounded()
            defaultFrameFill = m?.frameFill ?? "#FBFAF6"
        case .stampNotch:
            defaultBorder = m?.border ?? 22
            defaultBottom = m?.bottom ?? 22
            defaultFrameFill = m?.frameFill ?? "#FFFDF7"
        default:
            defaultBorder = m?.border ?? 0
            defaultBottom = m?.bottom ?? 0
            defaultFrameFill = m?.frameFill ?? "#FFFFFF"
        }
        return ResolvedMask(
            shape: shape,
            radius: m?.radius ?? 24,
            notch: m?.notch ?? 10,
            step: m?.step ?? (shape == .stampNotch ? 28 : 16),
            border: defaultBorder,
            bottom: defaultBottom,
            frameFill: defaultFrameFill,
            amplitude: m?.amplitude ?? 10,
            seed: m?.seed ?? 1,
            edges: m?.edges ?? [.top, .right, .bottom, .left]
        )
    }

    public static func photoWindow(for photo: ArtboardPhotoNode) -> (window: CGRect, mask: ResolvedMask) {
        let mask = resolvedMask(for: photo)
        switch mask.shape {
        case .polaroid:
            let b = mask.border
            let rect = CGRect(
                x: photo.x + b,
                y: photo.y + b,
                width: max(1, photo.w - 2 * b),
                height: max(1, photo.h - b - mask.bottom)
            )
            return (rect, mask)
        case .stampNotch:
            let b = mask.border
            let rect = CGRect(
                x: photo.x + b,
                y: photo.y + b,
                width: max(1, photo.w - 2 * b),
                height: max(1, photo.h - 2 * b)
            )
            return (rect, mask)
        default:
            return (CGRect(x: photo.x, y: photo.y, width: photo.w, height: photo.h), mask)
        }
    }

    public static func safeInset(for mask: ResolvedMask) -> Double {
        switch mask.shape {
        case .tornEdge: return mask.amplitude + 4
        case .roundedRect: return mask.radius * 0.3
        default: return 0
        }
    }

    /// Deterministic xorshift32 identical to artboard_tools.py.
    public struct XorShift32 {
        private var state: UInt32

        public init(seed: Int) {
            let prod = UInt64(bitPattern: Int64(seed)) &* 2654435761
            let low = UInt32(truncatingIfNeeded: prod)
            self.state = low == 0 ? 1 : low
        }

        public mutating func nextUnit() -> Double {
            state ^= (state &<< 13)
            state ^= (state &>> 17)
            state ^= (state &<< 5)
            return Double(state) / 4294967296.0
        }
    }

    public static func tornPolygon(
        rect: CGRect,
        amplitude: Double,
        step: Double,
        seed: Int,
        edges: [ArtboardMaskEdge]
    ) -> [CGPoint] {
        let x = Double(rect.minX)
        let y = Double(rect.minY)
        let w = Double(rect.width)
        let h = Double(rect.height)
        let corners: [(Double, Double)] = [
            (x, y),
            (x + w, y),
            (x + w, y + h),
            (x, y + h),
        ]
        let names: [ArtboardMaskEdge] = [.top, .right, .bottom, .left]
        let inward: [(Double, Double)] = [(0, 1), (-1, 0), (0, -1), (1, 0)]
        let edgeSet = Set(edges)

        var pts: [CGPoint] = []
        for k in 0..<4 {
            let (sx, sy) = corners[k]
            let (ex, ey) = corners[(k + 1) % 4]
            let len = hypot(ex - sx, ey - sy)
            let n = max(2, Int((len / max(1, step)).rounded()))
            var rng = XorShift32(seed: seed + k * 7919)
            for i in 0..<n {
                let t = Double(i) / Double(n)
                var px = sx + (ex - sx) * t
                var py = sy + (ey - sy) * t
                if edgeSet.contains(names[k]) && i > 0 {
                    let offset = amplitude * (0.35 + 0.65 * rng.nextUnit())
                    px += inward[k].0 * offset
                    py += inward[k].1 * offset
                }
                pts.append(CGPoint(x: px, y: py))
            }
        }
        return pts
    }

    public static func stampNotchCircles(rect: CGRect, step: Double) -> [CGPoint] {
        let x = Double(rect.minX)
        let y = Double(rect.minY)
        let w = Double(rect.width)
        let h = Double(rect.height)
        let segs: [(Double, Double, Double, Double)] = [
            (x, y, x + w, y),
            (x + w, y, x + w, y + h),
            (x + w, y + h, x, y + h),
            (x, y + h, x, y),
        ]
        var centers: [CGPoint] = []
        for (sx, sy, ex, ey) in segs {
            let len = hypot(ex - sx, ey - sy)
            let n = max(2, Int((len / max(1, step)).rounded()))
            for i in 0..<n {
                let t = (Double(i) + 0.5) / Double(n)
                centers.append(CGPoint(x: sx + (ex - sx) * t, y: sy + (ey - sy) * t))
            }
        }
        return centers
    }

    public static func windowCGPath(for photo: ArtboardPhotoNode) -> CGPath {
        let (win, mask) = photoWindow(for: photo)
        switch mask.shape {
        case .circle:
            return CGPath(ellipseIn: win, transform: nil)
        case .roundedRect:
            let r = min(CGFloat(mask.radius), min(win.width, win.height) * 0.5)
            return CGPath(roundedRect: win, cornerWidth: r, cornerHeight: r, transform: nil)
        case .tornEdge:
            let pts = tornPolygon(
                rect: win,
                amplitude: mask.amplitude,
                step: mask.step,
                seed: mask.seed,
                edges: mask.edges
            )
            let path = CGMutablePath()
            if let first = pts.first {
                path.move(to: first)
                for pt in pts.dropFirst() {
                    path.addLine(to: pt)
                }
                path.closeSubpath()
            }
            return path
        case .rect, .polaroid, .stampNotch:
            return CGPath(rect: win, transform: nil)
        }
    }

    public static func stampFrameEvenOddCGPath(for photo: ArtboardPhotoNode) -> CGPath {
        let (_, mask) = photoWindow(for: photo)
        let outer = CGRect(x: photo.x, y: photo.y, width: photo.w, height: photo.h)
        let path = CGMutablePath()
        path.addRect(outer)
        let r = CGFloat(mask.notch)
        for center in stampNotchCircles(rect: outer, step: mask.step) {
            path.addEllipse(in: CGRect(x: center.x - r, y: center.y - r, width: r * 2, height: r * 2))
        }
        return path
    }
}

// MARK: - Semantic Validator

public enum ArtboardValidator {
    public struct ValidationResult: Sendable, Equatable {
        public let errors: [String]
        public var isValid: Bool { errors.isEmpty }
    }

    public static func validate(pack: ArtboardPack) -> ValidationResult {
        var errors: [String] = []
        if pack.schema != "foliozero.artboard-pack/1.0" {
            errors.append("Invalid pack schema: \(pack.schema)")
        }
        var seenDocIds = Set<String>()
        for doc in pack.documents {
            if !seenDocIds.insert(doc.id).inserted {
                errors.append("Duplicate document id: \(doc.id)")
            }
            let docResult = validate(document: doc, assets: pack.assets)
            errors.append(contentsOf: docResult.errors)
        }
        return ValidationResult(errors: errors)
    }

    public static func validate(document doc: ArtboardDocument, assets: [String: ArtboardAssetMeta]) -> ValidationResult {
        var errors: [String] = []
        let did = doc.id
        if doc.schema != "foliozero.artboard/1.0" {
            errors.append("\(did): invalid document schema '\(doc.schema)'")
        }
        if doc.canvas.width != 1200 {
            errors.append("\(did): canvas.width must be 1200")
        }
        if doc.canvas.height < 1200 || doc.canvas.height > 4800 {
            errors.append("\(did): canvas.height out of range [1200, 4800]")
        }
        let ds = doc.designSystem
        let palette = ds.palette
        let gradients = ds.gradients ?? [:]
        let fonts = ds.fonts
        let symbols = ds.symbols ?? [:]

        func checkPaint(_ paint: String?, where location: String, inSymbol: Bool = false) {
            guard let p = paint, !p.isEmpty, p != "none" else { return }
            if p == "currentColor" && inSymbol { return }
            if ArtboardColor.parse(p) != nil { return }
            if palette[p] != nil || gradients[p] != nil { return }
            errors.append("\(did): unknown paint '\(p)' at \(location)")
        }

        checkPaint(doc.canvas.background, where: "canvas.background")
        for (gKey, g) in gradients {
            for s in g.stops { checkPaint(s.color, where: "gradient.\(gKey)") }
        }
        for (fKey, f) in fonts {
            let w = f.weight ?? .regular
            if !ArtboardFontRegistry.isWeightAvailable(w, for: f.family) {
                errors.append("\(did): font \(f.family.rawValue) weight \(w.rawValue) unavailable")
            }
            checkPaint(f.fill, where: "font.\(fKey)")
        }
        for tx in ds.textures ?? [] {
            checkPaint(tx.color, where: "designSystem.texture")
        }

        var totalNodes = 0
        var totalPathPoints = 0

        func walk(_ nodes: [ArtboardNode], where location: String, inSymbol: Bool) {
            for node in nodes {
                totalNodes += 1
                switch node {
                case .rect(let n):
                    checkPaint(n.fill, where: location, inSymbol: inSymbol)
                    checkPaint(n.stroke, where: location, inSymbol: inSymbol)
                    checkPaint(n.shadow?.color, where: location, inSymbol: inSymbol)
                    checkPaint(n.texture?.color, where: location, inSymbol: inSymbol)
                case .ellipse(let n):
                    checkPaint(n.fill, where: location, inSymbol: inSymbol)
                    checkPaint(n.stroke, where: location, inSymbol: inSymbol)
                    checkPaint(n.shadow?.color, where: location, inSymbol: inSymbol)
                case .line(let n):
                    checkPaint(n.stroke, where: location, inSymbol: inSymbol)
                case .path(let n):
                    checkPaint(n.fill, where: location, inSymbol: inSymbol)
                    checkPaint(n.stroke, where: location, inSymbol: inSymbol)
                    checkPaint(n.shadow?.color, where: location, inSymbol: inSymbol)
                    checkPaint(n.texture?.color, where: location, inSymbol: inSymbol)
                    do {
                        let parsed = try ArtboardSVGPathParser.parse(n.d)
                        totalPathPoints += parsed.pointCount
                    } catch {
                        errors.append("\(did): bad path '\(n.id ?? "")': \(error.localizedDescription)")
                    }
                case .text(let n):
                    if let base = fonts[n.style] {
                        if let w = n.weight, !ArtboardFontRegistry.isWeightAvailable(w, for: base.family) {
                            errors.append("\(did): text weight \(w.rawValue) unavailable for \(base.family.rawValue)")
                        }
                    } else {
                        errors.append("\(did): unknown font style '\(n.style)'")
                    }
                    checkPaint(n.fill, where: location, inSymbol: inSymbol)
                    checkPaint(n.stroke?.color, where: location, inSymbol: inSymbol)
                    checkPaint(n.badge?.fill, where: location, inSymbol: inSymbol)
                    checkPaint(n.badge?.stroke, where: location, inSymbol: inSymbol)
                    checkPaint(n.shadow?.color, where: location, inSymbol: inSymbol)
                case .photo(let n):
                    if inSymbol {
                        errors.append("\(did): photo not allowed inside symbol")
                    }
                    if assets[n.asset] == nil {
                        errors.append("\(did): unknown asset '\(n.asset)'")
                    }
                    checkPaint(n.mask?.frameFill, where: location, inSymbol: inSymbol)
                    checkPaint(n.stroke, where: location, inSymbol: inSymbol)
                    checkPaint(n.shadow?.color, where: location, inSymbol: inSymbol)
                case .group(let n):
                    checkPaint(n.shadow?.color, where: location, inSymbol: inSymbol)
                    if let clip = n.clip {
                        do {
                            _ = try ArtboardSVGPathParser.parse(clip)
                        } catch {
                            errors.append("\(did): bad group clip: \(error.localizedDescription)")
                        }
                    }
                    walk(n.children, where: location, inSymbol: inSymbol)
                case .use(let n):
                    if symbols[n.symbol] == nil {
                        errors.append("\(did): unknown symbol '\(n.symbol)'")
                    }
                    checkPaint(n.color, where: location, inSymbol: inSymbol)
                }
            }
        }

        walk(doc.nodes, where: "nodes", inSymbol: false)
        for (sKey, symNode) in symbols {
            walk([symNode], where: "symbol.\(sKey)", inSymbol: true)
        }

        if doc.nodes.count > 220 {
            errors.append("\(did): top-level node budget exceeded (\(doc.nodes.count) > 220)")
        }
        if totalNodes > 400 {
            errors.append("\(did): total node budget exceeded (\(totalNodes) > 400)")
        }
        if totalPathPoints > 6000 {
            errors.append("\(did): path point budget exceeded (\(totalPathPoints) > 6000)")
        }
        return ValidationResult(errors: errors)
    }
}

// MARK: - Built-in Scheme C Artboard Pack Library (Zero-Network, Zero-Permission)

public enum ArtboardBuiltInLibrary {
    public static let packFileNames: [String] = [
        "scene-1-dinner",
        "scene-2-park",
        "scene-3-checkin",
        "scene-4-pet",
    ]

    public static func resourceURL(named name: String, ext: String) -> URL? {
        if let url = Bundle.module.url(forResource: name, withExtension: ext, subdirectory: "Artboards") {
            return url
        }
        return Bundle.module.url(forResource: name, withExtension: ext)
    }

    public static func loadPack(named fileName: String) throws -> ArtboardPack {
        let baseName = fileName.hasSuffix(".json") ? String(fileName.dropLast(5)) : fileName
        guard let url = resourceURL(named: baseName, ext: "json") else {
            throw NSError(
                domain: "ArtboardBuiltInLibrary",
                code: 404,
                userInfo: [NSLocalizedDescriptionKey: "Missing bundled artboard pack \(baseName).json"]
            )
        }
        let data = try Data(contentsOf: url)
        return try JSONDecoder().decode(ArtboardPack.self, from: data)
    }

    public static func loadAllPacks() -> [ArtboardPack] {
        packFileNames.compactMap { try? loadPack(named: $0) }
    }

    public static func imageURL(for assetFileName: String) -> URL? {
        let url = URL(fileURLWithPath: assetFileName)
        let base = url.deletingPathExtension().lastPathComponent
        let ext = url.pathExtension.isEmpty ? "jpg" : url.pathExtension
        return resourceURL(named: base, ext: ext)
    }

    public static func loadCGImage(for assetFileName: String) -> CGImage? {
        guard let url = imageURL(for: assetFileName),
              let source = CGImageSourceCreateWithURL(url as CFURL, nil)
        else { return nil }
        let opts: [CFString: Any] = [
            kCGImageSourceShouldCacheImmediately: true,
        ]
        return CGImageSourceCreateImageAtIndex(source, 0, opts as CFDictionary)
    }
}
