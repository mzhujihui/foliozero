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
}
