import XCTest
@testable import FolioZeroKit

/// Bilingual (zh-Hans + en) localization & App Store Guideline 2.3.3 gate tests.
/// Guarantees 100% key parity, zero CJK leakage in English, zero third-party trademarks,
/// and prevents future UI views from introducing unlocalized hardcoded Chinese literals.
final class BilingualLocalizationGateTests: XCTestCase {

    private static let forbiddenTrademarks: [String] = [
        "fuji", "fujifilm", "kodak", "portra", "velvia", "provia", "astia",
        "classic chrome", "acros", "eterna", "leica", "polaroid", "kinfolk",
        "vogue", "magnum", "hasselblad", "contax", "rollei", "ilford",
        "cinestill", "nikon", "canon", "sony", "ricoh", "pentax", "agfa",
        "wong kar", "wechat", "xiaohongshu",
    ]

    private func containsCJK(_ text: String) -> Bool {
        text.range(of: #"[\u4e00-\u9fff]"#, options: .regularExpression) != nil
    }

    private func extractFormatSpecifiers(_ text: String) -> [String] {
        guard let regex = try? NSRegularExpression(pattern: #"%(?:\d+\$)?[0-9.]*[@dDfFuUxXsS]"#) else {
            return []
        }
        let range = NSRange(text.startIndex..<text.endIndex, in: text)
        return regex.matches(in: text, range: range).compactMap { match in
            guard let r = Range(match.range, in: text) else { return nil }
            let token = String(text[r])
            // Normalize positional specifier (`%1$@` -> `%@`) while preserving type & precision
            return token.replacingOccurrences(of: #"^%\d+\$"#, with: "%", options: .regularExpression)
        }
    }

    func testAllLocalizableKeysExistNonEmptyAndPlaceholderConsistent() {
        let zh = FolioL10n.allEntries(for: .zhHans)
        let en = FolioL10n.allEntries(for: .en)

        XCTAssertGreaterThanOrEqual(zh.count, 500, "zh-Hans Localizable.strings must hold the full UI catalog")
        XCTAssertEqual(Set(zh.keys), Set(en.keys), "zh-Hans and en Localizable.strings must have identical key sets")

        for key in zh.keys.sorted() {
            let zhVal = zh[key] ?? ""
            let enVal = en[key] ?? ""
            XCTAssertFalse(zhVal.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, "Empty zh-Hans value for \(key)")
            XCTAssertFalse(enVal.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, "Empty en value for \(key)")

            let zhSpecs = extractFormatSpecifiers(zhVal)
            let enSpecs = extractFormatSpecifiers(enVal)
            XCTAssertEqual(
                zhSpecs,
                enSpecs,
                "Format specifier mismatch for key \(key): zh=\(zhSpecs) vs en=\(enSpecs)"
            )
        }
    }

    func testEnglishBundleZeroCJKAndZeroThirdPartyTrademarks() {
        let en = FolioL10n.allEntries(for: .en)
        XCTAssertFalse(en.isEmpty, "en.lproj/Localizable.strings must load via Bundle.module")

        for (key, value) in en.sorted(by: { $0.key < $1.key }) {
            XCTAssertFalse(
                containsCJK(value),
                "English translation for '\(key)' must not contain CJK characters: \(value)"
            )
            let lowered = value.lowercased()
            for tm in Self.forbiddenTrademarks {
                let pattern = "\\b" + NSRegularExpression.escapedPattern(for: tm) + "\\b"
                let hit = lowered.range(of: pattern, options: .regularExpression) != nil
                XCTAssertFalse(
                    hit,
                    "English translation for '\(key)' contains forbidden trademark '\(tm)': \(value)"
                )
            }
        }
    }

    func testEnglishBundleLoadsWithoutChineseFallbackAcrossCoreModelsAndFlows() {
        FolioL10n.withLanguage(.en) {
            XCTAssertEqual(FolioL10n.currentLanguage(), .en)
            XCTAssertEqual(FolioL10n.string("brand.name"), "FolioZero")
            XCTAssertEqual(FolioL10n.string("sample.clone_pill"), "Shoot with My Photos")

            // 1. Four publishing modes
            XCTAssertEqual(PublishMode.allCases.map(\.shortTitle), ["Poster", "Zine", "9-Grid", "Strip"])
            for mode in PublishMode.allCases {
                XCTAssertFalse(containsCJK(mode.shortTitle))
                XCTAssertFalse(containsCJK(mode.fullTitle))
            }

            // 2. Four proprietary print editions
            XCTAssertEqual(
                FolioStylePack.allCases.map(\.displayName),
                ["Warm Cotton", "Daylight Press", "Darkroom Noir", "Silver Scope"]
            )
            for pack in FolioStylePack.allCases {
                XCTAssertFalse(containsCJK(pack.displayName))
                XCTAssertFalse(containsCJK(pack.subtitle))
            }

            // 3. Six 33^3 Display-P3 proprietary film LUTs
            for lut in ArtboardFilmLUT.allCases {
                XCTAssertFalse(containsCJK(lut.displayName), "LUT \(lut.rawValue) fell back to CJK: \(lut.displayName)")
            }

            // 4. Twelve artboard layouts & narrative styles
            for layout in RealPhotoArtboardLayoutKind.allCases {
                XCTAssertFalse(containsCJK(layout.displayTitle))
                XCTAssertFalse(containsCJK(layout.subtitle))
            }
            for style in NarrativeStyle.allCases {
                XCTAssertFalse(containsCJK(style.displayName))
                XCTAssertFalse(containsCJK(style.layoutHint))
            }

            // 5. Official 4 first-launch samples & sample recipe badge
            let samples = FolioHonestFirstLaunchSample.flagshipSamples
            XCTAssertEqual(samples.count, 4)
            for sample in samples {
                XCTAssertFalse(containsCJK(sample.title), "Sample title leaked CJK: \(sample.title)")
                XCTAssertFalse(containsCJK(sample.styleTag), "Sample styleTag leaked CJK: \(sample.styleTag)")
                XCTAssertFalse(containsCJK(sample.subtitle), "Sample subtitle leaked CJK: \(sample.subtitle)")
                XCTAssertFalse(containsCJK(sample.customTitle), "Sample customTitle leaked CJK: \(sample.customTitle)")
            }
            let recipe = FolioSampleStyleRecipe(
                stylePack: .darkroomNoir,
                filmLUTOverride: .fz02WarmSkin,
                filmIntensityScale: 0.72
            )
            XCTAssertEqual(recipe.compactBadgeText, "Darkroom Noir · FZ-02 72%")

            // 6. Tabletop editorial mockup surfaces & forms
            for surface in FolioEditorialDeskSurface.allCases {
                XCTAssertFalse(containsCJK(surface.displayName))
            }
            for form in [FolioEditorialMockupPresentation.openMagazineSpread, .triptychAccordionSpread, .mountedEditorialPlate] {
                XCTAssertFalse(containsCJK(form.displayName))
            }

            // 7. Social caption styles & copy engine
            XCTAssertEqual(MomentsCopyStyle.allCases.map(\.label), ["Minimal", "Journal", "No Caption"])
            let demoFrames = BuiltInFixtures.kyotoFrames().filter { !$0.isCulled }
            let enCaption = SocialCopyGenerator.momentsCaption(
                style: .atmosphere,
                narrativeAnchor: nil,
                title: BuiltInFixtures.defaultDemoTitle,
                frames: demoFrames,
                localMetadata: BuiltInFixtures.kyotoLocalMetadata(),
                isBuiltInDemo: true
            )
            XCTAssertFalse(enCaption.isEmpty)
            XCTAssertFalse(containsCJK(enCaption), "English demo caption leaked CJK: \(enCaption)")

            // 8. Export errors, GPU background gate, recommendation statuses, backup policy
            XCTAssertFalse(containsCJK(LocalAssetStore.backupPolicy.shortBadge))
            XCTAssertFalse(containsCJK(LocalAssetStore.backupPolicy.headline))
            XCTAssertFalse(containsCJK(FolioBackgroundGPUError.backgroundInterrupted(FolioL10n.string("gpu.stage.reel")).localizedDescription))
            for status in [PhotoRecommendationAccessStatus.notDetermined, .limited, .authorized, .denied, .restricted] {
                XCTAssertFalse(containsCJK(status.shortPrivacyHeadline))
                XCTAssertFalse(containsCJK(status.shortBadgeText))
            }
            for kind in UndoActionKind.allCasesLike {
                XCTAssertFalse(containsCJK(kind.undoTitle))
            }
        }
    }

    func testAppMainBundleHasMatchingBilingualInfoPlistAndLocalizable() throws {
        let testFileURL = URL(fileURLWithPath: #filePath)
        // .../apps/ios/FolioZeroKit/Tests/FolioZeroKitTests/BilingualLocalizationGateTests.swift
        let iosRoot = testFileURL
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let appRoot = iosRoot.appendingPathComponent("FolioZeroApp", isDirectory: true)

        let requiredFiles = [
            "zh-Hans.lproj/InfoPlist.strings",
            "en.lproj/InfoPlist.strings",
            "zh-Hans.lproj/Localizable.strings",
            "en.lproj/Localizable.strings",
        ]
        for rel in requiredFiles {
            let url = appRoot.appendingPathComponent(rel)
            XCTAssertTrue(FileManager.default.fileExists(atPath: url.path), "Missing \(rel)")
            let dict = NSDictionary(contentsOf: url) as? [String: String] ?? [:]
            XCTAssertFalse(dict.isEmpty, "Strings file \(rel) must be non-empty valid plist strings")
            if rel.hasPrefix("en.lproj/") {
                for (k, v) in dict {
                    XCTAssertFalse(containsCJK(v), "App English file \(rel) key '\(k)' contains CJK: \(v)")
                }
            }
        }

        let pbxprojURL = appRoot.appendingPathComponent("FolioZeroApp.xcodeproj/project.pbxproj")
        let pbxproj = try String(contentsOf: pbxprojURL, encoding: .utf8)
        XCTAssertTrue(pbxproj.contains("en.lproj/Localizable.strings"))
        XCTAssertTrue(pbxproj.contains("zh-Hans.lproj/Localizable.strings"))
        XCTAssertTrue(pbxproj.contains("Localizable.strings in Resources"))
    }

    func testSwiftUISourceFilesHaveZeroUnlocalizedUserFacingCJK() throws {
        let testFileURL = URL(fileURLWithPath: #filePath)
        let uiDir = testFileURL
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Sources/FolioZeroKit/UI", isDirectory: true)

        let uiFiles = try FileManager.default.contentsOfDirectory(at: uiDir, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "swift" }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }

        XCTAssertFalse(uiFiles.isEmpty)

        // Matches direct SwiftUI view constructors or accessibility labels with hardcoded Chinese string literals
        let directUIRegex = try NSRegularExpression(
            pattern: #"(?:Text|Button|Label|Menu|TextField|\.accessibilityLabel|\.accessibilityHint|\.alert|\.confirmationDialog)\s*\(\s*"[^"]*[\u4e00-\u9fff][^"]*""#
        )

        var violations: [String] = []
        for fileURL in uiFiles {
            let content = try String(contentsOf: fileURL, encoding: .utf8)
            let lines = content.components(separatedBy: .newlines)
            for (idx, line) in lines.enumerated() {
                let trimmed = line.trimmingCharacters(in: .whitespaces)
                if trimmed.hasPrefix("//") || trimmed.hasPrefix("*") { continue }
                let nsRange = NSRange(line.startIndex..<line.endIndex, in: line)
                if directUIRegex.firstMatch(in: line, range: nsRange) != nil {
                    violations.append("\(fileURL.lastPathComponent):L\(idx + 1): \(trimmed)")
                }
            }
        }
        XCTAssertTrue(
            violations.isEmpty,
            "Found unlocalized hardcoded Chinese UI literals:\n" + violations.joined(separator: "\n")
        )
    }

    @MainActor
    func testEnglishDemoStripCarouselAndOutputIdentityLanguageIsolation() throws {
        // 1. Built-in demo Strip events, SplitSpread builder, and Carousel slides must emit 0 CJK in English
        let encoder = JSONEncoder()
        func dumpJSON(_ v: JSONValue) -> String {
            guard let data = try? encoder.encode(v) else { return "" }
            return String(data: data, encoding: .utf8) ?? ""
        }
        FolioL10n.withLanguage(.en) {
            let demoEvents = BuiltInFixtures.initialKyotoEvents()
            for event in demoEvents {
                if let val = event.value {
                    let dumped = dumpJSON(val)
                    XCTAssertFalse(
                        containsCJK(dumped),
                        "Demo event seq=\(event.seq) leaked CJK in English mode: \(dumped.prefix(240))"
                    )
                }
            }

            let frames = BuiltInFixtures.kyotoFrames().filter { !$0.isCulled }
            let secondary = Array(frames.dropFirst())
            let demoSpreads = SurfaceStore.buildChapteredSpreadComponents(
                secondaryFrames: secondary,
                chapters: [],
                narrativeStyle: .editorialClassic,
                whitespaceScale: 1.0,
                isDemo: true,
                localMetadata: BuiltInFixtures.kyotoLocalMetadata()
            )
            for comp in demoSpreads.components {
                XCTAssertFalse(containsCJK(dumpJSON(comp)), "Demo SplitSpread leaked CJK in EN")
            }

            let userSpreads = SurfaceStore.buildChapteredSpreadComponents(
                secondaryFrames: secondary,
                chapters: [],
                narrativeStyle: .editorialClassic,
                whitespaceScale: 1.0,
                isDemo: false,
                localMetadata: [:]
            )
            for comp in userSpreads.components {
                XCTAssertFalse(containsCJK(dumpJSON(comp)), "User SplitSpread fallback leaked CJK in EN")
            }

            let slides = EditorialCarouselPlanner.planSlides(
                frames: frames,
                coverAssetToken: BuiltInFixtures.heroToken,
                title: BuiltInFixtures.defaultDemoTitle,
                narrativeAnchor: nil,
                paletteHexes: BuiltInFixtures.showcasePalette(for: .kyotoFullWalk),
                localMetadata: BuiltInFixtures.kyotoLocalMetadata(),
                isBuiltInDemo: true
            )
            XCTAssertFalse(slides.isEmpty)
            for slide in slides {
                XCTAssertFalse(containsCJK(slide.title), "Slide title leaked CJK in EN: \(slide.title)")
                XCTAssertFalse(containsCJK(slide.subtitle ?? ""), "Slide subtitle leaked CJK in EN: \(slide.subtitle ?? "")")
                XCTAssertFalse(containsCJK(slide.caption), "Slide caption leaked CJK in EN: \(slide.caption)")
            }
        }

        // 2. OutputIdentity & coverIdentity must vary across zh-Hans vs en so cover/page caches never cross languages
        let snap = FolioSnapshot(
            tripId: "lang_cache_iso_01",
            title: "Kyoto",
            publishMode: .artboardPoster,
            frames: Array(BuiltInFixtures.kyotoFrames().prefix(3))
        )
        let zhId = FolioL10n.withLanguage(.zhHans) {
            FolioOutputIdentity.compute(from: snap)
        }
        let enId = FolioL10n.withLanguage(.en) {
            FolioOutputIdentity.compute(from: snap)
        }
        XCTAssertNotEqual(zhId.layoutIdentity, enId.layoutIdentity, "OutputIdentity must encode current language")
        XCTAssertNotEqual(zhId.coverIdentity(), enId.coverIdentity(), "Cover cache identity must isolate zh-Hans vs en")

        // 3. StreamingImportCoordinator banners & EditorialCarouselView pageTitle placeholder must have 0 hardcoded Chinese
        let kitSources = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Sources/FolioZeroKit", isDirectory: true)
        let importSrc = try String(
            contentsOf: kitSources.appendingPathComponent("StreamingImportCoordinator.swift"),
            encoding: .utf8
        )
        let bannerRegex = try NSRegularExpression(pattern: #"statusBanner\s*=\s*"[^"]*[\u4e00-\u9fff][^"]*""#)
        XCTAssertNil(
            bannerRegex.firstMatch(in: importSrc, range: NSRange(importSrc.startIndex..<importSrc.endIndex, in: importSrc)),
            "StreamingImportCoordinator.statusBanner must not hardcode Chinese literals"
        )

        let carouselSrc = try String(
            contentsOf: kitSources.appendingPathComponent("UI/EditorialCarouselView.swift"),
            encoding: .utf8
        )
        XCTAssertFalse(
            carouselSrc.contains("pageDocs[idx].direction.title"),
            "EditorialCarouselView loading card must use localized page index instead of internal direction.title"
        )
    }
}

private extension UndoActionKind {
    static var allCasesLike: [UndoActionKind] {
        [.relayout, .framing, .lock, .cull, .restore, .swap, .reorder, .groupGrade, .singleGrade, .importBatch, .reset]
    }
}
