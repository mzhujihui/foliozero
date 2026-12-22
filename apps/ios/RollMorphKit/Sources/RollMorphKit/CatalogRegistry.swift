import Foundation

/// iOS 端 A2UI 1.0 组件目录单一注册表。
/// 必须与 `spec/a2ui-catalog.v1.json` 保持 1:1 严格一致，供跨端差集门禁自动校验。
public enum CatalogRegistry {
    public static let catalogId = "rollmorph.catalog.v1"
    public static let a2uiVersion = "1.0"

    public static let a2uiPrimitives: [String] = [
        "Stack",
        "Text",
        "Metric",
        "Badge",
        "ButtonBar",
        "Chart"
    ]

    public static let a2uiDomainComponents: [String] = [
        "WeightSliderGroup",
        "RankedSwipeList",
        "LocalAssetGrid"
    ]

    public static let hostChromeExcluded: [String] = [
        "PrivacyShieldHUD",
        "ReasoningDrawer",
        "SpeechSummaryBar",
        "DestructiveConfirmSheet",
        "FallbackErrorCard"
    ]

    public static let allAllowedCatalogComponents: Set<String> = Set(a2uiPrimitives + a2uiDomainComponents)
    public static let hostChromeSet: Set<String> = Set(hostChromeExcluded)

    public static let requiredPropsByComponent: [String: [String]] = [
        "Stack": ["axis", "children"],
        "Text": ["text"],
        "Metric": ["label", "value"],
        "Badge": ["label"],
        "ButtonBar": ["actions"],
        "Chart": ["chartType", "itemsPath", "scorePath"],
        "WeightSliderGroup": ["weightsPath", "dimensionsPath", "scoringPath"],
        "RankedSwipeList": ["itemsPath", "scoringPath", "weightsPath"],
        "LocalAssetGrid": ["itemsPath", "selectionPath"]
    ]

    public enum ValidationResult: Equatable, Sendable {
        case allowed
        case hostChromeForbidden(String)
        case unknownComponent(String)
        case missingRequiredProp(component: String, prop: String)

        public var errorCode: String? {
            switch self {
            case .allowed:
                return nil
            case .hostChromeForbidden(let name):
                return "HOST_CHROME_FORBIDDEN_IN_CATALOG:\(name)"
            case .unknownComponent(let name):
                return "UNKNOWN_A2UI_COMPONENT:\(name)"
            case .missingRequiredProp(let component, let prop):
                return "MISSING_REQUIRED_PROP:\(component).\(prop)"
            }
        }
    }

    public static func validate(componentName: String, props: [String: JSONValue]) -> ValidationResult {
        if hostChromeSet.contains(componentName) {
            return .hostChromeForbidden(componentName)
        }
        guard let requiredProps = requiredPropsByComponent[componentName],
              allAllowedCatalogComponents.contains(componentName) else {
            return .unknownComponent(componentName)
        }
        for req in requiredProps {
            if props[req] == nil {
                return .missingRequiredProp(component: componentName, prop: req)
            }
        }
        return .allowed
    }
}
