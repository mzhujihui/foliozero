import Foundation

/// iOS-side A2UI v1.0 Editorial Component Catalog Registry.
/// Must stay 100% synchronized with spec/a2ui-catalog.v1.json (enforced by scripts/checks/validate-spec.mjs).
public enum CatalogRegistry {
    public static let catalogId = "foliozero.editorial.v1"
    public static let a2uiVersion = "1.0"
    public static let a2uiNamespace = "foliozero.a2ui.v1"
    public static let reasoningNamespace = "foliozero.reasoning.v1"

    public static let a2uiEditorialComponents: Set<String> = [
        "HeroSpread",
        "SplitSpread",
        "FilmStrip",
        "PaletteStrip",
        "EditorialNote",
        "GradeStrategyCard",
        "SectionDivider",
    ]

    public static let hostChromeExcluded: Set<String> = [
        "PrivacyAuditSheet",
        "DarkroomGradingDeck",
        "StrategySuggestionBar",
        "LocalCullBasket",
        "FallbackErrorCard",
    ]

    public static let allowedEnvelopeMessages: Set<String> = [
        "createSurface",
        "updateComponents",
        "updateDataModel",
        "deleteSurface",
    ]

    public static let legacyEnvelopeMessages: Set<String> = [
        "beginRendering",
        "surfaceUpdate",
        "dataModelUpdate",
    ]

    public static let requiredPropsByComponent: [String: [String]] = [
        "HeroSpread": ["title", "assetToken"],
        "SplitSpread": ["layout", "items"],
        "FilmStrip": ["itemsPath"],
        "PaletteStrip": ["palettePath"],
        "EditorialNote": ["body"],
        "GradeStrategyCard": ["strategyPath"],
        "SectionDivider": ["label"],
    ]

    public static func isAllowedEditorialComponent(_ name: String) -> Bool {
        a2uiEditorialComponents.contains(name) && !hostChromeExcluded.contains(name)
    }

    public static func isHostChrome(_ name: String) -> Bool {
        hostChromeExcluded.contains(name)
    }

    public static func missingRequiredProps(for componentName: String, props: [String: JSONValue]) -> [String] {
        guard let required = requiredPropsByComponent[componentName] else { return [] }
        return required.filter { props[$0] == nil }
    }
}
