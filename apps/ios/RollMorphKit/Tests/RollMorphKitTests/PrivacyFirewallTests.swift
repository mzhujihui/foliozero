import XCTest
import CoreGraphics
@testable import RollMorphKit

final class PrivacyFirewallTests: XCTestCase {
    private func repoRootURL() -> URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
    }

    func testGoldenPayloadsPassFirewallWithZeroRawImageBytes() throws {
        for rel in [
            "fixtures/golden/compare-hotels-input.json",
            "fixtures/golden/cull-burst-input.json"
        ] {
            let url = repoRootURL().appendingPathComponent(rel)
            let data = try Data(contentsOf: url)
            let violations = PrivacyFirewall.validate(rawJSONData: data)
            XCTAssertTrue(violations.isEmpty, "Expected golden fixture \(rel) to pass, got: \(violations)")

            let decoded = try JSONDecoder().decode(OutboundPrivacyPayload.self, from: data)
            let prepared = try PrivacyFirewall.prepareAuthorizedOutboundData(payload: decoded)
            XCTAssertEqual(prepared.audit.rawImageBytes, 0)
            XCTAssertGreaterThan(prepared.audit.structuredPayloadBytes, 0)
            XCTAssertEqual(prepared.audit.itemCount, decoded.items.count)
        }
    }

    func testAllFourChaosPrivacyViolationsAreBlockedDeterministically() throws {
        let url = repoRootURL().appendingPathComponent("fixtures/chaos/malformed-and-privacy-violations.json")
        let data = try Data(contentsOf: url)
        let root = try JSONValue.decodeFromData(data)
        let cases = try XCTUnwrap(root.objectValue?["privacyViolations"]?.arrayValue)
        XCTAssertEqual(cases.count, 4)

        for entry in cases {
            let name = try XCTUnwrap(entry.objectValue?["name"]?.stringValue)
            let expectedError = try XCTUnwrap(entry.objectValue?["expectedError"]?.stringValue)
            let payload = try XCTUnwrap(entry.objectValue?["payload"])

            let violations = PrivacyFirewall.validate(jsonValue: payload)
            let codes = violations.map(\.code)
            XCTAssertTrue(
                codes.contains(where: { $0.hasPrefix(expectedError) }),
                "Chaos privacy case '\(name)' expected '\(expectedError)', got: \(codes)"
            )
        }
    }

    func testRawBinaryImageMagicBytesAreRejectedAtSendLayer() {
        let pngHeader = Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])
        let jpegHeader = Data([0xFF, 0xD8, 0xFF, 0xE0, 0x00, 0x10])

        XCTAssertEqual(PrivacyFirewall.validate(rawJSONData: pngHeader), [.forbiddenImageOrRawContent])
        XCTAssertEqual(PrivacyFirewall.validate(rawJSONData: jpegHeader), [.forbiddenImageOrRawContent])
    }

    func testPrepareAuthorizedOutboundThrowsWhenRedactionUnconfirmedOrSmuggled() {
        let unconfirmed = OutboundPrivacyPayload(
            batchId: "batch_test_01",
            modeHint: .compareScreenshots,
            userConfirmedRedaction: false,
            items: [
                OutboundPrivacyItem(assetToken: "asset://batch_test_01/a", label: "A", attributes: ["price": .number(100)]),
                OutboundPrivacyItem(assetToken: "asset://batch_test_01/b", label: "B", attributes: ["price": .number(200)])
            ]
        )
        XCTAssertThrowsError(try PrivacyFirewall.prepareAuthorizedOutboundData(payload: unconfirmed)) { error in
            guard let fwError = error as? PrivacyFirewallError else {
                XCTFail("Expected PrivacyFirewallError")
                return
            }
            XCTAssertTrue(fwError.violations.contains(.redactionNotConfirmed))
        }

        let base64Smuggle = OutboundPrivacyPayload(
            batchId: "batch_test_02",
            modeHint: .compareScreenshots,
            userConfirmedRedaction: true,
            items: [
                OutboundPrivacyItem(
                    assetToken: "asset://batch_test_02/a",
                    label: "A",
                    attributes: ["preview": .string("data:image/jpeg;base64,/9j/4AAQSkZJRg==")]
                ),
                OutboundPrivacyItem(assetToken: "asset://batch_test_02/b", label: "B", attributes: ["price": .number(200)])
            ]
        )
        XCTAssertThrowsError(try PrivacyFirewall.prepareAuthorizedOutboundData(payload: base64Smuggle)) { error in
            guard let fwError = error as? PrivacyFirewallError else {
                XCTFail("Expected PrivacyFirewallError")
                return
            }
            XCTAssertTrue(fwError.violations.contains(.forbiddenImageOrRawContent))
        }
    }

    func testOnDevicePIIRedactionCoversPhoneIdCardBankCardEmailAndManualRegions() {
        let raw = "联系手机 13800138000，身份证 330106199205184321，卡号 6222 0202 0001 2345 678，邮箱 user@example.com"
        let (sanitized, kinds) = OnDeviceRedactionEngine.redactText(raw)

        XCTAssertFalse(sanitized.contains("13800138000"))
        XCTAssertFalse(sanitized.contains("330106199205184321"))
        XCTAssertFalse(sanitized.contains("6222 0202 0001 2345 678"))
        XCTAssertFalse(sanitized.contains("user@example.com"))
        XCTAssertEqual(Set(kinds), Set([.phone, .idCard, .bankCard, .email]))

        let manual = OnDeviceRedactionEngine.makeManualRegion(atNormalizedPoint: CGPoint(x: 0.5, y: 0.5))
        XCTAssertEqual(manual.kind, .manual)
        XCTAssertTrue(manual.isRedacted)
        XCTAssertTrue(manual.normalizedRect.contains(CGPoint(x: 0.5, y: 0.5)))
    }
}
