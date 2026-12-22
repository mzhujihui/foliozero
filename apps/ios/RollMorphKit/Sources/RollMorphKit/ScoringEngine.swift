import Foundation

public enum ScoringDirection: String, Codable, Equatable, Sendable {
    case higherIsBetter = "higher_is_better"
    case lowerIsBetter = "lower_is_better"
}

public enum HardFilterOperator: String, Codable, Equatable, Sendable {
    case lte
    case gte
    case eq
}

public struct ScoringDimension: Codable, Equatable, Identifiable, Sendable {
    public let key: String
    public let label: String
    public let direction: ScoringDirection
    public let defaultWeight: Double
    public let unit: String?

    public var id: String { key }

    public init(
        key: String,
        label: String,
        direction: ScoringDirection,
        defaultWeight: Double,
        unit: String? = nil
    ) {
        self.key = key
        self.label = label
        self.direction = direction
        self.defaultWeight = defaultWeight
        self.unit = unit
    }
}

public struct HardFilter: Codable, Equatable, Sendable {
    public let key: String
    public let op: HardFilterOperator
    public let value: JSONValue

    public init(key: String, op: HardFilterOperator, value: JSONValue) {
        self.key = key
        self.op = op
        self.value = value
    }
}

public struct ScoringExpression: Codable, Equatable, Sendable {
    public let formula: String
    public let normalization: String?
    public let dimensions: [ScoringDimension]
    public let hardFilters: [HardFilter]?

    public init(
        formula: String = "weighted_sum",
        normalization: String? = "min_max",
        dimensions: [ScoringDimension],
        hardFilters: [HardFilter]? = []
    ) {
        self.formula = formula
        self.normalization = normalization
        self.dimensions = dimensions
        self.hardFilters = hardFilters
    }
}

public struct CandidateItem: Codable, Equatable, Identifiable, Sendable {
    public let id: String
    public let assetToken: String
    public let label: String
    public var eliminated: Bool
    public let attributes: [String: JSONValue]
    public let riskNotes: [String]

    enum CodingKeys: String, CodingKey {
        case id
        case assetToken
        case label
        case eliminated
        case attributes
        case riskNotes
    }

    public init(
        id: String,
        assetToken: String,
        label: String,
        eliminated: Bool = false,
        attributes: [String: JSONValue],
        riskNotes: [String] = []
    ) {
        self.id = id
        self.assetToken = assetToken
        self.label = label
        self.eliminated = eliminated
        self.attributes = attributes
        self.riskNotes = riskNotes
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        assetToken = try container.decode(String.self, forKey: .assetToken)
        label = try container.decode(String.self, forKey: .label)
        eliminated = try container.decodeIfPresent(Bool.self, forKey: .eliminated) ?? false
        attributes = try container.decode([String: JSONValue].self, forKey: .attributes)
        riskNotes = try container.decodeIfPresent([String].self, forKey: .riskNotes) ?? []
    }
}

public struct RankedCandidate: Equatable, Identifiable, Sendable {
    public let id: String
    public let label: String
    public let eliminated: Bool
    public let filteredOut: Bool
    public let score: Double

    public init(id: String, label: String, eliminated: Bool, filteredOut: Bool, score: Double) {
        self.id = id
        self.label = label
        self.eliminated = eliminated
        self.filteredOut = filteredOut
        self.score = score
    }
}

public enum ScoringEngineError: Error, Equatable, LocalizedError, Sendable {
    case invalidFormula(String)
    case emptyDimensions

    public var errorDescription: String? {
        switch self {
        case .invalidFormula(let formula):
            return "不支持的打分公式：\(formula)，仅允许 weighted_sum。"
        case .emptyDimensions:
            return "打分表达式缺少有效维度。"
        }
    }
}

/// 端侧确定性打分与硬过滤引擎。
/// 1:1 对齐 `spec/scoring-expression.schema.json` 与 `scripts/checks/scoring-engine.mjs`，
/// 在拖动权重滑块时于本地 60fps 实时重排，零网络请求。
public enum ScoringEngine {
    public static func passesHardFilters(_ item: CandidateItem, hardFilters: [HardFilter]) -> Bool {
        for filter in hardFilters {
            guard let raw = item.attributes[filter.key], raw != .null else {
                return false
            }
            switch filter.op {
            case .lte:
                guard let lhs = numericValue(raw), let rhs = numericValue(filter.value), lhs <= rhs else {
                    return false
                }
            case .gte:
                guard let lhs = numericValue(raw), let rhs = numericValue(filter.value), lhs >= rhs else {
                    return false
                }
            case .eq:
                if raw != filter.value {
                    return false
                }
            }
        }
        return true
    }

    public static func rankItems(
        _ items: [CandidateItem],
        scoring: ScoringExpression,
        weightsOverride: [String: Double]? = nil
    ) throws -> [RankedCandidate] {
        guard scoring.formula == "weighted_sum" else {
            throw ScoringEngineError.invalidFormula(scoring.formula)
        }
        guard !scoring.dimensions.isEmpty else {
            throw ScoringEngineError.emptyDimensions
        }

        let hardFilters = scoring.hardFilters ?? []
        let activeItems = items.filter { !$0.eliminated && passesHardFilters($0, hardFilters: hardFilters) }

        var ranges: [String: (min: Double, max: Double)] = [:]
        for dim in scoring.dimensions {
            let values = activeItems.compactMap { $0.attributes[dim.key]?.doubleValue }
            let minVal = values.min() ?? 0
            let maxVal = values.max() ?? 0
            ranges[dim.key] = (min: minVal, max: maxVal)
        }

        var totalWeight: Double = 0
        var effectiveWeights: [String: Double] = [:]
        for dim in scoring.dimensions {
            let raw = weightsOverride?[dim.key] ?? dim.defaultWeight
            let clamped = raw.isFinite ? max(0.0, min(1.0, raw)) : 0.0
            effectiveWeights[dim.key] = clamped
            totalWeight += clamped
        }

        let scored: [RankedCandidate] = items.map { item in
            let passed = passesHardFilters(item, hardFilters: hardFilters)
            if item.eliminated || !passed {
                return RankedCandidate(
                    id: item.id,
                    label: item.label,
                    eliminated: item.eliminated,
                    filteredOut: !passed,
                    score: -1
                )
            }

            if totalWeight <= 0 {
                return RankedCandidate(
                    id: item.id,
                    label: item.label,
                    eliminated: false,
                    filteredOut: false,
                    score: 50
                )
            }

            var accumulator: Double = 0
            for dim in scoring.dimensions {
                let normalizedWeight = (effectiveWeights[dim.key] ?? 0) / totalWeight
                let range = ranges[dim.key] ?? (min: 0, max: 0)
                var norm: Double = 0.5
                if let val = item.attributes[dim.key]?.doubleValue {
                    if range.max == range.min {
                        norm = 1.0
                    } else {
                        let ratio = (val - range.min) / (range.max - range.min)
                        norm = dim.direction == .lowerIsBetter ? (1.0 - ratio) : ratio
                    }
                }
                accumulator += normalizedWeight * norm
            }

            // 对齐 JS Math.round(acc * 1000) / 10（半入向正无穷舍入）
            let rounded = floor(accumulator * 1000.0 + 0.5) / 10.0
            return RankedCandidate(
                id: item.id,
                label: item.label,
                eliminated: false,
                filteredOut: false,
                score: rounded
            )
        }

        return scored.sorted { lhs, rhs in
            if lhs.score != rhs.score {
                return lhs.score > rhs.score
            }
            return lhs.id < rhs.id
        }
    }

    private static func numericValue(_ value: JSONValue) -> Double? {
        switch value {
        case .number(let n):
            return n.isFinite ? n : nil
        case .bool(let b):
            return b ? 1 : 0
        case .string(let s):
            return Double(s)
        default:
            return nil
        }
    }
}
