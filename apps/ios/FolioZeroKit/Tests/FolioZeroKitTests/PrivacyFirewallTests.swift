import XCTest
@testable import FolioZeroKit

final class PrivacyFirewallTests: XCTestCase {
    func testValidKyotoPayloadPassesWithZeroRawImageBytes() {
        let payload = OutboundPrivacyPayload(
            tripId: BuiltInFixtures.tripId,
            userConfirmedAudit: true,
            editorialGoal: "整理京都胶片画册",
            narrativeStyle: .editorialClassic,
            frames: BuiltInFixtures.kyotoFrames()
        )
        let report = PrivacyFirewall.inspectOutboundPayload(payload)
        XCTAssertTrue(report.isAllowed, "Expected valid payload, got violations: \(report.violations)")
        XCTAssertEqual(report.rawImageBytes, 0)
        XCTAssertGreaterThan(report.structuredPayloadBytes, 200)
        XCTAssertEqual(report.eligibleFrameCount, 4)
        XCTAssertEqual(report.culledFrameCount, 2)
    }

    func testBlocksBase64ImageSmugglingAndRawGPS() {
        let report = PrivacyFirewall.inspectJSONValue(BuiltInFixtures.maliciousPrivacyJSON())
        XCTAssertFalse(report.isAllowed)
        XCTAssertTrue(report.violations.contains(where: { $0.hasPrefix("FORBIDDEN_IMAGE_OR_RAW_CONTENT") }))
        XCTAssertTrue(report.violations.contains(where: { $0.hasPrefix("FORBIDDEN_GPS_COORDINATES") }))
    }

    func testBlocksNonOpaqueFileAssetTokenAndUnconfirmedAudit() {
        var badFrame = BuiltInFixtures.kyotoFrames()[0]
        badFrame.assetToken = "file:///var/mobile/Media/DCIM/100APPLE/IMG_0042.HEIC"
        let payload = OutboundPrivacyPayload(
            tripId: "chaos_01",
            userConfirmedAudit: false,
            frames: [badFrame]
        )
        let report = PrivacyFirewall.inspectOutboundPayload(payload)
        XCTAssertFalse(report.isAllowed)
        XCTAssertTrue(report.violations.contains(where: { $0.hasPrefix("INVALID_ASSET_TOKEN") }))
        XCTAssertTrue(report.violations.contains("AUDIT_NOT_CONFIRMED"))
    }

    func testBlocksUpstreamFullDataModelRoundTrip() {
        let maliciousAction: JSONValue = .object([
            "threadId": .string("thread_kyoto_citywalk_01"),
            "surfaceId": .string("surf_kyoto_citywalk_01"),
            "actionId": .string("relayout_narrative"),
            "sendDataModel": .object(["frames": .array([])]),
        ])
        let errors = PrivacyFirewall.validateUpstreamAction(maliciousAction)
        XCTAssertTrue(errors.contains("FULL_DATA_MODEL_ROUNDTRIP_FORBIDDEN"))
    }

    func testBlocksPIIAndGPSInAmbientKeywordsAndNarrativeAnchor() {
        var phoneFrame = BuiltInFixtures.kyotoFrames()[0]
        phoneFrame.ambientKeywords = ["Coffee", "13800138000", "owner@cafe.jp", "https://secret.example.com"]
        let phonePayload = OutboundPrivacyPayload(
            tripId: "chaos_ambient_pii",
            userConfirmedAudit: true,
            narrativeAnchor: "京都建筑散步 35.0037, 135.7785",
            frames: [phoneFrame]
        )
        let report = PrivacyFirewall.inspectOutboundPayload(phonePayload)
        XCTAssertFalse(report.isAllowed)
        XCTAssertTrue(report.violations.contains(where: { $0.hasPrefix("FORBIDDEN_PII_OR_RAW_OCR:ambientKeywords") }))
        XCTAssertTrue(report.violations.contains(where: { $0.hasPrefix("FORBIDDEN_GPS_COORDINATES:narrativeAnchor") }))

        // Verify ID number and base64 in ambientKeywords are also blocked
        var idFrame = BuiltInFixtures.kyotoFrames()[0]
        idFrame.ambientKeywords = ["11010119900101123X"]
        let idReport = PrivacyFirewall.inspectOutboundPayload(
            OutboundPrivacyPayload(tripId: "chaos_id_01", userConfirmedAudit: true, frames: [idFrame])
        )
        XCTAssertFalse(idReport.isAllowed)
        XCTAssertTrue(idReport.violations.contains(where: { $0.hasPrefix("FORBIDDEN_PII_OR_RAW_OCR:ambientKeywords") }))

        // Verify on-device OCR sanitizer strips PII/URL/GPS and caps at 4 clean short words
        let sanitized = PrivacyFirewall.sanitizeAmbientKeywords([
            "Coffee",
            "Call 13800138000",
            "Gallery | Roastery",
            "visit https://example.com",
            "owner@shop.jp",
            "35.0037, 135.7785",
            "Museum",
            "Bookshop",
            "ExtraWord",
        ])
        XCTAssertEqual(sanitized, ["Coffee", "Gallery", "Roastery", "Museum"])
    }

    func testRelayoutActionValidationBlocksUnconfirmedAndPII() {
        let unconfirmed = PrivacyFirewall.encodeAndValidateRelayoutAction(
            threadId: "thread_1",
            surfaceId: "surf_1",
            prompt: "改成极简留白风",
            userConfirmed: false
        )
        XCTAssertNil(unconfirmed.data)
        XCTAssertTrue(unconfirmed.violations.contains("AUDIT_NOT_CONFIRMED"))

        let withPii = PrivacyFirewall.encodeAndValidateRelayoutAction(
            threadId: "thread_1",
            surfaceId: "surf_1",
            prompt: "联系 13800138000 改为留白风",
            userConfirmed: true
        )
        XCTAssertNil(withPii.data)
        XCTAssertTrue(withPii.violations.contains(where: { $0.hasPrefix("FORBIDDEN_PII_OR_RAW_OCR") }))

        let valid = PrivacyFirewall.encodeAndValidateRelayoutAction(
            threadId: "thread_1",
            surfaceId: "surf_1",
            prompt: "改成极简留白风",
            userConfirmed: true
        )
        XCTAssertNotNil(valid.data)
        XCTAssertTrue(valid.violations.isEmpty)
    }
}
