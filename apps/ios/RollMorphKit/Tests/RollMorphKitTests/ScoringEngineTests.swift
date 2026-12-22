import XCTest
@testable import RollMorphKit

final class ScoringEngineTests: XCTestCase {
    private func repoRootURL() -> URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
    }

    private func loadGoldenData(relativePath: String) throws -> (ScoringExpression, [String: Double], [CandidateItem]) {
        let url = repoRootURL().appendingPathComponent(relativePath)
        let content = try String(contentsOf: url, encoding: .utf8)
        let events = try JSONLReplayPlayer.parseEvents(jsonl: content)

        var scoring: ScoringExpression?
        var weights: [String: Double] = [:]
        var items: [CandidateItem] = []

        for ev in events {
            guard let dm = ev.value?.objectValue?["dataModelUpdate"]?.objectValue,
                  let path = dm["path"]?.stringValue,
                  let value = dm["value"] else {
                continue
            }
            if path == "/scoring" {
                scoring = try value.decode(ScoringExpression.self)
            } else if path == "/weights", let dict = value.objectValue {
                for (k, v) in dict {
                    if let num = v.doubleValue { weights[k] = num }
                }
            } else if path == "/items" {
                items = try value.decode([CandidateItem].self)
            }
        }

        let unwrappedScoring = try XCTUnwrap(scoring)
        return (unwrappedScoring, weights, items)
    }

    func testDefaultHotelWeightsRankQuietHighRatedBalancedOptionFirst() throws {
        let (scoring, weights, items) = try loadGoldenData(relativePath: "fixtures/golden/compare-hotels-session.jsonl")
        let ranked = try ScoringEngine.rankItems(items, scoring: scoring, weightsOverride: weights)

        XCTAssertEqual(ranked.first?.id, "opt_d")
        XCTAssertEqual(ranked.first?.score, 71.9)
        XCTAssertEqual(ranked.last?.id, "opt_c")
        XCTAssertGreaterThan(ranked[0].score, ranked[1].score)
    }

    func testDraggingPriceWeightToOneFlipsWinnerToCheapestOptionLocally() throws {
        let (scoring, _, items) = try loadGoldenData(relativePath: "fixtures/golden/compare-hotels-session.jsonl")
        let ranked = try ScoringEngine.rankItems(
            items,
            scoring: scoring,
            weightsOverride: [
                "price_cny": 1.0,
                "quiet_score": 0.0,
                "distance_km": 0.0,
                "rating": 0.0
            ]
        )

        XCTAssertEqual(ranked.first?.id, "opt_b")
        XCTAssertEqual(ranked.first?.score, 100.0)
    }

    func testHardFiltersLteGteEqExcludeNonMatchingItemsWithoutMutatingSource() throws {
        let (scoring, weights, items) = try loadGoldenData(relativePath: "fixtures/golden/compare-hotels-session.jsonl")
        let filteredScoring = ScoringExpression(
            formula: scoring.formula,
            normalization: scoring.normalization,
            dimensions: scoring.dimensions,
            hardFilters: [
                HardFilter(key: "price_cny", op: .lte, value: .number(800)),
                HardFilter(key: "has_breakfast", op: .eq, value: .bool(true))
            ]
        )

        let ranked = try ScoringEngine.rankItems(items, scoring: filteredScoring, weightsOverride: weights)
        let optC = try XCTUnwrap(ranked.first { $0.id == "opt_c" })
        let optB = try XCTUnwrap(ranked.first { $0.id == "opt_b" })

        XCTAssertTrue(optC.filteredOut)
        XCTAssertEqual(optC.score, -1)
        XCTAssertTrue(optB.filteredOut)
        XCTAssertEqual(optB.score, -1)

        // 原始 items 数组未被修改
        XCTAssertTrue(items.allSatisfy { !$0.eliminated })
    }

    func testAllZeroWeightsDegradeGracefullyToFiftyWithoutNaN() throws {
        let (scoring, _, items) = try loadGoldenData(relativePath: "fixtures/golden/compare-hotels-session.jsonl")
        let ranked = try ScoringEngine.rankItems(
            items,
            scoring: scoring,
            weightsOverride: [
                "price_cny": 0,
                "quiet_score": 0,
                "distance_km": 0,
                "rating": 0
            ]
        )

        for candidate in ranked {
            XCTAssertTrue(candidate.score.isFinite)
            XCTAssertEqual(candidate.score, 50.0)
        }
        // 同分确定性按 id 升序
        XCTAssertEqual(ranked.map(\.id), ["opt_a", "opt_b", "opt_c", "opt_d"])
    }

    func testEliminatedItemDropsToBottomCleanly() throws {
        let (scoring, weights, items) = try loadGoldenData(relativePath: "fixtures/golden/compare-hotels-session.jsonl")
        let mutated = items.map { item -> CandidateItem in
            var copy = item
            if copy.id == "opt_d" { copy.eliminated = true }
            return copy
        }

        let ranked = try ScoringEngine.rankItems(mutated, scoring: scoring, weightsOverride: weights)
        XCTAssertNotEqual(ranked.first?.id, "opt_d")
        XCTAssertEqual(ranked.last?.id, "opt_d")
        XCTAssertEqual(ranked.last?.score, -1)
        XCTAssertTrue(ranked.last?.eliminated == true)
    }

    func testBurstPhotoScenarioRanksSharpShotsAboveBlurryAndOverexposed() throws {
        let (scoring, weights, items) = try loadGoldenData(relativePath: "fixtures/golden/cull-burst-photos-session.jsonl")
        let ranked = try ScoringEngine.rankItems(items, scoring: scoring, weightsOverride: weights)

        // 与 scripts/checks/scoring-engine.mjs 精确一致：top1 = shot_4 @ 94.8
        XCTAssertEqual(ranked.first?.id, "shot_4")
        XCTAssertEqual(ranked.first?.score, 94.8)
        XCTAssertEqual(Set(ranked.prefix(2).map(\.id)), Set(["shot_1", "shot_4"]))
        XCTAssertEqual(ranked.last?.id, "shot_2")

        // 把差异度权重拉满后，#4 咖啡窗景（uniqueness=0.94）反转成第一
        let uniquenessRanked = try ScoringEngine.rankItems(
            items,
            scoring: scoring,
            weightsOverride: ["sharpness": 0, "composition": 0, "uniqueness": 1]
        )
        XCTAssertEqual(uniquenessRanked.first?.id, "shot_4")
        XCTAssertEqual(uniquenessRanked.first?.score, 100.0)
    }
}
