import Foundation

/// Live AG-UI 1.0 SSE & Upstream Action HTTP Client connecting optionally to local FolioZero Server (default :8787).
/// Every outbound request passes through PrivacyFirewall before leaving the device (0 raw image bytes).
public final class AgUiClient: Sendable {
    public enum ClientError: Error, LocalizedError {
        case invalidURL(String)
        case privacyFirewallBlocked([String])
        case httpError(Int, String)
        case emptyStream

        public var errorDescription: String? {
            switch self {
            case .invalidURL(let s): return fzL("agui.invalid_url", s)
            case .privacyFirewallBlocked(let errs): return fzL("agui.blocked", errs.joined(separator: ", "))
            case .httpError(let code, let body): return fzL("agui.http_error", code, body)
            case .emptyStream: return fzL("agui.empty_stream")
            }
        }
    }

    private let session: URLSession

    public init(session: URLSession = .shared) {
        self.session = session
    }

    public func checkHealth(baseURLString: String, timeoutSeconds: TimeInterval = 3.5) async -> Bool {
        guard let url = URL(string: "\(normalizedBase(baseURLString))/health") else { return false }
        let clampedTimeout = max(0.3, timeoutSeconds)
        var req = URLRequest(url: url)
        req.timeoutInterval = min(2.5, clampedTimeout)
        let sessionRef = self.session

        return await withTaskGroup(of: Bool.self) { group in
            group.addTask {
                do {
                    let (data, resp) = try await sessionRef.data(for: req)
                    guard let http = resp as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
                        return false
                    }
                    if let json = try? JSONDecoder().decode(JSONValue.self, from: data) {
                        return json["ok"]?.boolValue == true
                    }
                    return true
                } catch {
                    return false
                }
            }
            group.addTask {
                try? await Task.sleep(nanoseconds: UInt64(clampedTimeout * 1_000_000_000))
                return false
            }
            let first = await group.next() ?? false
            group.cancelAll()
            return first
        }
    }

    /// Streams AG-UI 1.0 SSE events from POST /v1/runs/stream after encoding and auditing the exact wire Data.
    /// When `requireConsentGrant` is true (or `consentGrant` is provided), verifies SHA-256 byte-bound ConsentGrant
    /// before any byte leaves the device.
    public func streamCurateRun(
        baseURLString: String,
        payload: OutboundPrivacyPayload,
        consentGrant: ConsentGrant? = nil,
        requireConsentGrant: Bool = false
    ) async throws -> (runId: String?, events: [AgUiEvent], audit: PrivacyAuditReport) {
        try await streamProtectedSSEEndpoint(
            baseURLString: baseURLString,
            endpointPath: "/v1/runs/stream",
            consentActionId: "curate_stream",
            payload: payload,
            consentGrant: consentGrant,
            requireConsentGrant: requireConsentGrant
        )
    }

    /// Streams AG-UI 1.0 SSE events carrying `foliozero.artboard.v1` documents from POST /v1/artboards/stream.
    /// Enforces identical 0-raw-pixel PrivacyFirewall audit and optional SHA-256 byte-bound ConsentGrant.
    public func streamArtboardRun(
        baseURLString: String,
        payload: OutboundPrivacyPayload,
        consentActionId: String = "curate_artboard_stream",
        consentGrant: ConsentGrant? = nil,
        requireConsentGrant: Bool = false
    ) async throws -> (runId: String?, events: [AgUiEvent], audit: PrivacyAuditReport) {
        try await streamProtectedSSEEndpoint(
            baseURLString: baseURLString,
            endpointPath: "/v1/artboards/stream",
            consentActionId: consentActionId,
            payload: payload,
            consentGrant: consentGrant,
            requireConsentGrant: requireConsentGrant
        )
    }

    /// Streams AG-UI 1.0 SSE events carrying multi-page `foliozero.artboard-deck/1.0` decks from POST /v1/artboard-decks/stream.
    public func streamArtboardDeckRun(
        baseURLString: String,
        payload: OutboundPrivacyPayload,
        consentActionId: String = "curate_artboard_deck_stream",
        consentGrant: ConsentGrant? = nil,
        requireConsentGrant: Bool = false
    ) async throws -> (runId: String?, events: [AgUiEvent], audit: PrivacyAuditReport) {
        try await streamProtectedSSEEndpoint(
            baseURLString: baseURLString,
            endpointPath: "/v1/artboard-decks/stream",
            consentActionId: consentActionId,
            payload: payload,
            consentGrant: consentGrant,
            requireConsentGrant: requireConsentGrant
        )
    }

    private func streamProtectedSSEEndpoint(
        baseURLString: String,
        endpointPath: String,
        consentActionId: String,
        payload: OutboundPrivacyPayload,
        consentGrant: ConsentGrant?,
        requireConsentGrant: Bool
    ) async throws -> (runId: String?, events: [AgUiEvent], audit: PrivacyAuditReport) {
        let (encodedData, audit) = PrivacyFirewall.encodeAndInspectOutboundPayload(payload)
        guard audit.isAllowed, let bodyData = encodedData else {
            throw ClientError.privacyFirewallBlocked(audit.violations)
        }

        let host = Self.normalizedHost(from: baseURLString)
        if requireConsentGrant || consentGrant != nil {
            let effectiveActionId = consentGrant?.actionId == "curate_stream" ? "curate_stream" : consentActionId
            let consentErrors = PrivacyFirewall.verifyConsentGrant(
                consentGrant,
                host: host,
                actionId: effectiveActionId,
                wireData: bodyData
            )
            if !consentErrors.isEmpty {
                throw ClientError.privacyFirewallBlocked(consentErrors)
            }
        }

        guard let url = URL(string: "\(normalizedBase(baseURLString))\(endpointPath)") else {
            throw ClientError.invalidURL(baseURLString)
        }

        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("text/event-stream", forHTTPHeaderField: "Accept")
        req.timeoutInterval = 90
        req.httpBody = bodyData

        let (data, resp) = try await session.data(for: req)
        guard let http = resp as? HTTPURLResponse else {
            throw ClientError.httpError(0, "No HTTP response")
        }
        guard (200..<300).contains(http.statusCode) else {
            let text = String(data: data, encoding: .utf8) ?? ""
            throw ClientError.httpError(http.statusCode, text)
        }

        let runId = http.value(forHTTPHeaderField: "X-FolioZero-Run-Id")
        let sseText = String(data: data, encoding: .utf8) ?? ""
        let events = Self.parseSSEEvents(from: sseText)
        guard !events.isEmpty else {
            throw ClientError.emptyStream
        }
        return (runId, events, audit)
    }

    /// Sends discrete upstream user action (e.g. relayout_narrative) to POST /v1/runs/:runId/actions.
    /// Never transmits full sendDataModel round-trips; audits exact wire Data and user confirmation before POST.
    public func sendRelayoutAction(
        baseURLString: String,
        runId: String,
        threadId: String,
        surfaceId: String,
        prompt: String,
        userConfirmed: Bool = true,
        consentGrant: ConsentGrant? = nil,
        requireConsentGrant: Bool = false
    ) async throws -> [AgUiEvent] {
        try await sendRelayoutActionWithMetrics(
            baseURLString: baseURLString,
            runId: runId,
            threadId: threadId,
            surfaceId: surfaceId,
            prompt: prompt,
            userConfirmed: userConfirmed,
            consentGrant: consentGrant,
            requireConsentGrant: requireConsentGrant
        ).events
    }

    /// Sends discrete upstream relayout action and returns both normalized events and exact encoded JSON wire byte length.
    public func sendRelayoutActionWithMetrics(
        baseURLString: String,
        runId: String,
        threadId: String,
        surfaceId: String,
        prompt: String,
        actionId: String = "relayout_narrative",
        userConfirmed: Bool = true,
        consentGrant: ConsentGrant? = nil,
        requireConsentGrant: Bool = false
    ) async throws -> (events: [AgUiEvent], sentBytes: Int) {
        let (encodedData, validationErrors) = PrivacyFirewall.encodeAndValidateRelayoutAction(
            threadId: threadId,
            surfaceId: surfaceId,
            prompt: prompt,
            actionId: actionId,
            userConfirmed: userConfirmed
        )
        guard validationErrors.isEmpty, let bodyData = encodedData else {
            throw ClientError.privacyFirewallBlocked(validationErrors)
        }

        let host = Self.normalizedHost(from: baseURLString)
        if requireConsentGrant || consentGrant != nil {
            let consentErrors = PrivacyFirewall.verifyConsentGrant(
                consentGrant,
                host: host,
                actionId: actionId,
                wireData: bodyData
            )
            if !consentErrors.isEmpty {
                throw ClientError.privacyFirewallBlocked(consentErrors)
            }
        }

        guard let url = URL(string: "\(normalizedBase(baseURLString))/v1/runs/\(runId)/actions") else {
            throw ClientError.invalidURL(baseURLString)
        }

        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.timeoutInterval = 60
        req.httpBody = bodyData

        let (data, resp) = try await session.data(for: req)
        guard let http = resp as? HTTPURLResponse else {
            throw ClientError.httpError(0, "No HTTP response")
        }
        guard (200..<300).contains(http.statusCode) else {
            let text = String(data: data, encoding: .utf8) ?? ""
            throw ClientError.httpError(http.statusCode, text)
        }

        struct RelayoutResponse: Decodable {
            let ok: Bool
            let events: [AgUiEvent]?
        }
        let decoded = try JSONDecoder().decode(RelayoutResponse.self, from: data)
        let rawEvents = decoded.events ?? []
        guard !rawEvents.isEmpty else { throw ClientError.emptyStream }

        // Normalize into a contiguous 1-based batch for atomic SurfaceStore validation
        let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
        var batch: [AgUiEvent] = [
            AgUiEvent(type: "RUN_STARTED", seq: 1, timestamp: nowMs, threadId: threadId, runId: runId),
        ]
        var nextSeq = 2
        for var ev in rawEvents {
            ev.seq = nextSeq
            nextSeq += 1
            batch.append(ev)
        }
        batch.append(AgUiEvent(type: "RUN_FINISHED", seq: nextSeq, timestamp: nowMs + 50, threadId: threadId, runId: runId))
        return (batch, bodyData.count)
    }

    /// Sends `relayout_artboard` upstream action for incremental RFC 6902 `patchArtboard` updates.
    public func sendArtboardRelayoutActionWithMetrics(
        baseURLString: String,
        runId: String,
        threadId: String,
        surfaceId: String,
        prompt: String,
        userConfirmed: Bool = true,
        consentGrant: ConsentGrant? = nil,
        requireConsentGrant: Bool = false
    ) async throws -> (events: [AgUiEvent], sentBytes: Int) {
        try await sendRelayoutActionWithMetrics(
            baseURLString: baseURLString,
            runId: runId,
            threadId: threadId,
            surfaceId: surfaceId,
            prompt: prompt,
            actionId: "relayout_artboard",
            userConfirmed: userConfirmed,
            consentGrant: consentGrant,
            requireConsentGrant: requireConsentGrant
        )
    }

    /// Sends `relayout_artboard_deck` upstream action for page-granular RFC 6902 `patchArtboardDeck` updates.
    public func sendArtboardDeckRelayoutActionWithMetrics(
        baseURLString: String,
        runId: String,
        threadId: String,
        surfaceId: String,
        prompt: String,
        userConfirmed: Bool = true,
        consentGrant: ConsentGrant? = nil,
        requireConsentGrant: Bool = false
    ) async throws -> (events: [AgUiEvent], sentBytes: Int) {
        try await sendRelayoutActionWithMetrics(
            baseURLString: baseURLString,
            runId: runId,
            threadId: threadId,
            surfaceId: surfaceId,
            prompt: prompt,
            actionId: "relayout_artboard_deck",
            userConfirmed: userConfirmed,
            consentGrant: consentGrant,
            requireConsentGrant: requireConsentGrant
        )
    }

    /// Parses SSE `data: {...}` lines into strongly typed AgUiEvent items.
    public static func parseSSEEvents(from sseText: String) -> [AgUiEvent] {
        var events: [AgUiEvent] = []
        let decoder = JSONDecoder()
        for rawLine in sseText.split(whereSeparator: \.isNewline) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            guard line.hasPrefix("data:") else { continue }
            let jsonPart = line.dropFirst(5).trimmingCharacters(in: .whitespaces)
            guard !jsonPart.isEmpty, let data = jsonPart.data(using: .utf8) else { continue }
            if let ev = try? decoder.decode(AgUiEvent.self, from: data) {
                events.append(ev)
            }
        }
        return events
    }

    private func normalizedBase(_ raw: String) -> String {
        raw.trimmingCharacters(in: .whitespacesAndNewlines).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
    }

    public static func normalizedHost(from raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if let url = URL(string: trimmed), let host = url.host {
            if let port = url.port {
                return "\(host):\(port)"
            }
            return host
        }
        return trimmed
    }
}
