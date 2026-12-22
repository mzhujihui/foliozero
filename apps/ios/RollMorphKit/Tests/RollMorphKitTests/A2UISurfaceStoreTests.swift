import XCTest
@testable import RollMorphKit

@MainActor
final class A2UISurfaceStoreTests: XCTestCase {
    private func repoRootURL() -> URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
    }

    func testGoldenHotelScenarioReplayAndZeroNetworkLocalRescoring() throws {
        let url = repoRootURL().appendingPathComponent("fixtures/golden/compare-hotels-session.jsonl")
        let jsonl = try String(contentsOf: url, encoding: .utf8)

        let store = A2UISurfaceStore()
        store.replaySynchronously(jsonl: jsonl)

        XCTAssertEqual(store.lifecycle, .finished)
        XCTAssertEqual(store.processedEventCount, 11)
        XCTAssertEqual(store.activeSurfaceId, "surf_hotels")
        XCTAssertTrue(store.diagnostics.isEmpty)
        XCTAssertFalse(store.reasoningText.isEmpty)
        XCTAssertTrue(store.assistantMessage.contains("南山隐逸精品店"))

        let surface = try XCTUnwrap(store.activeSurface)
        XCTAssertTrue(surface.isRendering)
        XCTAssertEqual(surface.rootId, "root")
        XCTAssertEqual(surface.catalogId, CatalogRegistry.catalogId)
        XCTAssertEqual(surface.components.count, 8)
        XCTAssertEqual(store.value(at: "/computed/topItemLabel")?.stringValue, "南山隐逸精品店")

        // 拖动权重滑块本地实时重排，网络请求计数严格为 0
        XCTAssertEqual(store.networkRequestCount, 0)
        store.updateWeight(key: "price_cny", value: 1.0)
        store.updateWeight(key: "quiet_score", value: 0.0)
        store.updateWeight(key: "distance_km", value: 0.0)
        store.updateWeight(key: "rating", value: 0.0)

        XCTAssertEqual(store.networkRequestCount, 0)
        XCTAssertEqual(store.localRescoreCount, 4)
        XCTAssertEqual(store.value(at: "/computed/topItemLabel")?.stringValue, "城西设计民宿")

        // 左滑淘汰并撤销恢复
        store.eliminateItem(id: "opt_b")
        XCTAssertNotEqual(store.value(at: "/computed/topItemLabel")?.stringValue, "城西设计民宿")
        XCTAssertEqual(store.eliminationUndoStack, ["opt_b"])

        store.undoLastElimination()
        XCTAssertEqual(store.value(at: "/computed/topItemLabel")?.stringValue, "城西设计民宿")
        XCTAssertTrue(store.eliminationUndoStack.isEmpty)
    }

    func testGoldenBurstScenarioReusesSameCatalogAndSupportsHostDestructiveFlow() throws {
        let url = repoRootURL().appendingPathComponent("fixtures/golden/cull-burst-photos-session.jsonl")
        let jsonl = try String(contentsOf: url, encoding: .utf8)

        let store = A2UISurfaceStore()
        store.replaySynchronously(jsonl: jsonl)

        XCTAssertEqual(store.lifecycle, .finished)
        XCTAssertEqual(store.activeSurfaceId, "surf_cull")
        XCTAssertTrue(store.diagnostics.isEmpty)

        // /selection/eliminatedIds 包含 shot_2 与 shot_3，由宿主独立确认弹窗承载删除动作
        XCTAssertEqual(store.selectedEliminatedIds(), Set(["shot_2", "shot_3"]))
        XCTAssertEqual(store.pendingDestructiveItems.count, 2)
        XCTAssertFalse(store.isDestructiveConfirmPresented)

        store.requestHostDestructiveConfirmation()
        XCTAssertTrue(store.isDestructiveConfirmPresented)

        store.confirmHostDestructiveDeletion()
        XCTAssertFalse(store.isDestructiveConfirmPresented)
        XCTAssertEqual(store.deletedItemIds, Set(["shot_2", "shot_3"]))
        XCTAssertTrue(store.pendingDestructiveItems.isEmpty)
    }

    func testAllFourChaosStreamViolationsDegradeSafelyToFallbackErrorCard() throws {
        let url = repoRootURL().appendingPathComponent("fixtures/chaos/malformed-and-privacy-violations.json")
        let data = try Data(contentsOf: url)
        let root = try JSONValue.decodeFromData(data)
        let streamCases = try XCTUnwrap(root.objectValue?["streamViolations"]?.arrayValue)
        XCTAssertEqual(streamCases.count, 4)

        for entry in streamCases {
            let name = try XCTUnwrap(entry.objectValue?["name"]?.stringValue)
            let expectedError = try XCTUnwrap(entry.objectValue?["expectedError"]?.stringValue)
            let rawEvents = try XCTUnwrap(entry.objectValue?["events"]?.arrayValue)

            let store = A2UISurfaceStore()
            for rawEv in rawEvents {
                let ev = try AgUiEvent.decode(from: rawEv)
                store.ingest(event: ev)
            }

            let diagCodes = store.diagnostics.map(\.code)
            XCTAssertTrue(
                diagCodes.contains(where: { $0.hasPrefix(expectedError) }),
                "Chaos stream case '\(name)' expected '\(expectedError)', got: \(diagCodes)"
            )

            // Host Chrome 伪造与未知组件绝不进入合法 components 渲染表
            if name == "reject_host_chrome_hijack_in_a2ui" || name == "reject_unknown_a2ui_component" {
                let surface = try XCTUnwrap(store.activeSurface)
                XCTAssertNil(surface.components["root"])
                XCTAssertNotNil(surface.nodeFallbacks["root"])
            }
            if name == "reject_missing_root_on_begin_rendering" || name == "reject_non_monotonic_sequence" {
                let surface = try XCTUnwrap(store.activeSurface)
                XCTAssertNotNil(surface.surfaceFallback)
            }
        }
    }

    func testUpstreamUserActionForbidsSendDataModelRoundTrip() throws {
        let validAction = UpstreamUserAction(
            threadId: "thread_hotels_01",
            surfaceId: "surf_hotels",
            actionId: .eliminateItem,
            payload: ["itemId": .string("opt_c")]
        )
        let encoded = try validAction.encodedAuthorizedData()
        XCTAssertGreaterThan(encoded.count, 0)

        let forbiddenAction = UpstreamUserAction(
            threadId: "thread_hotels_01",
            surfaceId: "surf_hotels",
            actionId: .confirmAction,
            payload: ["sendDataModel": .bool(true)]
        )
        XCTAssertThrowsError(try forbiddenAction.encodedAuthorizedData()) { error in
            XCTAssertEqual(error as? AgUiProtocolError, .fullDataModelRoundtripForbidden)
        }
    }

    func testSSEParserDecodesStandardServerSentEvents() throws {
        let sse = """
        id: 1
        event: RUN_STARTED
        data: {"type":"RUN_STARTED","seq":1,"timestamp":"2026-12-22T08:00:00.000Z","threadId":"t1","runId":"r1"}

        : keep-alive comment
        id: 2
        event: RUN_FINISHED
        data: {"type":"RUN_FINISHED","seq":2,"timestamp":"2026-12-22T08:00:01.000Z","threadId":"t1","runId":"r1"}

        """

        let events = try SSEParser.parseAll(sseText: sse)
        XCTAssertEqual(events.count, 2)
        XCTAssertEqual(events[0].type, .runStarted)
        XCTAssertEqual(events[0].seq, 1)
        XCTAssertEqual(events[1].type, .runFinished)
        XCTAssertEqual(events[1].seq, 2)
    }

    func testBuiltInFixturesMatchRepositoryGoldenFiles() throws {
        let hotelsRepo = try String(
            contentsOf: repoRootURL().appendingPathComponent("fixtures/golden/compare-hotels-session.jsonl"),
            encoding: .utf8
        ).trimmingCharacters(in: .whitespacesAndNewlines)
        XCTAssertEqual(BuiltInFixtures.compareHotelsSessionJSONL.trimmingCharacters(in: .whitespacesAndNewlines), hotelsRepo)

        let burstRepo = try String(
            contentsOf: repoRootURL().appendingPathComponent("fixtures/golden/cull-burst-photos-session.jsonl"),
            encoding: .utf8
        ).trimmingCharacters(in: .whitespacesAndNewlines)
        XCTAssertEqual(BuiltInFixtures.cullBurstPhotosSessionJSONL.trimmingCharacters(in: .whitespacesAndNewlines), burstRepo)
    }
}
