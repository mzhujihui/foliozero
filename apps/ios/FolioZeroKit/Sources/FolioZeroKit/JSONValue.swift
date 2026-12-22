import Foundation

/// Dynamic Sendable JSON representation supporting JSON Pointer lookup and RFC 6902 patching.
public enum JSONValue: Sendable, Equatable, Codable {
    case string(String)
    case int(Int)
    case double(Double)
    case bool(Bool)
    case array([JSONValue])
    case object([String: JSONValue])
    case null

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if container.decodeNil() {
            self = .null
        } else if let bool = try? container.decode(Bool.self) {
            self = .bool(bool)
        } else if let int = try? container.decode(Int.self) {
            self = .int(int)
        } else if let double = try? container.decode(Double.self) {
            self = .double(double)
        } else if let string = try? container.decode(String.self) {
            self = .string(string)
        } else if let array = try? container.decode([JSONValue].self) {
            self = .array(array)
        } else if let object = try? container.decode([String: JSONValue].self) {
            self = .object(object)
        } else {
            throw DecodingError.dataCorruptedError(
                in: container,
                debugDescription: "Unsupported JSONValue type"
            )
        }
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .string(let s): try container.encode(s)
        case .int(let i): try container.encode(i)
        case .double(let d): try container.encode(d)
        case .bool(let b): try container.encode(b)
        case .array(let a): try container.encode(a)
        case .object(let o): try container.encode(o)
        case .null: try container.encodeNil()
        }
    }

    public var stringValue: String? {
        if case .string(let v) = self { return v }
        return nil
    }

    public var intValue: Int? {
        switch self {
        case .int(let v): return v
        case .double(let d) where d.rounded() == d: return Int(d)
        default: return nil
        }
    }

    public var doubleValue: Double? {
        switch self {
        case .double(let d): return d
        case .int(let i): return Double(i)
        default: return nil
        }
    }

    public var boolValue: Bool? {
        if case .bool(let b) = self { return b }
        return nil
    }

    public var arrayValue: [JSONValue]? {
        if case .array(let a) = self { return a }
        return nil
    }

    public var objectValue: [String: JSONValue]? {
        if case .object(let o) = self { return o }
        return nil
    }

    public subscript(key: String) -> JSONValue? {
        objectValue?[key]
    }

    public static func fromEncodable<T: Encodable>(_ value: T) throws -> JSONValue {
        let data = try JSONEncoder().encode(value)
        return try JSONDecoder().decode(JSONValue.self, from: data)
    }

    public func decode<T: Decodable>(_ type: T.Type) throws -> T {
        let data = try JSONEncoder().encode(self)
        return try JSONDecoder().decode(type, from: data)
    }

    // MARK: - JSON Pointer (RFC 6901)

    public static func pointerTokens(_ path: String) -> [String]? {
        guard path == "" || path.hasPrefix("/") else { return nil }
        if path == "" || path == "/" { return [] }
        return path
            .dropFirst()
            .split(separator: "/", omittingEmptySubsequences: false)
            .map { segment in
                String(segment)
                    .replacingOccurrences(of: "~1", with: "/")
                    .replacingOccurrences(of: "~0", with: "~")
            }
    }

    public func value(atPointer path: String) -> JSONValue? {
        guard let tokens = Self.pointerTokens(path) else { return nil }
        var current: JSONValue = self
        for token in tokens {
            switch current {
            case .object(let dict):
                guard let next = dict[token] else { return nil }
                current = next
            case .array(let arr):
                guard let idx = Int(token), arr.indices.contains(idx) else { return nil }
                current = arr[idx]
            default:
                return nil
            }
        }
        return current
    }

    public func setting(value newValue: JSONValue?, atPointer path: String) -> JSONValue {
        guard let tokens = Self.pointerTokens(path) else { return self }
        if tokens.isEmpty {
            return newValue ?? .null
        }
        return Self.mutate(current: self, tokens: ArraySlice(tokens), newValue: newValue)
    }

    private static func mutate(current: JSONValue, tokens: ArraySlice<String>, newValue: JSONValue?) -> JSONValue {
        guard let head = tokens.first else {
            return newValue ?? .null
        }
        let tail = tokens.dropFirst()
        switch current {
        case .object(var dict):
            if tail.isEmpty {
                if let newValue {
                    dict[head] = newValue
                } else {
                    dict.removeValue(forKey: head)
                }
            } else {
                let existing = dict[head] ?? .object([:])
                dict[head] = mutate(current: existing, tokens: tail, newValue: newValue)
            }
            return .object(dict)
        case .array(var arr):
            if head == "-", tail.isEmpty, let newValue {
                arr.append(newValue)
                return .array(arr)
            }
            if let idx = Int(head), arr.indices.contains(idx) {
                if tail.isEmpty {
                    if let newValue {
                        arr[idx] = newValue
                    } else {
                        arr.remove(at: idx)
                    }
                } else {
                    arr[idx] = mutate(current: arr[idx], tokens: tail, newValue: newValue)
                }
            }
            return .array(arr)
        default:
            var dict: [String: JSONValue] = [:]
            if tail.isEmpty {
                if let newValue {
                    dict[head] = newValue
                }
            } else {
                dict[head] = mutate(current: .object([:]), tokens: tail, newValue: newValue)
            }
            return .object(dict)
        }
    }
}
