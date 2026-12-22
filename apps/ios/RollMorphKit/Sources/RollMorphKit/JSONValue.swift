import Foundation

/// 类型安全、可 Sendable 的通用 JSON 值，支持 JSON Pointer 查询与局部路径更新。
public enum JSONValue: Equatable, Hashable, Sendable, Codable {
    case null
    case bool(Bool)
    case number(Double)
    case string(String)
    case array([JSONValue])
    case object([String: JSONValue])

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if container.decodeNil() {
            self = .null
        } else if let boolVal = try? container.decode(Bool.self) {
            self = .bool(boolVal)
        } else if let intVal = try? container.decode(Int.self) {
            self = .number(Double(intVal))
        } else if let doubleVal = try? container.decode(Double.self) {
            self = .number(doubleVal)
        } else if let stringVal = try? container.decode(String.self) {
            self = .string(stringVal)
        } else if let arrayVal = try? container.decode([JSONValue].self) {
            self = .array(arrayVal)
        } else if let objectVal = try? container.decode([String: JSONValue].self) {
            self = .object(objectVal)
        } else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Unsupported JSON value")
        }
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .null:
            try container.encodeNil()
        case .bool(let v):
            try container.encode(v)
        case .number(let v):
            if v.isFinite && v.rounded() == v && v >= Double(Int.min) && v <= Double(Int.max) {
                try container.encode(Int(v))
            } else {
                try container.encode(v)
            }
        case .string(let v):
            try container.encode(v)
        case .array(let v):
            try container.encode(v)
        case .object(let v):
            try container.encode(v)
        }
    }

    public var boolValue: Bool? {
        if case .bool(let v) = self { return v }
        return nil
    }

    public var doubleValue: Double? {
        if case .number(let v) = self, v.isFinite { return v }
        return nil
    }

    public var intValue: Int? {
        if case .number(let v) = self, v.isFinite { return Int(v) }
        return nil
    }

    public var stringValue: String? {
        if case .string(let v) = self { return v }
        return nil
    }

    public var arrayValue: [JSONValue]? {
        if case .array(let v) = self { return v }
        return nil
    }

    public var objectValue: [String: JSONValue]? {
        if case .object(let v) = self { return v }
        return nil
    }

    public var displayString: String {
        switch self {
        case .null:
            return ""
        case .bool(let v):
            return v ? "是" : "否"
        case .number(let v):
            if v.rounded() == v {
                return String(Int(v))
            }
            return String(format: "%.2g", v)
        case .string(let v):
            return v
        case .array(let arr):
            return arr.map(\.displayString).joined(separator: ", ")
        case .object:
            return prettyPrintedString()
        }
    }

    public func prettyPrintedString() -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        guard let data = try? encoder.encode(self),
              let text = String(data: data, encoding: .utf8) else {
            return "{}"
        }
        return text
    }

    public static func decodeFromData(_ data: Data) throws -> JSONValue {
        try JSONDecoder().decode(JSONValue.self, from: data)
    }

    public func decode<T: Decodable>(_ type: T.Type) throws -> T {
        let data = try JSONEncoder().encode(self)
        return try JSONDecoder().decode(type, from: data)
    }

    public static func fromEncodable<T: Encodable>(_ value: T) throws -> JSONValue {
        let data = try JSONEncoder().encode(value)
        return try JSONDecoder().decode(JSONValue.self, from: data)
    }
}

/// RFC 6901 JSON Pointer 读取与局部更新工具。
public enum JSONPointer {
    public static func segments(for pointer: String) -> [String]? {
        if pointer.isEmpty { return [] }
        guard pointer.hasPrefix("/") else { return nil }
        return pointer
            .dropFirst()
            .split(separator: "/", omittingEmptySubsequences: false)
            .map { seg in
                seg.replacingOccurrences(of: "~1", with: "/")
                    .replacingOccurrences(of: "~0", with: "~")
            }
    }

    public static func value(at pointer: String, in root: JSONValue) -> JSONValue? {
        guard let parts = segments(for: pointer) else { return nil }
        var current = root
        for part in parts {
            switch current {
            case .object(let dict):
                guard let next = dict[part] else { return nil }
                current = next
            case .array(let arr):
                guard let idx = Int(part), arr.indices.contains(idx) else { return nil }
                current = arr[idx]
            default:
                return nil
            }
        }
        return current
    }

    public static func setting(_ newValue: JSONValue, at pointer: String, in root: JSONValue) -> JSONValue {
        guard let parts = segments(for: pointer) else { return root }
        if parts.isEmpty { return newValue }
        return setRecursive(newValue, segments: ArraySlice(parts), in: root)
    }

    public static func removing(at pointer: String, in root: JSONValue) -> JSONValue {
        guard let parts = segments(for: pointer), !parts.isEmpty else { return root }
        return removeRecursive(segments: ArraySlice(parts), in: root)
    }

    private static func setRecursive(
        _ newValue: JSONValue,
        segments: ArraySlice<String>,
        in current: JSONValue
    ) -> JSONValue {
        guard let head = segments.first else { return newValue }
        let tail = segments.dropFirst()

        var dict: [String: JSONValue]
        if case .object(let existing) = current {
            dict = existing
        } else {
            dict = [:]
        }

        if tail.isEmpty {
            dict[head] = newValue
        } else {
            let child = dict[head] ?? .object([:])
            dict[head] = setRecursive(newValue, segments: tail, in: child)
        }
        return .object(dict)
    }

    private static func removeRecursive(
        segments: ArraySlice<String>,
        in current: JSONValue
    ) -> JSONValue {
        guard let head = segments.first else { return current }
        let tail = segments.dropFirst()
        guard case .object(var dict) = current else { return current }

        if tail.isEmpty {
            dict.removeValue(forKey: head)
        } else if let child = dict[head] {
            dict[head] = removeRecursive(segments: tail, in: child)
        }
        return .object(dict)
    }
}
