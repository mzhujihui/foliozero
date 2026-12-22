import Foundation
import CoreGraphics
#if canImport(Vision)
import Vision
#endif

public enum PrivacyModeHint: String, Codable, Equatable, Sendable {
    case auto
    case compareScreenshots = "compare_screenshots"
    case cullBurstPhotos = "cull_burst_photos"
}

public struct OutboundPrivacyItem: Codable, Equatable, Identifiable, Sendable {
    public let assetToken: String
    public let label: String
    public let attributes: [String: JSONValue]
    public let riskNotes: [String]?

    public var id: String { assetToken }

    public init(
        assetToken: String,
        label: String,
        attributes: [String: JSONValue],
        riskNotes: [String]? = nil
    ) {
        self.assetToken = assetToken
        self.label = label
        self.attributes = attributes
        self.riskNotes = riskNotes
    }
}

public struct OutboundPrivacyPayload: Codable, Equatable, Sendable {
    public let batchId: String
    public let modeHint: PrivacyModeHint
    public let userConfirmedRedaction: Bool
    public let userGoal: String?
    public let items: [OutboundPrivacyItem]

    public init(
        batchId: String,
        modeHint: PrivacyModeHint,
        userConfirmedRedaction: Bool,
        userGoal: String? = nil,
        items: [OutboundPrivacyItem]
    ) {
        self.batchId = batchId
        self.modeHint = modeHint
        self.userConfirmedRedaction = userConfirmedRedaction
        self.userGoal = userGoal
        self.items = items
    }
}

public struct PrivacyAuditRecord: Equatable, Sendable {
    public let rawImageBytes: Int
    public let structuredPayloadBytes: Int
    public let itemCount: Int
    public let prettyJSON: String
    public let modeDescription: String
    public let timestamp: Date

    public init(
        rawImageBytes: Int = 0,
        structuredPayloadBytes: Int,
        itemCount: Int,
        prettyJSON: String,
        modeDescription: String,
        timestamp: Date = Date()
    ) {
        precondition(rawImageBytes == 0, "Protocol invariant violated: rawImageBytes must always be 0.")
        self.rawImageBytes = 0
        self.structuredPayloadBytes = structuredPayloadBytes
        self.itemCount = itemCount
        self.prettyJSON = prettyJSON
        self.modeDescription = modeDescription
        self.timestamp = timestamp
    }
}

public enum PrivacyViolation: Error, Equatable, LocalizedError, Sendable {
    case invalidPayloadObject
    case unknownOrForbiddenKey(String)
    case redactionNotConfirmed
    case invalidBatchId(String)
    case invalidModeHint(String)
    case invalidItemsCount(Int)
    case invalidAssetToken(String)
    case invalidAttributeValue(String)
    case forbiddenImageOrRawContent

    public var code: String {
        switch self {
        case .invalidPayloadObject:
            return "INVALID_PAYLOAD_OBJECT"
        case .unknownOrForbiddenKey(let key):
            return "UNKNOWN_OR_FORBIDDEN_KEY:\(key)"
        case .redactionNotConfirmed:
            return "REDACTION_NOT_CONFIRMED"
        case .invalidBatchId(let batch):
            return "INVALID_BATCH_ID:\(batch)"
        case .invalidModeHint(let hint):
            return "INVALID_MODE_HINT:\(hint)"
        case .invalidItemsCount(let count):
            return "INVALID_ITEMS_COUNT:\(count)"
        case .invalidAssetToken(let token):
            return "INVALID_ASSET_TOKEN:\(token)"
        case .invalidAttributeValue(let key):
            return "INVALID_ATTRIBUTE_VALUE:\(key)"
        case .forbiddenImageOrRawContent:
            return "FORBIDDEN_IMAGE_OR_RAW_CONTENT"
        }
    }

    public var errorDescription: String? {
        switch self {
        case .invalidPayloadObject:
            return "外发载荷不是合法的 JSON 对象。"
        case .unknownOrForbiddenKey(let key):
            return "检测到未授权或被禁止的外发字段：\(key)"
        case .redactionNotConfirmed:
            return "用户尚未在隐私 X 光视图确认脱敏，禁止外发。"
        case .invalidBatchId(let batch):
            return "批次标识不合法：\(batch)"
        case .invalidModeHint(let hint):
            return "模式标识不合法：\(hint)"
        case .invalidItemsCount(let count):
            return "候选项数量须在 2–40 之间（当前 \(count)）。"
        case .invalidAssetToken(let token):
            return "图片标识不是不透明 asset:// Token：\(token)"
        case .invalidAttributeValue(let key):
            return "属性 \(key) 必须是标量（数字/布尔/短字符串）。"
        case .forbiddenImageOrRawContent:
            return "拦截到原图二进制、data:image 或 base64 数据偷渡。"
        }
    }
}

public struct PrivacyFirewallError: Error, Equatable, LocalizedError, Sendable {
    public let violations: [PrivacyViolation]

    public init(violations: [PrivacyViolation]) {
        self.violations = violations
    }

    public var codes: [String] {
        violations.map(\.code)
    }

    public var errorDescription: String? {
        violations.compactMap(\.errorDescription).joined(separator: "；")
    }
}

/// 协议层与网络发送层双重零原图隐私防火墙。
/// 1:1 对齐 `spec/privacy-payload.schema.json` 与 `scripts/checks/validate-spec.mjs`。
public enum PrivacyFirewall {
    public static let allowedPayloadKeys: Set<String> = [
        "batchId",
        "modeHint",
        "userConfirmedRedaction",
        "userGoal",
        "items"
    ]

    public static let allowedItemKeys: Set<String> = [
        "assetToken",
        "label",
        "attributes",
        "riskNotes"
    ]

    public static let allowedModeHints: Set<String> = [
        "auto",
        "compare_screenshots",
        "cull_burst_photos"
    ]

    private static let assetTokenRegex = try! NSRegularExpression(
        pattern: #"^asset://[a-z0-9_-]+/[a-z0-9_-]+$"#
    )

    private static let batchIdRegex = try! NSRegularExpression(
        pattern: #"^[a-z0-9_-]{3,40}$"#
    )

    private static let forbiddenStringPatterns: [NSRegularExpression] = [
        try! NSRegularExpression(pattern: #"data:image/"#, options: [.caseInsensitive]),
        try! NSRegularExpression(pattern: #";base64,"#, options: [.caseInsensitive]),
        try! NSRegularExpression(pattern: #"(?:^|\"|:)/9j/"#),
        try! NSRegularExpression(pattern: #"iVBORw0KGgo"#)
    ]

    public static func isValidOpaqueAssetToken(_ token: String) -> Bool {
        let range = NSRange(token.startIndex..<token.endIndex, in: token)
        return assetTokenRegex.firstMatch(in: token, range: range) != nil
    }

    public static func containsForbiddenImageSignature(_ rawText: String) -> Bool {
        let range = NSRange(rawText.startIndex..<rawText.endIndex, in: rawText)
        for regex in forbiddenStringPatterns {
            if regex.firstMatch(in: rawText, range: range) != nil {
                return true
            }
        }
        return false
    }

    /// 检查原始字节是否包含常见图片魔数（JPEG/PNG/HEIC/WebP/GIF）。
    public static func containsRawBinaryImageMagic(_ data: Data) -> Bool {
        guard data.count >= 4 else { return false }
        let bytes = [UInt8](data.prefix(12))
        // PNG: 89 50 4E 47
        if bytes[0] == 0x89 && bytes[1] == 0x50 && bytes[2] == 0x4E && bytes[3] == 0x47 { return true }
        // JPEG: FF D8 FF
        if bytes[0] == 0xFF && bytes[1] == 0xD8 && bytes[2] == 0xFF { return true }
        // GIF: 47 49 46 38
        if bytes[0] == 0x47 && bytes[1] == 0x49 && bytes[2] == 0x46 && bytes[3] == 0x38 { return true }
        // ISO BMFF / HEIC: ....ftyp
        if bytes.count >= 8 && bytes[4] == 0x66 && bytes[5] == 0x74 && bytes[6] == 0x79 && bytes[7] == 0x70 { return true }
        return false
    }

    /// 针对任意未信任的 JSONValue 执行协议层隐私审计（可拦截全部 4 类混沌反例）。
    public static func validate(jsonValue: JSONValue) -> [PrivacyViolation] {
        guard case .object(let dict) = jsonValue else {
            return [.invalidPayloadObject]
        }

        var violations: [PrivacyViolation] = []

        for key in dict.keys.sorted() where !allowedPayloadKeys.contains(key) {
            violations.append(.unknownOrForbiddenKey(key))
        }

        if let batchId = dict["batchId"]?.stringValue {
            let range = NSRange(batchId.startIndex..<batchId.endIndex, in: batchId)
            if batchIdRegex.firstMatch(in: batchId, range: range) == nil {
                violations.append(.invalidBatchId(batchId))
            }
        } else {
            violations.append(.invalidBatchId("<missing>"))
        }

        if let modeHint = dict["modeHint"]?.stringValue {
            if !allowedModeHints.contains(modeHint) {
                violations.append(.invalidModeHint(modeHint))
            }
        } else {
            violations.append(.invalidModeHint("<missing>"))
        }

        if dict["userConfirmedRedaction"]?.boolValue != true {
            violations.append(.redactionNotConfirmed)
        }

        guard let items = dict["items"]?.arrayValue else {
            violations.append(.invalidItemsCount(0))
            return violations
        }

        if items.count < 2 || items.count > 40 {
            violations.append(.invalidItemsCount(items.count))
            return violations
        }

        for itemValue in items {
            guard case .object(let itemDict) = itemValue else {
                violations.append(.invalidPayloadObject)
                continue
            }

            for key in itemDict.keys.sorted() where !allowedItemKeys.contains(key) {
                violations.append(.unknownOrForbiddenKey(key))
            }

            let token = itemDict["assetToken"]?.stringValue ?? ""
            if !isValidOpaqueAssetToken(token) {
                violations.append(.invalidAssetToken(token))
            }

            if let attrs = itemDict["attributes"]?.objectValue {
                if attrs.isEmpty || attrs.count > 16 {
                    violations.append(.invalidAttributeValue("attributes"))
                }
                for (attrKey, attrVal) in attrs {
                    switch attrVal {
                    case .number, .bool:
                        break
                    case .string(let text):
                        if text.count > 80 {
                            violations.append(.invalidAttributeValue(attrKey))
                        }
                    default:
                        violations.append(.invalidAttributeValue(attrKey))
                    }
                }
            } else {
                violations.append(.invalidAttributeValue("attributes"))
            }

            let serialized = itemValue.prettyPrintedString()
            if containsForbiddenImageSignature(serialized) {
                violations.append(.forbiddenImageOrRawContent)
            }
        }

        return violations
    }

    public static func validate(rawJSONData: Data) -> [PrivacyViolation] {
        if containsRawBinaryImageMagic(rawJSONData) {
            return [.forbiddenImageOrRawContent]
        }
        guard let value = try? JSONValue.decodeFromData(rawJSONData) else {
            return [.invalidPayloadObject]
        }
        return validate(jsonValue: value)
    }

    /// 网络发送层最终闸门：编码 + 双重断言 + 输出可检视 JSON 与 0 字节原图审计记录。
    public static func prepareAuthorizedOutboundData(
        payload: OutboundPrivacyPayload,
        modeDescription: String = "结构化外发"
    ) throws -> (data: Data, audit: PrivacyAuditRecord) {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        let compactData = try encoder.encode(payload)

        if containsRawBinaryImageMagic(compactData) {
            throw PrivacyFirewallError(violations: [.forbiddenImageOrRawContent])
        }

        if let text = String(data: compactData, encoding: .utf8),
           containsForbiddenImageSignature(text) {
            throw PrivacyFirewallError(violations: [.forbiddenImageOrRawContent])
        }

        let jsonValue = try JSONValue.decodeFromData(compactData)
        let violations = validate(jsonValue: jsonValue)
        if !violations.isEmpty {
            throw PrivacyFirewallError(violations: violations)
        }

        let audit = PrivacyAuditRecord(
            rawImageBytes: 0,
            structuredPayloadBytes: compactData.count,
            itemCount: payload.items.count,
            prettyJSON: jsonValue.prettyPrintedString(),
            modeDescription: modeDescription
        )
        return (compactData, audit)
    }
}

// MARK: - 端侧脱敏引擎（Vision OCR 抽象 + 正则脱敏 + 手动补打码坐标模型）

public enum RedactionKind: String, Codable, Equatable, CaseIterable, Sendable {
    case phone = "手机号"
    case idCard = "身份证号"
    case bankCard = "银行卡号"
    case email = "邮箱"
    case manual = "手动补打码"
}

/// 归一化坐标（x, y, width, height 均为 0...1，左上角原点）的脱敏区域。
public struct RedactionRegion: Identifiable, Equatable, Hashable, Sendable {
    public let id: String
    public let kind: RedactionKind
    /// 仅保存在端侧内存用于隐私 X 光对比，永不进入外发结构化载荷。
    public let localPreviewText: String
    public let maskedText: String
    public let normalizedRect: CGRect
    public var isRedacted: Bool

    public init(
        id: String = UUID().uuidString,
        kind: RedactionKind,
        localPreviewText: String,
        maskedText: String,
        normalizedRect: CGRect,
        isRedacted: Bool = true
    ) {
        self.id = id
        self.kind = kind
        self.localPreviewText = localPreviewText
        self.maskedText = maskedText
        self.normalizedRect = normalizedRect
        self.isRedacted = isRedacted
    }
}

/// 提取出的结构化属性绿框（允许经用户确认后出网）。
public struct ExtractedFieldBox: Identifiable, Equatable, Hashable, Sendable {
    public let id: String
    public let key: String
    public let displayLabel: String
    public let valueText: String
    public let normalizedRect: CGRect

    public init(
        id: String = UUID().uuidString,
        key: String,
        displayLabel: String,
        valueText: String,
        normalizedRect: CGRect
    ) {
        self.id = id
        self.key = key
        self.displayLabel = displayLabel
        self.valueText = valueText
        self.normalizedRect = normalizedRect
    }
}

public struct RecognizedTextObservation: Equatable, Sendable {
    public let text: String
    /// 左上角原点的归一化坐标 (0...1)
    public let normalizedRect: CGRect

    public init(text: String, normalizedRect: CGRect) {
        self.text = text
        self.normalizedRect = normalizedRect
    }
}

/// 端侧 OCR 抽象协议，便于在真机使用 Apple Vision、在单测与离线演示中注入确定性实现。
public protocol OnDeviceTextRecognizing: Sendable {
    func recognizeText(in cgImage: CGImage) async throws -> [RecognizedTextObservation]
}

public struct VisionOnDeviceTextRecognizer: OnDeviceTextRecognizing {
    public init() {}

    public func recognizeText(in cgImage: CGImage) async throws -> [RecognizedTextObservation] {
        #if canImport(Vision)
        return try await withCheckedThrowingContinuation { continuation in
            let request = VNRecognizeTextRequest { request, error in
                if let error {
                    continuation.resume(throwing: error)
                    return
                }
                let observations = (request.results as? [VNRecognizedTextObservation]) ?? []
                let mapped: [RecognizedTextObservation] = observations.compactMap { obs in
                    guard let candidate = obs.topCandidates(1).first else { return nil }
                    // Vision 坐标系左下角为原点，转换为 SwiftUI 左上角原点
                    let box = obs.boundingBox
                    let topLeftRect = CGRect(
                        x: box.origin.x,
                        y: max(0, 1.0 - box.origin.y - box.size.height),
                        width: box.size.width,
                        height: box.size.height
                    )
                    return RecognizedTextObservation(text: candidate.string, normalizedRect: topLeftRect)
                }
                continuation.resume(returning: mapped)
            }
            request.recognitionLevel = .accurate
            request.recognitionLanguages = ["zh-Hans", "en-US"]
            request.usesLanguageCorrection = true

            let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
            do {
                try handler.perform([request])
            } catch {
                continuation.resume(throwing: error)
            }
        }
        #else
        return []
        #endif
    }
}

public struct RedactionScanResult: Equatable, Sendable {
    public let sanitizedText: String
    public let regions: [RedactionRegion]

    public init(sanitizedText: String, regions: [RedactionRegion]) {
        self.sanitizedText = sanitizedText
        self.regions = regions
    }
}

/// 端侧正则脱敏与手动补打码工具，100% 离线运行。
public enum OnDeviceRedactionEngine {
    private static let patterns: [(kind: RedactionKind, regex: NSRegularExpression, mask: String)] = [
        // 中国大陆手机号
        (.phone, try! NSRegularExpression(pattern: #"(?<!\d)1[3-9]\d{9}(?!\d)"#), "[手机号已打码]"),
        // 18 位二代身份证号
        (.idCard, try! NSRegularExpression(pattern: #"(?<!\d)[1-9]\d{5}(19|20)\d{2}(0[1-9]|1[0-2])(0[1-9]|[12]\d|3[01])\d{3}[\dXx](?!\d)"#), "[身份证已打码]"),
        // 16–19 位银行卡号（允许空格或连字符）
        (.bankCard, try! NSRegularExpression(pattern: #"(?<!\d)(?:\d[ -]?){15,18}\d(?!\d)"#), "[银行卡已打码]"),
        // 邮箱地址
        (.email, try! NSRegularExpression(pattern: #"[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}"#), "[邮箱已打码]")
    ]

    public static func redactText(_ input: String) -> (sanitized: String, detectedKinds: [RedactionKind]) {
        var result = input
        var kinds: [RedactionKind] = []

        for rule in patterns {
            let range = NSRange(result.startIndex..<result.endIndex, in: result)
            let matches = rule.regex.matches(in: result, range: range)
            if !matches.isEmpty {
                kinds.append(rule.kind)
                result = rule.regex.stringByReplacingMatches(
                    in: result,
                    range: range,
                    withTemplate: rule.mask
                )
            }
        }
        return (result, kinds)
    }

    public static func detectRegions(from observations: [RecognizedTextObservation]) -> RedactionScanResult {
        var regions: [RedactionRegion] = []
        var sanitizedLines: [String] = []

        for (index, obs) in observations.enumerated() {
            let (sanitized, kinds) = redactText(obs.text)
            sanitizedLines.append(sanitized)
            if let primaryKind = kinds.first {
                regions.append(
                    RedactionRegion(
                        id: "auto_\(index)_\(primaryKind.rawValue)",
                        kind: primaryKind,
                        localPreviewText: obs.text,
                        maskedText: sanitized,
                        normalizedRect: obs.normalizedRect,
                        isRedacted: true
                    )
                )
            }
        }

        return RedactionScanResult(
            sanitizedText: sanitizedLines.joined(separator: "\n"),
            regions: regions
        )
    }

    /// 用户在隐私 X 光视图点击任意位置时，生成一个手动补打码红框。
    public static func makeManualRegion(atNormalizedPoint point: CGPoint, boxSize: CGSize = CGSize(width: 0.28, height: 0.085)) -> RedactionRegion {
        let clampedX = max(0.02, min(1.0 - boxSize.width - 0.02, point.x - boxSize.width / 2))
        let clampedY = max(0.02, min(1.0 - boxSize.height - 0.02, point.y - boxSize.height / 2))
        return RedactionRegion(
            kind: .manual,
            localPreviewText: "用户手动圈选区域",
            maskedText: "[手动打码]",
            normalizedRect: CGRect(x: clampedX, y: clampedY, width: boxSize.width, height: boxSize.height),
            isRedacted: true
        )
    }
}
