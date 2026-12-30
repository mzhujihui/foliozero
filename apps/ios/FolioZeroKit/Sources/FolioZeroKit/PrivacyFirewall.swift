import CryptoKit
import Foundation

/// Single-use cryptographic consent bound to exact wire JSON bytes, target host, and actionId.
/// Any local edit (adding photos, changing cover, adjusting color) changes the wire bytes and invalidates old grants.
public struct ConsentGrant: Codable, Sendable, Equatable {
    public let host: String
    public let actionId: String
    public let wireDigest: String
    public let payloadBytes: Int
    public let frameCount: Int
    public let grantedAt: Date

    public init(
        host: String,
        actionId: String,
        wireDigest: String,
        payloadBytes: Int,
        frameCount: Int,
        grantedAt: Date = Date()
    ) {
        self.host = host
        self.actionId = actionId
        self.wireDigest = wireDigest
        self.payloadBytes = payloadBytes
        self.frameCount = frameCount
        self.grantedAt = grantedAt
    }
}

/// Outbound privacy audit summary proving 0-byte raw image transmission.
public struct PrivacyAuditReport: Sendable, Equatable {
    public let isAllowed: Bool
    public let rawImageBytes: Int
    public let structuredPayloadBytes: Int
    public let eligibleFrameCount: Int
    public let culledFrameCount: Int
    public let violations: [String]
    public let auditedAt: Date

    public init(
        isAllowed: Bool,
        rawImageBytes: Int = 0,
        structuredPayloadBytes: Int,
        eligibleFrameCount: Int,
        culledFrameCount: Int,
        violations: [String],
        auditedAt: Date = Date()
    ) {
        self.isAllowed = isAllowed
        self.rawImageBytes = rawImageBytes
        self.structuredPayloadBytes = structuredPayloadBytes
        self.eligibleFrameCount = eligibleFrameCount
        self.culledFrameCount = culledFrameCount
        self.violations = violations
        self.auditedAt = auditedAt
    }

    public var formattedPayloadSize: String {
        if structuredPayloadBytes < 1024 {
            return "\(structuredPayloadBytes) B"
        }
        let kb = Double(structuredPayloadBytes) / 1024.0
        return String(format: "%.2f KB", kb)
    }

    public var totalFrameCount: Int {
        eligibleFrameCount + culledFrameCount
    }

    /// Separates missing user consent from genuine privacy/schema violations.
    public var nonConsentViolations: [String] {
        violations.filter { $0 != "AUDIT_NOT_CONFIRMED" }
    }

    public var hasPrivacyViolation: Bool {
        !nonConsentViolations.isEmpty
    }

    /// True when the only frame-list issue is local photo count being 0 (empty home) or > 60 (local-only batch cap).
    public var isFrameCountOutOfRangeViolation: Bool {
        violations.contains("INVALID_FRAMES_COUNT")
    }

    /// Genuine privacy/schema violations excluding missing user consent and local frame-count bounds (0 or > 60).
    public var contentPrivacyViolations: [String] {
        nonConsentViolations.filter { $0 != "INVALID_FRAMES_COUNT" }
    }

    /// True only when real sensitive/forbidden fields or invalid schema payloads are detected.
    public var hasContentPrivacyViolation: Bool {
        !contentPrivacyViolations.isEmpty
    }

    public var isMissingConsentOnly: Bool {
        !isAllowed && nonConsentViolations.isEmpty && violations.contains("AUDIT_NOT_CONFIRMED")
    }
}

/// Host-enforced Zero-Raw-Image Privacy Firewall aligned with spec/privacy-payload.schema.json.
public enum PrivacyFirewall {
    public static let maxFramesCount: Int = 60
    public static let assetTokenPattern = "^asset://[a-z0-9_-]+/[a-z0-9_-]+$"
    public static let tripIdPattern = "^[a-z0-9_-]{3,40}$"
    public static let clusterIdPattern = "^[a-z0-9_-]{1,32}$"
    public static let hexColorPattern = "^#[0-9A-Fa-f]{6}$"

    private static let forbiddenImageKeys: Set<String> = [
        "rawImage", "imageBytes", "imageBase64", "base64", "pixelBuffer",
    ]
    private static let forbiddenGpsKeys: Set<String> = [
        "lat", "lng", "latitude", "longitude", "gps", "coordinates", "exactLocation",
    ]
    private static let forbiddenPiiKeys: Set<String> = [
        "phone", "email", "idNumber", "rawOcrText",
        "localIdentifier", "phAssetId", "phAssetLocalIdentifier", "photoLibraryId",
    ]

    private static let allowedPayloadKeys: Set<String> = [
        "tripId", "userConfirmedAudit", "editorialGoal", "narrativeAnchor", "narrativeStyle", "frames",
    ]
    private static let allowedFrameKeys: Set<String> = [
        "assetToken", "aspectRatio", "orientation", "aestheticsScore", "sharpnessScore",
        "sceneCategory", "semanticTags", "dominantPalette", "saliencyBox", "clusterId",
        "isCulled", "cullReason", "relativeStopLabel", "capturedTimeBucket", "locked", "manualGrade",
        "toneProfile", "subjectCoverage", "containsPortrait", "ambientKeywords", "localCaption",
        "negativeSpaceZones", "supportsPersonMatte", "containsPet", "groupScale", "headroomRatio",
    ]
    private static let allowedSaliencyKeys: Set<String> = ["x", "y", "width", "height"]
    private static let allowedGradeKeys: Set<String> = ["tempDeltaK", "contrast", "fade", "grain", "exposureEv"]
    private static let allowedToneProfileKeys: Set<String> = ["highlightRatio", "midtoneRatio", "shadowRatio", "keyMood"]
    private static let allowedToneKeyMoods: Set<String> = ["high_key", "balanced", "low_key", "high_contrast"]
    private static let allowedNegativeSpaceZones: Set<String> = [
        "top_left", "top_center", "top_right",
        "middle_left", "middle_right",
        "bottom_left", "bottom_center", "bottom_right",
    ]
    private static let allowedGroupScales: Set<String> = ["none", "solo", "duo_trio", "group"]
    private static let allowedOrientations: Set<String> = ["portrait", "landscape", "square"]
    private static let allowedSceneCategories: Set<String> = ["daylight", "golden_hour", "night_scene", "indoor", "portrait"]
    private static let allowedNarrativeStyles: Set<String> = [
        "editorial_classic", "minimal_whitespace", "cinematic_contact", "architectural_zine",
    ]
    private static let allowedUpstreamActions: Set<String> = [
        "lock_cover", "unlock_cover", "apply_manual_grade", "relayout_narrative",
        "relayout_artboard", "relayout_artboard_deck",
        "grade_strategy", "cull_frame", "restore_frame", "stop_run", "undo_grade",
    ]

    private static let piiTextPatterns: [String] = [
        "(?<!\\d)(?:\\+?\\d{1,3}[\\s-]?)?1[3-9]\\d[\\s-]?\\d{4}[\\s-]?\\d{4}(?!\\d)",
        "(?<!\\d)(?:\\+\\d{1,3}[\\s-]?)?\\d{3}[\\s-]\\d{3,4}[\\s-]\\d{4}(?!\\d)",
        "(?<!\\d)\\d{10,15}(?!\\d)",
        "[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\\.[A-Za-z]{2,}",
        "(?<!\\d)\\d{17}[\\dXx](?!\\d)",
        "(?i)https?://\\S+",
        "(?i)\\bwww\\.[A-Za-z0-9.-]+\\.[A-Za-z]{2,}\\b",
        "(?i)\\b[A-Za-z0-9-]+\\.(?:com|cn|net|org|io|dev|app|jp|co|me|gov|edu)(?:/\\S*)?\\b",
        "(?i)[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}/l\\d+/\\d+",
    ]

    private static let gpsTextPatterns: [String] = [
        "(?<!\\d)-?(?:[1-8]?\\d(?:\\.\\d{3,})|90(?:\\.0{3,}))\\s*[,，/\\s]\\s*-?(?:1[0-7]\\d(?:\\.\\d{3,})|[1-9]?\\d(?:\\.\\d{3,})|180(?:\\.0{3,}))(?!\\d)",
        "\\d{1,3}°\\s*\\d{1,2}['′]",
    ]

    private static let longBase64Pattern = "^[A-Za-z0-9+/]{32,}={0,2}$"

    public static func isValidAssetToken(_ token: String) -> Bool {
        matches(token, pattern: assetTokenPattern)
    }

    public static func isValidHexColor(_ hex: String) -> Bool {
        matches(hex, pattern: hexColorPattern)
    }

    public static func containsForbiddenBinary(_ text: String) -> Bool {
        let lowered = text.lowercased()
        if lowered.contains("data:image/")
            || lowered.contains(";base64,")
            || text.hasPrefix("/9j/")
            || text.hasPrefix("iVBORw0KGgo")
        {
            return true
        }
        return matches(text.trimmingCharacters(in: .whitespacesAndNewlines), pattern: longBase64Pattern)
    }

    public static func containsForbiddenGPS(_ text: String) -> Bool {
        gpsTextPatterns.contains { matches(text, pattern: $0) }
    }

    public static func containsForbiddenPII(_ text: String) -> Bool {
        piiTextPatterns.contains { matches(text, pattern: $0) }
    }

    /// Audits an optional user-authored text field (such as narrativeAnchor or localCaption) and returns violation codes.
    public static func validateSensitiveText(_ text: String, fieldLabel: String, maxLength: Int) -> [String] {
        var errors: [String] = []
        if containsForbiddenBinary(text) {
            errors.append("FORBIDDEN_IMAGE_OR_RAW_CONTENT")
        }
        if containsForbiddenGPS(text) {
            errors.append("FORBIDDEN_GPS_COORDINATES:\(fieldLabel)")
        }
        if containsForbiddenPII(text) {
            errors.append("FORBIDDEN_PII_OR_RAW_OCR:\(fieldLabel)")
        }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty || text.count > maxLength {
            errors.append("INVALID_\(fieldLabel.uppercased())")
        }
        return deduplicate(errors)
    }

    /// Filters raw on-device OCR signage strings into at most 4 PII-safe public short ambient keywords.
    public static func sanitizeAmbientKeywords(_ rawCandidates: [String], maxCount: Int = 4) -> [String] {
        guard maxCount > 0 else { return [] }
        var seen = Set<String>()
        var result: [String] = []
        let trimChars = CharacterSet.whitespacesAndNewlines
            .union(.punctuationCharacters)
            .union(.symbols)

        for raw in rawCandidates {
            let trimmedLine = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmedLine.isEmpty else { continue }
            // Drop the entire OCR line immediately if it contains any PII, URL, GPS, or base64 content
            if containsForbiddenBinary(trimmedLine)
                || containsForbiddenGPS(trimmedLine)
                || containsForbiddenPII(trimmedLine)
            {
                continue
            }

            let tokens = trimmedLine.split(whereSeparator: { $0.isWhitespace || $0 == "|" || $0 == "·" || $0 == "/" })
            for tokenSub in tokens {
                let candidate = String(tokenSub).trimmingCharacters(in: trimChars)
                guard candidate.count >= 2, candidate.count <= 24 else { continue }
                // Skip pure numbers or codes without letters/ideographs
                guard candidate.unicodeScalars.contains(where: { CharacterSet.letters.contains($0) }) else {
                    continue
                }
                if containsForbiddenBinary(candidate)
                    || containsForbiddenGPS(candidate)
                    || containsForbiddenPII(candidate)
                {
                    continue
                }
                let dedupKey = candidate.lowercased()
                if seen.insert(dedupKey).inserted {
                    result.append(candidate)
                    if result.count >= maxCount {
                        return result
                    }
                }
            }
        }
        return result
    }

    public static func inspectOutboundPayload(_ payload: OutboundPrivacyPayload) -> PrivacyAuditReport {
        encodeAndInspectOutboundPayload(payload).report
    }

    // MARK: - Single-Use Byte-Bound ConsentGrant (SHA-256)

    /// Computes SHA256(host || "|" || actionId || "|" || exactWireJSONBytes) as lowercase hex.
    public static func computeConsentDigest(host: String, actionId: String, wireData: Data) -> String {
        var hasher = SHA256()
        hasher.update(data: Data("\(host)|\(actionId)|".utf8))
        hasher.update(data: wireData)
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }

    /// Issues a single-use cryptographic ConsentGrant bound to the exact serialized wire bytes.
    public static func issueConsentGrant(
        host: String,
        actionId: String,
        wireData: Data,
        frameCount: Int
    ) -> ConsentGrant {
        ConsentGrant(
            host: host,
            actionId: actionId,
            wireDigest: computeConsentDigest(host: host, actionId: actionId, wireData: wireData),
            payloadBytes: wireData.count,
            frameCount: frameCount
        )
    }

    /// Verifies that an outbound request holds a matching byte-bound ConsentGrant.
    /// Any local edit changes `wireData` and triggers `CONSENT_DIGEST_MISMATCH`.
    public static func verifyConsentGrant(
        _ grant: ConsentGrant?,
        host: String,
        actionId: String,
        wireData: Data
    ) -> [String] {
        guard let grant else {
            return ["AUDIT_NOT_CONFIRMED"]
        }
        let expected = computeConsentDigest(host: host, actionId: actionId, wireData: wireData)
        if grant.host != host || grant.actionId != actionId || grant.wireDigest != expected {
            return ["CONSENT_DIGEST_MISMATCH"]
        }
        return []
    }

    /// Encodes the payload once and inspects the exact serialized bytes that will be transmitted.
    public static func encodeAndInspectOutboundPayload(_ payload: OutboundPrivacyPayload) -> (data: Data?, report: PrivacyAuditReport) {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        guard let data = try? encoder.encode(payload) else {
            return (
                nil,
                PrivacyAuditReport(
                    isAllowed: false,
                    rawImageBytes: 0,
                    structuredPayloadBytes: 0,
                    eligibleFrameCount: 0,
                    culledFrameCount: 0,
                    violations: ["PAYLOAD_ENCODE_FAILED"]
                )
            )
        }
        return (data, inspectRawJSONData(data))
    }

    /// Encodes and audits an upstream relayout action so the exact inspected bytes are sent on the wire.
    public static func encodeAndValidateRelayoutAction(
        threadId: String,
        surfaceId: String,
        prompt: String,
        actionId: String = "relayout_narrative",
        userConfirmed: Bool = true
    ) -> (data: Data?, violations: [String]) {
        var errors: [String] = []
        if !userConfirmed {
            errors.append("AUDIT_NOT_CONFIRMED")
        }
        errors.append(contentsOf: validateSensitiveText(prompt, fieldLabel: "prompt", maxLength: 200))

        let action = UpstreamUserAction(
            threadId: threadId,
            surfaceId: surfaceId,
            actionId: actionId,
            payload: ["prompt": .string(prompt)]
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        guard let data = try? encoder.encode(action),
              let actionValue = try? JSONDecoder().decode(JSONValue.self, from: data)
        else {
            return (nil, deduplicate(errors + ["ACTION_ENCODE_FAILED"]))
        }
        errors.append(contentsOf: validateUpstreamAction(actionValue))
        scanForbiddenRecursive(actionValue, errors: &errors)
        let finalErrors = deduplicate(errors)
        return (finalErrors.isEmpty ? data : nil, finalErrors)
    }

    public static func inspectRawJSONData(_ data: Data) -> PrivacyAuditReport {
        guard let json = try? JSONDecoder().decode(JSONValue.self, from: data) else {
            return PrivacyAuditReport(
                isAllowed: false,
                rawImageBytes: 0,
                structuredPayloadBytes: data.count,
                eligibleFrameCount: 0,
                culledFrameCount: 0,
                violations: ["INVALID_JSON_PAYLOAD"]
            )
        }
        return inspectJSONValue(json, byteCount: data.count)
    }

    public static func inspectJSONValue(_ value: JSONValue, byteCount: Int? = nil) -> PrivacyAuditReport {
        let size = byteCount ?? ((try? JSONEncoder().encode(value).count) ?? 0)
        var errors: [String] = []

        guard case .object(let root) = value else {
            return PrivacyAuditReport(
                isAllowed: false,
                rawImageBytes: 0,
                structuredPayloadBytes: size,
                eligibleFrameCount: 0,
                culledFrameCount: 0,
                violations: ["INVALID_PAYLOAD_OBJECT"]
            )
        }

        scanForbiddenRecursive(value, errors: &errors)

        for key in root.keys where !allowedPayloadKeys.contains(key) {
            errors.append("UNKNOWN_OR_FORBIDDEN_KEY:\(key)")
        }

        let tripId = root["tripId"]?.stringValue ?? ""
        if !matches(tripId, pattern: tripIdPattern) {
            errors.append("INVALID_TRIP_ID:\(tripId)")
        }

        if root["userConfirmedAudit"]?.boolValue != true {
            errors.append("AUDIT_NOT_CONFIRMED")
        }

        if let style = root["narrativeStyle"]?.stringValue, !allowedNarrativeStyles.contains(style) {
            errors.append("INVALID_NARRATIVE_STYLE:\(style)")
        }

        if let anchorVal = root["narrativeAnchor"], anchorVal != .null {
            if let anchorStr = anchorVal.stringValue {
                errors.append(contentsOf: validateSensitiveText(anchorStr, fieldLabel: "narrativeAnchor", maxLength: 64))
            } else {
                errors.append("INVALID_NARRATIVE_ANCHOR")
            }
        }

        guard let frames = root["frames"]?.arrayValue, !frames.isEmpty, frames.count <= maxFramesCount else {
            errors.append("INVALID_FRAMES_COUNT")
            return PrivacyAuditReport(
                isAllowed: false,
                rawImageBytes: 0,
                structuredPayloadBytes: size,
                eligibleFrameCount: 0,
                culledFrameCount: 0,
                violations: deduplicate(errors)
            )
        }

        var eligible = 0
        var culled = 0

        for item in frames {
            guard case .object(let frame) = item else {
                errors.append("INVALID_FRAME_OBJECT")
                continue
            }

            for key in frame.keys where !allowedFrameKeys.contains(key) {
                errors.append("UNKNOWN_OR_FORBIDDEN_KEY:\(key)")
            }

            let token = frame["assetToken"]?.stringValue ?? ""
            if !isValidAssetToken(token) {
                errors.append("INVALID_ASSET_TOKEN:\(token)")
            }

            if let ratio = frame["aspectRatio"]?.doubleValue {
                if !ratio.isFinite || ratio <= 0 || ratio > 10 {
                    errors.append("INVALID_ASPECT_RATIO:\(ratio)")
                }
            } else {
                errors.append("INVALID_ASPECT_RATIO:missing")
            }

            if let orientation = frame["orientation"]?.stringValue {
                if !allowedOrientations.contains(orientation) {
                    errors.append("INVALID_ORIENTATION:\(orientation)")
                }
            } else {
                errors.append("INVALID_ORIENTATION:missing")
            }

            if let aes = frame["aestheticsScore"]?.doubleValue {
                if aes < 0 || aes > 1 {
                    errors.append("INVALID_AESTHETICS_SCORE:\(aes)")
                }
            } else {
                errors.append("INVALID_AESTHETICS_SCORE:missing")
            }

            if let sharp = frame["sharpnessScore"]?.doubleValue {
                if sharp < 0 || sharp > 1 {
                    errors.append("INVALID_SHARPNESS_SCORE:\(sharp)")
                }
            } else {
                errors.append("INVALID_SHARPNESS_SCORE:missing")
            }

            if let scene = frame["sceneCategory"]?.stringValue {
                if !allowedSceneCategories.contains(scene) {
                    errors.append("INVALID_SCENE_CATEGORY:\(scene)")
                }
            } else {
                errors.append("INVALID_SCENE_CATEGORY:missing")
            }

            if let tags = frame["semanticTags"]?.arrayValue, !tags.isEmpty, tags.count <= 12 {
                if !tags.allSatisfy({ ($0.stringValue?.isEmpty == false) && ($0.stringValue?.count ?? 0) <= 32 }) {
                    errors.append("INVALID_SEMANTIC_TAGS")
                }
            } else {
                errors.append("INVALID_SEMANTIC_TAGS")
            }

            if let palette = frame["dominantPalette"]?.arrayValue, !palette.isEmpty, palette.count <= 6 {
                if !palette.allSatisfy({ $0.stringValue.map(isValidHexColor) == true }) {
                    errors.append("INVALID_DOMINANT_PALETTE")
                }
            } else {
                errors.append("INVALID_DOMINANT_PALETTE")
            }

            if let box = frame["saliencyBox"]?.objectValue {
                for key in box.keys where !allowedSaliencyKeys.contains(key) {
                    errors.append("UNKNOWN_OR_FORBIDDEN_KEY:saliencyBox.\(key)")
                }
                let x = box["x"]?.doubleValue ?? -1
                let y = box["y"]?.doubleValue ?? -1
                let w = box["width"]?.doubleValue ?? -1
                let h = box["height"]?.doubleValue ?? -1
                if x < 0 || x > 1 || y < 0 || y > 1 || w <= 0 || w > 1 || h <= 0 || h > 1 {
                    errors.append("INVALID_SALIENCY_BOX_BOUNDS")
                }
            } else {
                errors.append("INVALID_SALIENCY_BOX")
            }

            let clusterId = frame["clusterId"]?.stringValue ?? ""
            if !matches(clusterId, pattern: clusterIdPattern) {
                errors.append("INVALID_CLUSTER_ID:\(clusterId)")
            }

            if let isCulled = frame["isCulled"]?.boolValue {
                if isCulled { culled += 1 } else { eligible += 1 }
            } else {
                errors.append("INVALID_IS_CULLED")
            }

            if let stop = frame["relativeStopLabel"]?.stringValue, !stop.isEmpty, stop.count <= 48 {
                // valid
            } else {
                errors.append("INVALID_RELATIVE_STOP_LABEL")
            }

            if let bucket = frame["capturedTimeBucket"]?.stringValue, !bucket.isEmpty, bucket.count <= 32 {
                // valid
            } else {
                errors.append("INVALID_CAPTURED_TIME_BUCKET")
            }

            if frame["locked"]?.boolValue == nil {
                errors.append("INVALID_LOCKED_FLAG")
            }

            if let gradeVal = frame["manualGrade"], gradeVal != .null {
                if let mg = gradeVal.objectValue {
                    for key in mg.keys where !allowedGradeKeys.contains(key) {
                        errors.append("UNKNOWN_OR_FORBIDDEN_KEY:manualGrade.\(key)")
                    }
                    if let temp = mg["tempDeltaK"]?.intValue {
                        if temp < -2000 || temp > 2000 {
                            errors.append("INVALID_MANUAL_GRADE_TEMP")
                        }
                    } else {
                        errors.append("INVALID_MANUAL_GRADE_TEMP")
                    }
                } else {
                    errors.append("INVALID_MANUAL_GRADE")
                }
            }

            if let toneVal = frame["toneProfile"], toneVal != .null {
                if let tp = toneVal.objectValue {
                    for key in tp.keys where !allowedToneProfileKeys.contains(key) {
                        errors.append("UNKNOWN_OR_FORBIDDEN_KEY:toneProfile.\(key)")
                    }
                    let h = tp["highlightRatio"]?.doubleValue ?? -1
                    let m = tp["midtoneRatio"]?.doubleValue ?? -1
                    let s = tp["shadowRatio"]?.doubleValue ?? -1
                    let mood = tp["keyMood"]?.stringValue ?? ""
                    if !h.isFinite || h < 0 || h > 1
                        || !m.isFinite || m < 0 || m > 1
                        || !s.isFinite || s < 0 || s > 1
                        || !allowedToneKeyMoods.contains(mood)
                    {
                        errors.append("INVALID_TONE_PROFILE_VALUES")
                    }
                } else {
                    errors.append("INVALID_TONE_PROFILE")
                }
            }

            if let covVal = frame["subjectCoverage"], covVal != .null {
                if let cov = covVal.doubleValue, cov.isFinite, cov >= 0, cov <= 1 {
                    // valid
                } else {
                    errors.append("INVALID_SUBJECT_COVERAGE")
                }
            }

            if let portraitVal = frame["containsPortrait"], portraitVal != .null {
                if portraitVal.boolValue == nil {
                    errors.append("INVALID_CONTAINS_PORTRAIT")
                }
            }

            if let ambientVal = frame["ambientKeywords"], ambientVal != .null {
                if let list = ambientVal.arrayValue, list.count <= 4 {
                    for item in list {
                        if let kw = item.stringValue {
                            let textErrs = validateSensitiveText(kw, fieldLabel: "ambientKeywords", maxLength: 24)
                            errors.append(contentsOf: textErrs)
                        } else {
                            errors.append("INVALID_AMBIENT_KEYWORDS")
                        }
                    }
                } else {
                    errors.append("INVALID_AMBIENT_KEYWORDS")
                }
            }

            if let captionVal = frame["localCaption"], captionVal != .null {
                if let cap = captionVal.stringValue {
                    errors.append(contentsOf: validateSensitiveText(cap, fieldLabel: "localCaption", maxLength: 80))
                } else {
                    errors.append("INVALID_LOCAL_CAPTION")
                }
            }

            if let negZonesVal = frame["negativeSpaceZones"], negZonesVal != .null {
                if let list = negZonesVal.arrayValue, list.count <= 4,
                   list.allSatisfy({ $0.stringValue.map(allowedNegativeSpaceZones.contains) == true })
                {
                    // valid
                } else {
                    errors.append("INVALID_NEGATIVE_SPACE_ZONES")
                }
            }

            if let matteVal = frame["supportsPersonMatte"], matteVal != .null {
                if matteVal.boolValue == nil {
                    errors.append("INVALID_SUPPORTS_PERSON_MATTE")
                }
            }

            if let petVal = frame["containsPet"], petVal != .null {
                if petVal.boolValue == nil {
                    errors.append("INVALID_CONTAINS_PET")
                }
            }

            if let scaleVal = frame["groupScale"], scaleVal != .null {
                if let scale = scaleVal.stringValue, allowedGroupScales.contains(scale) {
                    // valid
                } else {
                    errors.append("INVALID_GROUP_SCALE")
                }
            }

            if let headroomVal = frame["headroomRatio"], headroomVal != .null {
                if let hr = headroomVal.doubleValue, hr.isFinite, hr >= 0, hr <= 1 {
                    // valid
                } else {
                    errors.append("INVALID_HEADROOM_RATIO")
                }
            }
        }

        let uniqueErrors = deduplicate(errors)
        return PrivacyAuditReport(
            isAllowed: uniqueErrors.isEmpty,
            rawImageBytes: 0,
            structuredPayloadBytes: size,
            eligibleFrameCount: eligible,
            culledFrameCount: culled,
            violations: uniqueErrors
        )
    }

    public static func validateUpstreamAction(_ action: JSONValue) -> [String] {
        guard case .object(let dict) = action else {
            return ["INVALID_ACTION_OBJECT"]
        }
        var errors: [String] = []
        if dict["sendDataModel"] != nil || dict["dataModel"] != nil {
            errors.append("FULL_DATA_MODEL_ROUNDTRIP_FORBIDDEN")
        }
        if dict["threadId"]?.stringValue?.isEmpty != false {
            errors.append("MISSING_THREAD_ID")
        }
        if dict["surfaceId"]?.stringValue?.isEmpty != false {
            errors.append("MISSING_SURFACE_ID")
        }
        let actionId = dict["actionId"]?.stringValue ?? ""
        if !allowedUpstreamActions.contains(actionId) {
            errors.append("UNKNOWN_ACTION_ID:\(actionId)")
        }
        if let ts = dict["timestamp"], ts != .null {
            if let intVal = ts.intValue, intVal >= 0 {
                // valid
            } else {
                errors.append("INVALID_TIMESTAMP_FORMAT")
            }
        }
        return errors
    }

    private static func scanForbiddenRecursive(_ value: JSONValue, errors: inout [String]) {
        switch value {
        case .string(let s):
            if containsForbiddenBinary(s) {
                errors.append("FORBIDDEN_IMAGE_OR_RAW_CONTENT")
            }
        case .array(let arr):
            for item in arr {
                scanForbiddenRecursive(item, errors: &errors)
            }
        case .object(let dict):
            for (k, v) in dict {
                if forbiddenImageKeys.contains(k) {
                    errors.append("FORBIDDEN_IMAGE_OR_RAW_CONTENT:\(k)")
                } else if forbiddenGpsKeys.contains(k) {
                    errors.append("FORBIDDEN_GPS_COORDINATES:\(k)")
                } else if forbiddenPiiKeys.contains(k) {
                    errors.append("FORBIDDEN_PII_OR_RAW_OCR:\(k)")
                }
                scanForbiddenRecursive(v, errors: &errors)
            }
        default:
            break
        }
    }

    private static func matches(_ text: String, pattern: String) -> Bool {
        text.range(of: pattern, options: .regularExpression) != nil
    }

    private static func deduplicate(_ items: [String]) -> [String] {
        var seen = Set<String>()
        return items.filter { seen.insert($0).inserted }
    }
}
