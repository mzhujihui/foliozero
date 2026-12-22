import Foundation

public enum AgUiEventType: String, Codable, Equatable, Sendable {
    case runStarted = "RUN_STARTED"
    case runFinished = "RUN_FINISHED"
    case runError = "RUN_ERROR"
    case textMessageStart = "TEXT_MESSAGE_START"
    case textMessageContent = "TEXT_MESSAGE_CONTENT"
    case textMessageEnd = "TEXT_MESSAGE_END"
    case stateSnapshot = "STATE_SNAPSHOT"
    case stateDelta = "STATE_DELTA"
    case custom = "CUSTOM"
}

public enum AgUiCustomNamespace: String, Codable, Equatable, Sendable {
    case a2uiV1 = "rollmorph.a2ui.v1"
    case reasoningV1 = "rollmorph.reasoning.v1"
}

public struct StatePatch: Codable, Equatable, Sendable {
    public enum Op: String, Codable, Equatable, Sendable {
        case add
        case replace
        case remove
    }

    public let op: Op
    public let path: String
    public let value: JSONValue?

    public init(op: Op, path: String, value: JSONValue? = nil) {
        self.op = op
        self.path = path
        self.value = value
    }
}

public struct AgUiEvent: Equatable, Sendable {
    public let type: AgUiEventType
    public let seq: Int
    public let timestamp: String
    public let threadId: String?
    public let runId: String?
    public let messageId: String?
    public let role: String?
    public let delta: String?
    public let snapshot: JSONValue?
    public let patches: [StatePatch]?
    public let name: String?
    public let value: JSONValue?
    public let code: String?
    public let message: String?

    public init(
        type: AgUiEventType,
        seq: Int,
        timestamp: String,
        threadId: String? = nil,
        runId: String? = nil,
        messageId: String? = nil,
        role: String? = nil,
        delta: String? = nil,
        snapshot: JSONValue? = nil,
        patches: [StatePatch]? = nil,
        name: String? = nil,
        value: JSONValue? = nil,
        code: String? = nil,
        message: String? = nil
    ) {
        self.type = type
        self.seq = seq
        self.timestamp = timestamp
        self.threadId = threadId
        self.runId = runId
        self.messageId = messageId
        self.role = role
        self.delta = delta
        self.snapshot = snapshot
        self.patches = patches
        self.name = name
        self.value = value
        self.code = code
        self.message = message
    }

    public static func decode(from data: Data) throws -> AgUiEvent {
        let json = try JSONValue.decodeFromData(data)
        return try decode(from: json)
    }

    public static func decode(from json: JSONValue) throws -> AgUiEvent {
        guard case .object(let dict) = json else {
            throw AgUiProtocolError.malformedEvent("Event must be a JSON object")
        }
        guard let typeStr = dict["type"]?.stringValue else {
            throw AgUiProtocolError.malformedEvent("Missing event type")
        }
        guard let eventType = AgUiEventType(rawValue: typeStr) else {
            throw AgUiProtocolError.unknownEventType(typeStr)
        }
        guard let seqDouble = dict["seq"]?.doubleValue,
              seqDouble.rounded() == seqDouble,
              seqDouble >= 1 else {
            throw AgUiProtocolError.malformedEvent("Missing or invalid integer seq >= 1")
        }
        guard let timestamp = dict["timestamp"]?.stringValue, !timestamp.isEmpty else {
            throw AgUiProtocolError.malformedEvent("Missing timestamp")
        }

        var patches: [StatePatch]? = nil
        if let rawPatches = dict["patches"] {
            patches = try rawPatches.decode([StatePatch].self)
        }

        return AgUiEvent(
            type: eventType,
            seq: Int(seqDouble),
            timestamp: timestamp,
            threadId: dict["threadId"]?.stringValue,
            runId: dict["runId"]?.stringValue,
            messageId: dict["messageId"]?.stringValue,
            role: dict["role"]?.stringValue,
            delta: dict["delta"]?.stringValue,
            snapshot: dict["snapshot"],
            patches: patches,
            name: dict["name"]?.stringValue,
            value: dict["value"],
            code: dict["code"]?.stringValue,
            message: dict["message"]?.stringValue
        )
    }
}

public enum AgUiProtocolError: Error, Equatable, LocalizedError, Sendable {
    case unknownEventType(String)
    case malformedEvent(String)
    case nonMonotonicSequence(received: Int, previous: Int)
    case fullDataModelRoundtripForbidden
    case httpError(statusCode: Int, body: String)

    public var code: String {
        switch self {
        case .unknownEventType(let t):
            return "UNKNOWN_AG_UI_EVENT:\(t)"
        case .malformedEvent:
            return "MALFORMED_AG_UI_EVENT"
        case .nonMonotonicSequence(let received, let previous):
            return "NON_MONOTONIC_SEQ:\(received)<=\(previous)"
        case .fullDataModelRoundtripForbidden:
            return "FULL_DATA_MODEL_ROUNDTRIP_FORBIDDEN"
        case .httpError(let statusCode, _):
            return "HTTP_ERROR:\(statusCode)"
        }
    }

    public var errorDescription: String? {
        switch self {
        case .unknownEventType(let t):
            return "未识别的 AG-UI 事件类型：\(t)"
        case .malformedEvent(let detail):
            return "AG-UI 事件格式畸形：\(detail)"
        case .nonMonotonicSequence(let received, let previous):
            return "事件序号非严格单调递增（收到 \(received)，上一条为 \(previous)）"
        case .fullDataModelRoundtripForbidden:
            return "协议禁止上行全量 sendDataModel / dataModel 回传。"
        case .httpError(let statusCode, let body):
            return "服务端返回 HTTP \(statusCode)：\(body)"
        }
    }
}

// MARK: - 上行离散动作（禁止 sendDataModel 全量回传）

public enum UpstreamActionId: String, Codable, Equatable, Sendable {
    case eliminateItem = "eliminate_item"
    case restoreItem = "restore_item"
    case refinePrompt = "refine_prompt"
    case stopRun = "stop_run"
    case confirmAction = "confirm_action"
}

public struct UpstreamUserAction: Codable, Equatable, Sendable {
    public let threadId: String
    public let surfaceId: String
    public let actionId: UpstreamActionId
    public let payload: [String: JSONValue]
    public let timestamp: String

    public init(
        threadId: String,
        surfaceId: String,
        actionId: UpstreamActionId,
        payload: [String: JSONValue] = [:],
        timestamp: String = ISO8601DateFormatter().string(from: Date())
    ) {
        self.threadId = threadId
        self.surfaceId = surfaceId
        self.actionId = actionId
        self.payload = payload
        self.timestamp = timestamp
    }

    /// 序列化并硬断言禁止 `sendDataModel` / `dataModel` 全量回传，同时拦截任何原图偷渡。
    public func encodedAuthorizedData() throws -> Data {
        if payload["sendDataModel"] != nil || payload["dataModel"] != nil {
            throw AgUiProtocolError.fullDataModelRoundtripForbidden
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        let data = try encoder.encode(self)
        if let text = String(data: data, encoding: .utf8) {
            if text.contains("\"sendDataModel\"") || text.contains("\"dataModel\"") {
                throw AgUiProtocolError.fullDataModelRoundtripForbidden
            }
            if PrivacyFirewall.containsForbiddenImageSignature(text) {
                throw PrivacyFirewallError(violations: [.forbiddenImageOrRawContent])
            }
        }
        return data
    }
}

// MARK: - 标准 SSE 流式解析器与 JSONL 离线回放器

public struct SSEParser: Sendable {
    private var dataLines: [String] = []
    private var lastEventName: String?
    private var lastEventId: String?

    public init() {}

    /// 喂入一行文本（不含换行符），遇到空行时产出一条完整 `AgUiEvent`（若有）。
    public mutating func feedLine(_ rawLine: String) throws -> AgUiEvent? {
        let line = rawLine.hasSuffix("\r") ? String(rawLine.dropLast()) : rawLine

        if line.isEmpty {
            return try flush()
        }
        if line.hasPrefix(":") {
            // SSE 注释/心跳行
            return nil
        }
        if line.hasPrefix("data:") {
            var value = String(line.dropFirst(5))
            if value.hasPrefix(" ") { value.removeFirst() }
            dataLines.append(value)
            return nil
        }
        if line.hasPrefix("event:") {
            var value = String(line.dropFirst(6))
            if value.hasPrefix(" ") { value.removeFirst() }
            lastEventName = value
            return nil
        }
        if line.hasPrefix("id:") {
            var value = String(line.dropFirst(3))
            if value.hasPrefix(" ") { value.removeFirst() }
            lastEventId = value
            return nil
        }
        return nil
    }

    public mutating func flush() throws -> AgUiEvent? {
        defer {
            dataLines.removeAll(keepingCapacity: true)
            lastEventName = nil
            lastEventId = nil
        }
        guard !dataLines.isEmpty else { return nil }
        let joined = dataLines.joined(separator: "\n")
        guard let data = joined.data(using: .utf8) else {
            throw AgUiProtocolError.malformedEvent("Invalid UTF-8 SSE data")
        }
        return try AgUiEvent.decode(from: data)
    }

    public static func parseAll(sseText: String) throws -> [AgUiEvent] {
        var parser = SSEParser()
        var events: [AgUiEvent] = []
        for line in sseText.components(separatedBy: .newlines) {
            if let ev = try parser.feedLine(line) {
                events.append(ev)
            }
        }
        if let trailing = try parser.flush() {
            events.append(trailing)
        }
        return events
    }
}

public enum JSONLReplayPlayer {
    public static func parseEvents(jsonl: String) throws -> [AgUiEvent] {
        var events: [AgUiEvent] = []
        for rawLine in jsonl.components(separatedBy: .newlines) {
            let trimmed = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty { continue }
            guard let data = trimmed.data(using: .utf8) else {
                throw AgUiProtocolError.malformedEvent("Invalid UTF-8 JSONL line")
            }
            events.append(try AgUiEvent.decode(from: data))
        }
        return events
    }

    /// 逐帧异步回放 JSONL 剧本（零 API Key、零网络请求）。
    public static func replayStream(
        jsonl: String,
        frameDelayNanoseconds: UInt64 = 120_000_000
    ) -> AsyncThrowingStream<AgUiEvent, Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    let events = try parseEvents(jsonl: jsonl)
                    for (index, event) in events.enumerated() {
                        if Task.isCancelled { break }
                        if index > 0 && frameDelayNanoseconds > 0 {
                            try await Task.sleep(nanoseconds: frameDelayNanoseconds)
                        }
                        continuation.yield(event)
                    }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in
                task.cancel()
            }
        }
    }
}

// MARK: - 网络层 AG-UI 客户端（下行 SSE + 上行 HTTP POST）

public struct AgUiClient: Sendable {
    public let baseURL: URL
    private let session: URLSession

    public init(baseURL: URL = URL(string: "http://127.0.0.1:8787")!, session: URLSession = .shared) {
        self.baseURL = baseURL
        self.session = session
    }

    /// 发起带隐私防火墙硬断言的下行 SSE 流（POST /v1/runs/stream）。
    public func streamRun(
        payload: OutboundPrivacyPayload
    ) throws -> (audit: PrivacyAuditRecord, stream: AsyncThrowingStream<AgUiEvent, Error>) {
        let prepared = try PrivacyFirewall.prepareAuthorizedOutboundData(
            payload: payload,
            modeDescription: "服务端 SSE 实时流"
        )
        let endpoint = baseURL.appendingPathComponent("v1/runs/stream")
        var request = URLRequest(url: endpoint)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("text/event-stream", forHTTPHeaderField: "Accept")
        request.httpBody = prepared.data

        let urlSession = self.session
        let stream = AsyncThrowingStream<AgUiEvent, Error> { continuation in
            let task = Task {
                do {
                    let (bytes, response) = try await urlSession.bytes(for: request)
                    if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
                        var errorBody = ""
                        for try await line in bytes.lines {
                            errorBody += line
                        }
                        throw AgUiProtocolError.httpError(statusCode: http.statusCode, body: errorBody)
                    }

                    var parser = SSEParser()
                    for try await line in bytes.lines {
                        if Task.isCancelled { break }
                        if let event = try parser.feedLine(line) {
                            continuation.yield(event)
                        }
                    }
                    if let trailing = try parser.flush() {
                        continuation.yield(trailing)
                    }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in
                task.cancel()
            }
        }

        return (prepared.audit, stream)
    }

    /// 上行离散动作（POST /v1/runs/:runId/actions），禁止全量 sendDataModel 回传。
    public func sendUserAction(runId: String, action: UpstreamUserAction) async throws -> JSONValue {
        let body = try action.encodedAuthorizedData()
        let endpoint = baseURL
            .appendingPathComponent("v1/runs")
            .appendingPathComponent(runId)
            .appendingPathComponent("actions")
        var request = URLRequest(url: endpoint)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = body

        let (data, response) = try await session.data(for: request)
        if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            let text = String(data: data, encoding: .utf8) ?? ""
            throw AgUiProtocolError.httpError(statusCode: http.statusCode, body: text)
        }
        return try JSONValue.decodeFromData(data)
    }
}
