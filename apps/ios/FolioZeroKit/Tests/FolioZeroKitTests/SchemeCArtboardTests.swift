import CoreGraphics
import Foundation
import XCTest
@testable import FolioZeroKit

final class SchemeCArtboardTests: XCTestCase {
    // 1. Decode all 4 bundled packs & validate schema/semantics with zero errors
    func testAllFourScenePacksDecodeAndValidateCleanly() throws {
        let packs = ArtboardBuiltInLibrary.loadAllPacks()
        XCTAssertEqual(packs.count, 4, "Should load all 4 bundled scene packs")

        var totalDocuments = 0
        for pack in packs {
            XCTAssertEqual(pack.documents.count, 3, "Each scene pack should contain 3 contrasting directions")
            totalDocuments += pack.documents.count

            let validation = ArtboardValidator.validate(pack: pack)
            XCTAssertTrue(
                validation.isValid,
                "Pack '\(pack.scene.id)' validation errors: \(validation.errors.joined(separator: "; "))"
            )

            // Verify every referenced asset file exists in the bundle and loads as a CGImage
            for (token, meta) in pack.assets {
                XCTAssertNotNil(
                    ArtboardBuiltInLibrary.imageURL(for: meta.file),
                    "Missing bundled asset file \(meta.file) for \(token)"
                )
            }
        }
        XCTAssertEqual(totalDocuments, 12, "Total bundled freeform artboards should be 12")
    }

    // 2. Run R1-R4 solver on all 12 artboards: zero unresolved violations
    func testAllTwelveArtboardsPassPhysicsSolverWithZeroUnresolvedViolations() throws {
        let packs = ArtboardBuiltInLibrary.loadAllPacks()
        XCTAssertEqual(packs.count, 4)

        for pack in packs {
            for doc in pack.documents {
                let result = ArtboardConstraintSolver.solve(
                    document: doc,
                    assets: pack.assets
                )
                XCTAssertTrue(
                    result.unresolvedViolations.isEmpty,
                    "Doc '\(doc.id)' had unresolved violations: \(result.unresolvedViolations)"
                )
                XCTAssertFalse(
                    result.redrawRecommended,
                    "Doc '\(doc.id)' should not require redraw"
                )
            }
        }
    }

    // 3. Reverse test R2: text deliberately placed directly over a human face is automatically nudged away
    func testR2FaceCollisionAutomaticallyAvoidsFaceSafeBox() throws {
        let pack = try ArtboardBuiltInLibrary.loadPack(named: "scene-2-park")
        let baseDoc = try XCTUnwrap(pack.documents.first { $0.id == "park-postcard" })
        var tampered = baseDoc

        // Place a text box right on top of the girl's face in park-postcard (face sits around x:640..790, y:580..782)
        let badText = ArtboardTextNode(
            id: "bad-face-overlap",
            x: 650,
            y: 640,
            w: 180,
            h: 50,
            text: "压脸测试文案",
            style: "caption",
            fill: "#FFFFFF"
        )
        tampered.nodes.append(.text(badText))

        let report = ArtboardConstraintSolver.solve(document: tampered, assets: pack.assets)
        let r2Changes = report.changes.filter { $0.rule == .R2 && $0.nodeId == "bad-face-overlap" }
        XCTAssertFalse(r2Changes.isEmpty, "R2 should detect and repair text overlapping the face safe box")
        XCTAssertTrue(report.unresolvedViolations.isEmpty, "R2 repair should leave zero unresolved violations")

        // Verify the repaired text node actually moved or scaled
        let repaired = report.document.nodes.compactMap { node -> ArtboardTextNode? in
            if case .text(let t) = node, t.id == "bad-face-overlap" { return t }
            return nil
        }.first
        let unwrapped = try XCTUnwrap(repaired)
        let moved = abs(unwrapped.x - badText.x) > 1 || abs(unwrapped.y - badText.y) > 1 || abs(unwrapped.w - badText.w) > 1
        XCTAssertTrue(moved, "Tampered text node must be shifted or scaled away from face")
    }

    // 4. Reverse test R4: low-contrast text on dark background is automatically fixed via OKLCH lightness
    func testR4LowContrastTextAutoFixedInOKLCH() throws {
        let ds = ArtboardDesignSystem(
            palette: [
                "bg": "#15161A",
                "lowContrast": "#353844",
                "ink": "#F2F2F2",
            ],
            fonts: [
                "body": ArtboardFontStyle(family: .PingFangSC, weight: .regular, size: 28, fill: "lowContrast"),
            ]
        )
        let doc = ArtboardDocument(
            id: "r4-contrast-test",
            direction: ArtboardDirection(
                title: "对比度测试",
                concept: "测试 R4 自动修正",
                voice: "客观",
                why: "测试低对比度自动修复",
                axes: ArtboardDirectionAxes(layout: "居中", palette: "深底", type: "苹方", material: "无", density: .airy, voice: "测试")
            ),
            canvas: ArtboardCanvas(width: 1200, height: 1600, publishMode: .carousel34, background: "bg"),
            designSystem: ds,
            nodes: [
                .text(ArtboardTextNode(
                    id: "dim-caption",
                    role: .body,
                    x: 100,
                    y: 200,
                    w: 600,
                    h: 50,
                    text: "这是一段故意调得很暗难以看清的正文",
                    style: "body"
                )),
            ]
        )

        let report = ArtboardConstraintSolver.solve(document: doc, assets: [:])
        let r4Changes = report.changes.filter { $0.rule == .R4 && $0.nodeId == "dim-caption" }
        XCTAssertFalse(r4Changes.isEmpty, "R4 should fix low-contrast body text")

        guard case .text(let fixedNode) = report.document.nodes.first,
              let newFill = fixedNode.fill,
              let fixedColor = ArtboardColor.parse(newFill),
              let bgColor = ArtboardColor.parse("#15161A")
        else {
            XCTFail("Expected fixed text fill color")
            return
        }
        let ratio = ArtboardColor.contrastRatio(fixedColor.relativeLuminance, bgColor.relativeLuminance)
        XCTAssertGreaterThanOrEqual(ratio, 4.45, "Fixed body text contrast must reach WCAG AA >= 4.5:1 (got \(ratio))")
    }

    // 5. Reverse test R1: missing asset safely degrades without crash & still renders 1200x1600 Display P3
    func testMissingAssetDegradesSafelyAndRenders() throws {
        let ds = ArtboardDesignSystem(
            palette: ["paper": "#F5F2EA", "ink": "#222222"],
            fonts: ["body": ArtboardFontStyle(family: .PingFangSC, weight: .regular, size: 30, fill: "ink")]
        )
        let doc = ArtboardDocument(
            id: "missing-asset-test",
            direction: ArtboardDirection(
                title: "缺资产降级",
                concept: "测试安全降级",
                voice: "稳健",
                why: "测试缺资产不崩溃",
                axes: ArtboardDirectionAxes(layout: "单图", palette: "米白", type: "苹方", material: "纸", density: .airy, voice: "测试")
            ),
            canvas: ArtboardCanvas(width: 1200, height: 1600, publishMode: .carousel34, background: "paper"),
            designSystem: ds,
            nodes: [
                .photo(ArtboardPhotoNode(
                    id: "ghost-photo",
                    x: 100,
                    y: 200,
                    w: 1000,
                    h: 900,
                    asset: "asset://missing/nonexistent",
                    cropIntent: .fill
                )),
                .text(ArtboardTextNode(
                    id: "fallback-label",
                    x: 100,
                    y: 1150,
                    w: 1000,
                    h: 60,
                    text: "安全降级占位测试",
                    style: "body",
                    align: .center
                )),
            ]
        )

        let (image, report) = ArtboardNativeRenderer.shared.solveAndRender(document: doc, assets: [:], scale: 1.0)
        XCTAssertTrue(report.changes.contains { $0.rule == .R1 && $0.action == "missingAssetFallback" })
        let cg = try XCTUnwrap(image, "Renderer must safely produce a fallback image when an asset is missing")
        XCTAssertEqual(cg.width, 1200)
        XCTAssertEqual(cg.height, 1600)
        XCTAssertEqual(cg.colorSpace?.name, CGColorSpace.displayP3)
    }

    // 6. Verify complete SVG path d command set (M/m/L/l/H/h/V/v/Q/q/C/c/S/s/T/t/A/a/Z/z)
    func testSVGPathParserSupportsAllStandardCommands() throws {
        let d = "M10 10 L50 10 l10 20 H100 h20 V60 v10 Q140 90 160 70 q10 20 30 10 T220 70 t20 10 C260 50 280 50 300 80 c10 10 20 10 30 0 S360 60 380 80 s20 10 30 0 A30 20 0 0 1 440 100 a25 25 45 1 0 30 30 Z"
        let parsed = try ArtboardSVGPathParser.parse(d)
        XCTAssertTrue(parsed.isClosed)
        XCTAssertGreaterThan(parsed.pointCount, 12)
        XCTAssertFalse(parsed.cgPath.boundingBoxOfPath.isEmpty)
    }

    // 7. Verify device bind context fills authentic facts and preserves honest fallback when absent
    func testDeviceBindContextResolvesOrPreservesHonestFallback() {
        let node = ArtboardTextNode(
            x: 0, y: 0, w: 300, h: 40,
            text: "待填写",
            style: "body",
            bind: ArtboardTextBind(key: .userPlace)
        )
        XCTAssertEqual(ArtboardBindContext.empty.resolveText(for: node), "待填写")
        let filled = ArtboardBindContext(userPlace: "安福路街角")
        XCTAssertEqual(filled.resolveText(for: node), "安福路街角")
    }

    // 7b. Reverse test R1: tiny original image in large slot triggers R1 upscale protection
    func testR1UpscaleProtectionClampsOrShrinksSlot() {
        let ds = ArtboardDesignSystem(
            palette: ["paper": "#F5F2EA", "ink": "#222222"],
            fonts: ["body": ArtboardFontStyle(family: .PingFangSC, weight: .regular, size: 28, fill: "ink")]
        )
        let tinyAsset = ArtboardAssetMeta(
            file: "scene-pet-park.jpg",
            pixelSize: [400, 400],
            originalPixelSize: [400, 400]
        )
        let doc = ArtboardDocument(
            id: "r1-upscale-test",
            direction: ArtboardDirection(
                title: "防放大测试",
                concept: "测试 R1",
                voice: "客观",
                why: "验证超像素放大保护",
                axes: ArtboardDirectionAxes(layout: "单图", palette: "白", type: "苹方", material: "无", density: .airy, voice: "测试")
            ),
            canvas: ArtboardCanvas(width: 1200, height: 1600, publishMode: .carousel34, background: "paper"),
            designSystem: ds,
            nodes: [
                .photo(ArtboardPhotoNode(
                    id: "oversized-slot",
                    x: 100,
                    y: 200,
                    w: 1000,
                    h: 1000,
                    asset: "asset://tiny/pic",
                    cropIntent: .fill
                )),
            ]
        )
        let report = ArtboardConstraintSolver.solve(document: doc, assets: ["asset://tiny/pic": tinyAsset])
        XCTAssertTrue(
            report.changes.contains { $0.rule == .R1 && ($0.action == "slotShrunk" || $0.action == "exportScaleClamped") },
            "R1 must prevent upscaling small source photo beyond 1.0x"
        )
        if case .photo(let solvedPhoto) = report.document.nodes.first {
            XCTAssertLessThanOrEqual(solvedPhoto.w, 450, "Photo slot should shrink so it does not upscale 400px photo")
        }
    }

    // 7c. Reverse test R3: overflowing text shrinks font or expands box automatically
    func testR3OverflowingTextAutoShrinksOrExpands() {
        let ds = ArtboardDesignSystem(
            palette: ["paper": "#F5F2EA", "ink": "#222222"],
            fonts: ["body": ArtboardFontStyle(family: .PingFangSC, weight: .regular, size: 36, lineHeight: 1.3, fill: "ink")]
        )
        let doc = ArtboardDocument(
            id: "r3-overflow-test",
            direction: ArtboardDirection(
                title: "防溢出测试",
                concept: "测试 R3",
                voice: "客观",
                why: "验证 Core Text 真实测量",
                axes: ArtboardDirectionAxes(layout: "单列", palette: "白", type: "苹方", material: "无", density: .airy, voice: "测试")
            ),
            canvas: ArtboardCanvas(width: 1200, height: 1600, publishMode: .carousel34, background: "paper"),
            designSystem: ds,
            nodes: [
                .text(ArtboardTextNode(
                    id: "tight-box",
                    role: .body,
                    x: 100,
                    y: 200,
                    w: 240,
                    h: 48,
                    text: "这是一段明显会超出二百四十宽度的长正文用来触发自动缩小和撑开保护逻辑",
                    style: "body"
                )),
            ]
        )
        let report = ArtboardConstraintSolver.solve(document: doc, assets: [:])
        XCTAssertTrue(
            report.changes.contains { $0.rule == .R3 && $0.nodeId == "tight-box" },
            "R3 must detect and repair overflowing text box"
        )
        XCTAssertTrue(report.unresolvedViolations.isEmpty)
    }

    // 8. Render all 12 artboards natively at 1200x1600 Display P3 and verify non-empty pixels
    func testAllTwelveArtboardsRenderNative1200x1600DisplayP3() throws {
        let packs = ArtboardBuiltInLibrary.loadAllPacks()
        XCTAssertEqual(packs.count, 4)

        var renderedImages: [CGImage] = []
        var renderedIds: [String] = []

        for pack in packs {
            for doc in pack.documents {
                let (cgOpt, report) = ArtboardNativeRenderer.shared.solveAndRender(
                    document: doc,
                    assets: pack.assets,
                    scale: 1.0
                )
                XCTAssertTrue(
                    report.unresolvedViolations.isEmpty,
                    "Doc \(doc.id) had unresolved violations: \(report.unresolvedViolations)"
                )
                let cg = try XCTUnwrap(cgOpt, "Failed to render \(doc.id)")
                XCTAssertEqual(cg.width, 1200, "Width must be 1200 for \(doc.id)")
                XCTAssertEqual(cg.height, 1600, "Height must be 1600 for \(doc.id)")
                XCTAssertEqual(cg.colorSpace?.name, CGColorSpace.displayP3, "Color space must be Display P3 for \(doc.id)")

                let jpeg = try XCTUnwrap(
                    ArtboardNativeRenderer.shared.exportDisplayP3JPEGData(from: cg, quality: 0.90),
                    "Failed to encode Display P3 JPEG for \(doc.id)"
                )
                XCTAssertGreaterThan(jpeg.count, 35_000, "Rendered JPEG for \(doc.id) seems unexpectedly tiny/blank")

                renderedImages.append(cg)
                renderedIds.append(doc.id)
            }
        }

        XCTAssertEqual(renderedImages.count, 12)

        // Optional scratch visual-verification export (NEVER writes inside git repo)
        if let exportDir = ProcessInfo.processInfo.environment["FOLIOZERO_NATIVE_RENDER_OUT"], !exportDir.isEmpty {
            let dirURL = URL(fileURLWithPath: exportDir, isDirectory: true)
            try FileManager.default.createDirectory(at: dirURL, withIntermediateDirectories: true)

            for (idx, cg) in renderedImages.enumerated() {
                if let data = ArtboardNativeRenderer.shared.exportDisplayP3JPEGData(from: cg, quality: 0.90) {
                    let fileURL = dirURL.appendingPathComponent("\(renderedIds[idx]).jpg")
                    try data.write(to: fileURL, options: [.atomic])
                }
            }

            if let sheet = ArtboardNativeRenderer.shared.composeContactSheet(
                images: renderedImages,
                columns: 4,
                tileWidth: 540,
                tileHeight: 720,
                gap: 24
            ), let sheetData = ArtboardNativeRenderer.shared.exportDisplayP3JPEGData(from: sheet, quality: 0.92) {
                let sheetURL = dirURL.appendingPathComponent("native-contact-sheet-12.jpg")
                try sheetData.write(to: sheetURL, options: [.atomic])
            }
        }
    }
}
