import XCTest
@testable import RollMorphKit

final class CatalogRegistryTests: XCTestCase {
    private func repoRootURL() -> URL {
        // .../apps/ios/RollMorphKit/Tests/RollMorphKitTests/CatalogRegistryTests.swift -> repo root
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent() // RollMorphKitTests
            .deletingLastPathComponent() // Tests
            .deletingLastPathComponent() // RollMorphKit
            .deletingLastPathComponent() // ios
            .deletingLastPathComponent() // apps
            .deletingLastPathComponent() // repo root
    }

    func testRegistryMatchesSpecCatalogOneToOne() throws {
        let specURL = repoRootURL().appendingPathComponent("spec/a2ui-catalog.v1.json")
        let data = try Data(contentsOf: specURL)
        let json = try JSONValue.decodeFromData(data)

        guard let obj = json.objectValue,
              let catalogId = obj["catalogId"]?.stringValue,
              let primitives = obj["primitives"]?.objectValue,
              let domainComponents = obj["domainComponents"]?.objectValue,
              let hostChrome = obj["hostChromeExcludedFromCatalog"]?.arrayValue else {
            XCTFail("Failed to parse spec/a2ui-catalog.v1.json")
            return
        }

        XCTAssertEqual(CatalogRegistry.catalogId, catalogId)
        XCTAssertEqual(Set(CatalogRegistry.a2uiPrimitives), Set(primitives.keys))
        XCTAssertEqual(CatalogRegistry.a2uiPrimitives.count, 6)

        XCTAssertEqual(Set(CatalogRegistry.a2uiDomainComponents), Set(domainComponents.keys))
        XCTAssertEqual(CatalogRegistry.a2uiDomainComponents.count, 3)

        let specHostChromeNames = hostChrome.compactMap { $0.objectValue?["name"]?.stringValue }
        XCTAssertEqual(Set(CatalogRegistry.hostChromeExcluded), Set(specHostChromeNames))
        XCTAssertEqual(CatalogRegistry.hostChromeExcluded.count, 5)

        // 三层完全互斥：Host Chrome 绝不能泄露进模型 Catalog
        XCTAssertTrue(CatalogRegistry.hostChromeSet.isDisjoint(with: CatalogRegistry.allAllowedCatalogComponents))

        // 必填属性表与 spec 1:1 一致
        for (compName, defVal) in primitives.merging(domainComponents, uniquingKeysWith: { a, _ in a }) {
            let specReq = defVal.objectValue?["requiredProps"]?.arrayValue?.compactMap(\.stringValue) ?? []
            XCTAssertEqual(Set(CatalogRegistry.requiredPropsByComponent[compName] ?? []), Set(specReq), "Required props mismatch for \(compName)")
        }
    }

    func testValidationRejectsHostChromeAndUnknownAndMissingProps() {
        XCTAssertEqual(
            CatalogRegistry.validate(componentName: "DestructiveConfirmSheet", props: [:]),
            .hostChromeForbidden("DestructiveConfirmSheet")
        )
        XCTAssertEqual(
            CatalogRegistry.validate(componentName: "ArbitraryHtmlWebView", props: [:]),
            .unknownComponent("ArbitraryHtmlWebView")
        )
        XCTAssertEqual(
            CatalogRegistry.validate(componentName: "Stack", props: ["axis": .string("vertical")]),
            .missingRequiredProp(component: "Stack", prop: "children")
        )
        XCTAssertEqual(
            CatalogRegistry.validate(
                componentName: "Stack",
                props: ["axis": .string("vertical"), "children": .array([])]
            ),
            .allowed
        )
    }
}
