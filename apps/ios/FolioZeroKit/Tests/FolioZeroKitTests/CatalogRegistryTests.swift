import XCTest
@testable import FolioZeroKit

final class CatalogRegistryTests: XCTestCase {
    func testCatalogIdAndExactSevenEditorialComponents() {
        XCTAssertEqual(CatalogRegistry.catalogId, "foliozero.editorial.v1")
        XCTAssertEqual(CatalogRegistry.a2uiVersion, "1.0")
        XCTAssertEqual(CatalogRegistry.a2uiEditorialComponents.count, 7)

        let expected: Set<String> = [
            "HeroSpread",
            "SplitSpread",
            "FilmStrip",
            "PaletteStrip",
            "EditorialNote",
            "GradeStrategyCard",
            "SectionDivider",
        ]
        XCTAssertEqual(CatalogRegistry.a2uiEditorialComponents, expected)
    }

    func testHostChromeDisjointFromCatalog() {
        let expectedHostChrome: Set<String> = [
            "PrivacyAuditSheet",
            "DarkroomGradingDeck",
            "StrategySuggestionBar",
            "LocalCullBasket",
            "FallbackErrorCard",
        ]
        XCTAssertEqual(CatalogRegistry.hostChromeExcluded, expectedHostChrome)
        XCTAssertTrue(CatalogRegistry.a2uiEditorialComponents.isDisjoint(with: CatalogRegistry.hostChromeExcluded))

        for name in expectedHostChrome {
            XCTAssertTrue(CatalogRegistry.isHostChrome(name))
            XCTAssertFalse(CatalogRegistry.isAllowedEditorialComponent(name))
        }
    }

    func testRequiredPropsCheck() {
        let missingHero = CatalogRegistry.missingRequiredProps(for: "HeroSpread", props: ["title": .string("Only Title")])
        XCTAssertEqual(missingHero, ["assetToken"])

        let okHero = CatalogRegistry.missingRequiredProps(
            for: "HeroSpread",
            props: ["title": .string("Cover"), "assetToken": .string("asset://trip_01/f1")]
        )
        XCTAssertTrue(okHero.isEmpty)
    }
}
