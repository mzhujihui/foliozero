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
            "R1 must prevent upscaling small source photo beyond 1.35x"
        )
        if case .photo(let solvedPhoto) = report.document.nodes.first {
            // 400px photo at 1.35x allowed upscale (with 0.9 export scale clamp) stays <= 605px
            XCTAssertLessThanOrEqual(solvedPhoto.w, 605, "Photo slot should shrink so it does not upscale 400px photo beyond 1.35x")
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

    // MARK: - Codex Counterexample Regressions (3 Underlying Hard Bugs)

    // Bug 1: Circle mask cutting off a non-minor corner face must NOT silently pass with 0 violations;
    // solver must auto-downgrade mask to full safe rectangle and preserve the protected face pixels.
    func testBug1CircleMaskClippingCornerFaceDowngradesToSafeRectAndPreservesFace() throws {
        // Synthesize 1000x1000 white image with a bright red 100x100 block at top-left [0.02, 0.02, 0.10, 0.10]
        let width = 1000
        let height = 1000
        let srgb = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: srgb,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            XCTFail("Failed to allocate synthetic image context")
            return
        }
        ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
        // Core Graphics y-up: top-left [20..120, 20..120] in top-left coords is y=[880..980] in y-up coords
        ctx.setFillColor(CGColor(red: 1, green: 0, blue: 0, alpha: 1))
        ctx.fill(CGRect(x: 20, y: height - 120, width: 100, height: 100))
        let testCG = try XCTUnwrap(ctx.makeImage())

        let assetMeta = ArtboardAssetMeta(
            file: "synthetic-corner-face.jpg",
            pixelSize: [width, height],
            originalPixelSize: [width, height],
            faces: [
                ArtboardFaceBox(box: [0.02, 0.02, 0.10, 0.10], kind: .human, minor: false, note: "corner face"),
            ]
        )
        let ds = ArtboardDesignSystem(
            palette: ["paper": "#F5F2EA", "ink": "#222222"],
            fonts: ["body": ArtboardFontStyle(family: .PingFangSC, weight: .regular, size: 28, fill: "ink")]
        )
        let doc = ArtboardDocument(
            id: "bug1-circle-face-test",
            direction: ArtboardDirection(
                title: "圆框切脸反例",
                concept: "验证圆框切脸降级",
                voice: "客观",
                why: "反例测试",
                axes: ArtboardDirectionAxes(layout: "单图", palette: "白", type: "苹方", material: "纸", density: .airy, voice: "测试")
            ),
            canvas: ArtboardCanvas(width: 1200, height: 1600, publishMode: .carousel34, background: "paper"),
            designSystem: ds,
            nodes: [
                .photo(ArtboardPhotoNode(
                    id: "circle-hero",
                    x: 100,
                    y: 300,
                    w: 1000,
                    h: 1000,
                    asset: "asset://user/corner_face",
                    mask: ArtboardPhotoMask(shape: .circle),
                    cropIntent: .keepAllFaces,
                    zoom: 1.0
                )),
            ]
        )

        let renderer = ArtboardNativeRenderer()
        let (renderedOpt, report) = renderer.solveAndRender(
            document: doc,
            assets: ["asset://user/corner_face": assetMeta],
            imageProvider: { _ in testCG },
            scale: 1.0,
            allowPlaceholderFallback: false
        )

        XCTAssertTrue(
            report.changes.contains { $0.rule == .R1 && $0.nodeId == "circle-hero" && $0.action == "maskDowngradedToSafeRect" },
            "Solver must detect circle mask cutting off protected face and downgrade to safe rect"
        )
        XCTAssertEqual(report.protectedFaceCount, 1, "Protected face zone must survive after safe-rect downgrade")
        XCTAssertEqual(report.protectedFaceZones.count, 1)
        XCTAssertTrue(report.unresolvedViolations.isEmpty, "Downgraded safe rect should resolve cleanly")

        if case .photo(let solvedPhoto) = report.document.nodes.first {
            XCTAssertEqual(solvedPhoto.mask?.shape, .rect, "Mask must be downgraded to .rect")
        } else {
            XCTFail("Expected solved photo node")
        }

        // Verify red face pixels at canvas (170, 370) are actually preserved in rendered pixels!
        let rendered = try XCTUnwrap(renderedOpt)
        let (r, g, b) = try sampleRGB(from: rendered, atTopLeftX: 170, y: 370)
        XCTAssertGreaterThan(r, 200, "Red face block must be visible in final render (got r=\(r), g=\(g), b=\(b))")
        XCTAssertLessThan(g, 50)
        XCTAssertLessThan(b, 50)
    }

    // Bug 2: Personal real-photo render/export with missing or undecodable image MUST reject placeholder fallback
    func testBug2StrictPersonalRenderRejectsMissingOrUndecodablePhotoWithoutPlaceholder() throws {
        let ds = ArtboardDesignSystem(
            palette: ["paper": "#F5F2EA", "ink": "#222222"],
            fonts: ["body": ArtboardFontStyle(family: .PingFangSC, weight: .regular, size: 28, fill: "ink")]
        )
        // Even if `file` matches a bundled sample filename, strict mode with nil imageProvider must NOT silently fall back
        let meta = ArtboardAssetMeta(
            file: "scene-pet-park.jpg",
            pixelSize: [1200, 1600],
            originalPixelSize: [1200, 1600]
        )
        let doc = ArtboardDocument(
            id: "bug2-strict-missing-photo",
            direction: ArtboardDirection(
                title: "缺图拦截测试",
                concept: "严禁个人作品导出占位图",
                voice: "客观",
                why: "反例测试",
                axes: ArtboardDirectionAxes(layout: "单图", palette: "白", type: "苹方", material: "纸", density: .airy, voice: "测试")
            ),
            canvas: ArtboardCanvas(width: 1200, height: 1600, publishMode: .carousel34, background: "paper"),
            designSystem: ds,
            nodes: [
                .photo(ArtboardPhotoNode(
                    id: "personal-hero",
                    x: 100,
                    y: 200,
                    w: 1000,
                    h: 1000,
                    asset: "asset://personal/missing_pixels",
                    cropIntent: .fill
                )),
            ]
        )

        let renderer = ArtboardNativeRenderer()
        let (strictImg, strictReport) = renderer.solveAndRender(
            document: doc,
            assets: ["asset://personal/missing_pixels": meta],
            imageProvider: { _ in nil },
            scale: 1.0,
            allowPlaceholderFallback: false
        )
        XCTAssertNil(strictImg, "Strict personal render MUST return nil when photo pixels are missing/undecodable")
        XCTAssertFalse(strictReport.unresolvedViolations.isEmpty, "Strict mode must report R1 violation instead of silent fallback")
        XCTAssertTrue(strictReport.unresolvedViolations.contains { $0.rule == .R1 && $0.nodeId == "personal-hero" })

        // Direct render(...) in strict mode must also abort and return nil
        let directStrictImg = renderer.render(
            document: doc,
            assets: ["asset://personal/missing_pixels": meta],
            imageProvider: { _ in nil },
            scale: 1.0,
            allowPlaceholderFallback: false
        )
        XCTAssertNil(directStrictImg, "Direct render in strict mode must refuse to draw placeholder")
    }

    // Bug 3: Swapping image pixels under the same asset file identifier must NEVER serve stale cached graded pixels
    func testBug3SwappingPhotoUnderSameFileIdentifierNeverServesStaleCache() throws {
        func makeSolidImage(r: CGFloat, g: CGFloat, b: CGFloat) throws -> CGImage {
            let srgb = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
            guard let ctx = CGContext(
                data: nil,
                width: 400,
                height: 400,
                bitsPerComponent: 8,
                bytesPerRow: 400 * 4,
                space: srgb,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ) else {
                throw NSError(domain: "Test", code: 1)
            }
            ctx.setFillColor(CGColor(red: r, green: g, blue: b, alpha: 1))
            ctx.fill(CGRect(x: 0, y: 0, width: 400, height: 400))
            return try XCTUnwrap(ctx.makeImage())
        }

        let blackCG = try makeSolidImage(r: 0, g: 0, b: 0)
        let whiteCG = try makeSolidImage(r: 1, g: 1, b: 1)

        let ds = ArtboardDesignSystem(
            palette: ["paper": "#808080", "ink": "#111111"],
            fonts: ["body": ArtboardFontStyle(family: .PingFangSC, weight: .regular, size: 28, fill: "ink")]
        )
        let sharedMeta = ArtboardAssetMeta(
            file: "reused-slot-id.jpg",
            pixelSize: [400, 400],
            originalPixelSize: [400, 400]
        )
        func makeDoc(id: String) -> ArtboardDocument {
            ArtboardDocument(
                id: id,
                direction: ArtboardDirection(
                    title: "缓存隔离测试",
                    concept: "防换图串旧图",
                    voice: "客观",
                    why: "反例测试",
                    axes: ArtboardDirectionAxes(layout: "单图", palette: "灰", type: "苹方", material: "无", density: .airy, voice: "测试")
                ),
                canvas: ArtboardCanvas(width: 1200, height: 1600, publishMode: .carousel34, background: "paper"),
                designSystem: ds,
                nodes: [
                    .photo(ArtboardPhotoNode(
                        id: "slot-0",
                        x: 400,
                        y: 600,
                        w: 400,
                        h: 400,
                        asset: "asset://user/slot",
                        cropIntent: .fill,
                        grade: ArtboardPhotoGrade(saturation: 0)
                    )),
                ]
            )
        }

        let renderer = ArtboardNativeRenderer()
        let (firstOpt, _) = renderer.solveAndRender(
            document: makeDoc(id: "doc-a"),
            assets: ["asset://user/slot": sharedMeta],
            imageProvider: { _ in blackCG },
            scale: 1.0,
            allowPlaceholderFallback: false
        )
        let first = try XCTUnwrap(firstOpt)
        let (r1, g1, b1) = try sampleRGB(from: first, atTopLeftX: 600, y: 800)
        XCTAssertLessThan(r1, 20, "First render center must be black")
        XCTAssertLessThan(g1, 20)
        XCTAssertLessThan(b1, 20)

        let (secondOpt, _) = renderer.solveAndRender(
            document: makeDoc(id: "doc-b"),
            assets: ["asset://user/slot": sharedMeta],
            imageProvider: { _ in whiteCG },
            scale: 1.0,
            allowPlaceholderFallback: false
        )
        let second = try XCTUnwrap(secondOpt)
        let (r2, g2, b2) = try sampleRGB(from: second, atTopLeftX: 600, y: 800)
        XCTAssertGreaterThan(r2, 235, "Second render with white image under same file ID MUST be white, not stale black (got \(r2),\(g2),\(b2))")
        XCTAssertGreaterThan(g2, 235)
        XCTAssertGreaterThan(b2, 235)
    }

    // MARK: - Gate 0 Bugfix Regression: R4 Dark-Background Light Headline Preservation

    func testR4DarkPosterLightHeadlineNeverDarkenedByBrightCornerOverlapOrTranslucentScrim() throws {
        // Case A: Dark poster (#14161C) with bright cream headline (#F4EFE6) whose bottom-right corner clips a bright highlight rect,
        // plus Case B: Dark poster with a translucent light glass panel (#FFFFFF1E) behind a bright headline,
        // plus Case C: Dark poster with a transparent-white -> dark gradient scrim behind a bright headline at the bottom,
        // plus Case D: Dark poster with a warm medium-light headline over a dark-midtone band (must brighten upward, never darken).
        let ds = ArtboardDesignSystem(
            palette: [
                "darkBg": "#14161C",
                "cream": "#F4EFE6",
                "warmSand": "#B89A72",
                "brightPatch": "#EAEAEA",
                "glassTint": "color(display-p3 1 1 1 / 0.14)",
                "darkMid": "#4B4E56",
                "whiteCard": "#F5F2EA",
                "softLight": "#E6E2D8",
            ],
            gradients: [
                "bottomDarkScrim": ArtboardGradient(
                    x1: 0, y1: 0, x2: 0, y2: 1,
                    stops: [
                        ArtboardGradientStop(offset: 0.0, color: "#FFFFFF", opacity: 0.0),
                        ArtboardGradientStop(offset: 1.0, color: "#0D0F14", opacity: 0.92),
                    ]
                ),
            ],
            fonts: [
                "hero": ArtboardFontStyle(family: .SongtiSC, weight: .bold, size: 78, fill: "cream"),
                "heroWarm": ArtboardFontStyle(family: .SongtiSC, weight: .bold, size: 72, fill: "warmSand"),
                "cardCap": ArtboardFontStyle(family: .PingFangSC, weight: .regular, size: 26, fill: "softLight"),
            ]
        )

        let doc = ArtboardDocument(
            id: "r4-dark-poster-headline-regression",
            direction: ArtboardDirection(
                title: "深色底亮标题回归测试",
                concept: "验证深色海报上浅色大标题不被 R4 误压暗",
                voice: "客观",
                why: "回归测试",
                axes: ArtboardDirectionAxes(layout: "海报", palette: "深底亮字", type: "宋体", material: "无", density: .airy, voice: "测试")
            ),
            canvas: ArtboardCanvas(width: 1200, height: 1600, publishMode: .carousel34, background: "darkBg"),
            designSystem: ds,
            nodes: [
                // Isolated bright highlight touching only the bottom-right corner of headline A
                .rect(ArtboardRectNode(id: "corner-highlight", x: 860, y: 180, w: 220, h: 100, fill: "brightPatch")),
                .text(ArtboardTextNode(
                    id: "headline-corner-overlap",
                    role: .headline,
                    x: 80, y: 80, w: 960, h: 160,
                    text: "夜色街头纪行",
                    style: "hero"
                )),
                // Translucent glass panel on dark canvas behind headline B
                .rect(ArtboardRectNode(id: "glass-panel", x: 80, y: 320, w: 960, h: 170, fill: "glassTint")),
                .text(ArtboardTextNode(
                    id: "headline-over-glass",
                    role: .headline,
                    x: 100, y: 340, w: 920, h: 130,
                    text: "半透磨砂亮标题",
                    style: "hero"
                )),
                // Transparent-white -> opaque-dark gradient scrim with headline C over the dark bottom
                .rect(ArtboardRectNode(id: "scrim-rect", x: 80, y: 560, w: 960, h: 320, fill: "bottomDarkScrim")),
                .text(ArtboardTextNode(
                    id: "headline-over-scrim",
                    role: .headline,
                    x: 100, y: 740, w: 920, h: 120,
                    text: "渐暗底托主标题",
                    style: "hero"
                )),
                // Warm sand headline over a dark-midtone band (must brighten upward, never darken to muddy brown)
                .rect(ArtboardRectNode(id: "mid-dark-band", x: 80, y: 940, w: 960, h: 160, fill: "darkMid")),
                .text(ArtboardTextNode(
                    id: "headline-warm-brighten",
                    role: .headline,
                    x: 100, y: 960, w: 920, h: 120,
                    text: "暖沙色应提亮而非压暗",
                    style: "heroWarm"
                )),
                // Control case: light caption sitting completely inside a solid white card MUST still darken for contrast
                .rect(ArtboardRectNode(id: "solid-white-card", x: 80, y: 1180, w: 960, h: 140, fill: "whiteCard")),
                .text(ArtboardTextNode(
                    id: "caption-on-white-card",
                    role: .caption,
                    x: 100, y: 1210, w: 920, h: 60,
                    text: "白底卡片上的浅字仍应压深以保证可读性",
                    style: "cardCap"
                )),
            ]
        )

        let report = ArtboardConstraintSolver.solve(document: doc, assets: [:])
        let darkBgLum = try XCTUnwrap(ArtboardColor.parse("#14161C")).relativeLuminance
        let whiteCardLum = try XCTUnwrap(ArtboardColor.parse("#F5F2EA")).relativeLuminance

        func resolvedFillColor(id: String) throws -> ArtboardColor {
            let node = try XCTUnwrap(report.document.nodes.compactMap { n -> ArtboardTextNode? in
                if case .text(let t) = n, t.id == id { return t }
                return nil
            }.first)
            let style = report.document.resolveTextStyle(for: node)
            return report.document.designSystem.resolveSolidColor(style.fill)
        }

        // Case A: Must remain bright cream (luminance >= 0.75) and high contrast against dark background
        let colA = try resolvedFillColor(id: "headline-corner-overlap")
        XCTAssertGreaterThanOrEqual(colA.relativeLuminance, 0.75, "Dark poster headline with corner highlight overlap must stay bright, got lum=\(colA.relativeLuminance)")
        XCTAssertGreaterThanOrEqual(ArtboardColor.contrastRatio(colA.relativeLuminance, darkBgLum), 10.0)

        // Case B: Translucent white glass tint over dark canvas must NOT fool R4 into darkening the light headline
        let colB = try resolvedFillColor(id: "headline-over-glass")
        XCTAssertGreaterThanOrEqual(colB.relativeLuminance, 0.75, "Headline over translucent dark glass must stay bright, got lum=\(colB.relativeLuminance)")

        // Case C: Transparent-white -> dark gradient scrim must NOT darken the light headline at the dark bottom
        let colC = try resolvedFillColor(id: "headline-over-scrim")
        XCTAssertGreaterThanOrEqual(colC.relativeLuminance, 0.75, "Headline over bottom dark gradient scrim must stay bright, got lum=\(colC.relativeLuminance)")

        // Case D: Warm sand headline on dark-midtone band must brighten upward (not darken into muddy brown)
        let originalWarmLum = try XCTUnwrap(ArtboardColor.parse("#B89A72")).relativeLuminance
        let colD = try resolvedFillColor(id: "headline-warm-brighten")
        XCTAssertGreaterThanOrEqual(colD.relativeLuminance, originalWarmLum, "Headline on dark-mid band on dark poster must brighten upward, not darken")

        // Control case: Light caption completely on solid white card must still darken to >= 4.5:1
        let colWhiteCard = try resolvedFillColor(id: "caption-on-white-card")
        XCTAssertGreaterThanOrEqual(
            ArtboardColor.contrastRatio(colWhiteCard.relativeLuminance, whiteCardLum),
            4.45,
            "Light caption inside solid white card must still be darkened for WCAG AA contrast"
        )
    }

    func testGate0Step0DeterministicFixes() throws {
        // 1. Non-portrait fallbackTags must emit orientation shape tokens rather than `"portrait"`
        let goldenFallback = OnDevicePhotoAnalyzer.fallbackTags(for: .goldenHour, orientation: .portrait)
        XCTAssertFalse(goldenFallback.contains("portrait"))
        XCTAssertTrue(goldenFallback.contains("vertical_frame"))

        // 2. Dark serving tray under daytime coffee must NOT misclassify as `.nightScene`
        let cafeTrayCategory = OnDevicePhotoAnalyzer.inferSceneCategory(
            tags: ["tableware", "utensil", "cup", "drink", "coffee"],
            containsPrimaryPortrait: false,
            averageLuminance: 0.28,
            warmthRatio: 1.08,
            darkPixelFraction: 0.67,
            toneProfile: ToneProfile(highlightRatio: 0.13, midtoneRatio: 0.20, shadowRatio: 0.67, keyMood: .lowKey),
            containsPet: false
        )
        XCTAssertEqual(cafeTrayCategory, .daylight)

        // True outdoor night street frame without tabletop/pet exemption still classifies as `.nightScene`
        let nightStreetCategory = OnDevicePhotoAnalyzer.inferSceneCategory(
            tags: ["street", "building", "urban"],
            containsPrimaryPortrait: false,
            averageLuminance: 0.24,
            warmthRatio: 1.02,
            darkPixelFraction: 0.62
        )
        XCTAssertEqual(nightStreetCategory, .nightScene)

        // 3. `computeHeadroomRatio` penalizes hair-crown proximity to top edge
        let tightHeadroom = OnDevicePhotoAnalyzer.computeHeadroomRatio(
            saliencyBox: SaliencyBox(x: 0.18, y: 0.03, width: 0.64, height: 0.88),
            protectedBoxes: [ArtboardFaceBox(box: [0.38, 0.11, 0.24, 0.24], kind: .human)]
        )
        XCTAssertLessThan(tightHeadroom, 0.12)

        // 4. R4 dark translucent scrim `autoBadge` lifts foreground text to high-contrast off-white (>= 9:1)
        var darkPixels = [UInt8](repeating: 255, count: 64 * 64 * 4)
        for i in 0..<(64 * 64) {
            // Busy dark photo texture with local micro-highlights so R4 triggers dark `autoBadge` scrim
            let v: UInt8 = (i % 7 == 0) ? 148 : 22
            darkPixels[i * 4 + 0] = v
            darkPixels[i * 4 + 1] = v
            darkPixels[i * 4 + 2] = v
            darkPixels[i * 4 + 3] = 255
        }
        let srgb = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        let darkCtx = try XCTUnwrap(CGContext(
            data: &darkPixels,
            width: 64,
            height: 64,
            bitsPerComponent: 8,
            bytesPerRow: 64 * 4,
            space: srgb,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        let darkPhotoCG = try XCTUnwrap(darkCtx.makeImage())
        let docJSON = """
        {
          "schema": "foliozero.artboard/1.0",
          "id": "gate0-r4-dark-scrim-test",
          "direction": {
            "title": "Dark Scrim Badge Contrast",
            "concept": "R4 high-contrast off-white",
            "voice": "clean",
            "why": "regression",
            "axes": { "layout": "poster", "palette": "dark", "type": "serif", "material": "matte", "density": "airy", "voice": "clean" }
          },
          "canvas": { "width": 1200, "height": 1600, "publishMode": "carousel34", "background": "#F5F2EB", "safeInset": 48 },
          "designSystem": {
            "palette": { "ink": "#2C2E30", "paper": "#F5F2EB" },
            "fonts": {
              "title": { "family": "SongtiSC", "weight": "bold", "size": 64, "fill": "ink" }
            }
          },
          "nodes": [
            { "type": "photo", "id": "hero", "role": "hero", "x": 0, "y": 0, "w": 1200, "h": 1600, "asset": "asset://t/dark_hero", "cropIntent": "fill" },
            { "type": "text", "id": "over_dark_photo", "role": "title", "x": 96, "y": 1220, "w": 920, "h": 110, "text": "夜风与琥珀光", "style": "title" }
          ]
        }
        """
        let doc = try JSONDecoder().decode(ArtboardDocument.self, from: Data(docJSON.utf8))
        let meta = ArtboardAssetMeta(file: "asset://t/dark_hero", pixelSize: [1200, 1600], originalPixelSize: [1200, 1600])
        let report = ArtboardConstraintSolver.solve(
            document: doc,
            assets: ["asset://t/dark_hero": meta],
            imageProvider: { _ in darkPhotoCG }
        )
        let solvedText = try XCTUnwrap(report.document.nodes.compactMap { node -> ArtboardTextNode? in
            if case .text(let t) = node, t.id == "over_dark_photo" { return t }
            return nil
        }.first)
        let resolvedStyle = report.document.resolveTextStyle(for: solvedText)
        let resolvedFill = report.document.designSystem.resolveSolidColor(resolvedStyle.fill)
        XCTAssertGreaterThanOrEqual(resolvedFill.relativeLuminance, 0.78, "Dark scrim text must lift to crisp off-white, got lum=\(resolvedFill.relativeLuminance)")
    }

    func testStep1BundledEditorialFontsAndTenTopologicalSkeletons() throws {
        // 1. All 6 bundled SIL OFL-1.1 faces register in CoreText with 0 fallback
        _ = ArtboardFontRegistry.ensureBundledFontsRegistered()
        for ps in [
            "SourceHanSerifSC-Heavy",
            "SmileySans-Oblique",
            "InstrumentSerif-Regular",
            "InstrumentSerif-Italic",
            "JetBrainsMono-Regular",
            "JetBrainsMono-Medium",
            "JetBrainsMono-Bold",
        ] {
            XCTAssertTrue(ArtboardFontRegistry.isInstalledFont(postScriptName: ps), "Missing bundled font \(ps)")
        }

        // 2. All 14 high-contrast topological & flagship skeletons build and strictly render 1200x1600 Display P3 with 0 violations
        XCTAssertEqual(RealPhotoArtboardLayoutKind.allCases.count, 14)
        var px = [UInt8](repeating: 255, count: 64 * 64 * 4)
        for i in 0..<(64 * 64) { px[i * 4] = 146; px[i * 4 + 1] = 118; px[i * 4 + 2] = 96; px[i * 4 + 3] = 255 }
        let srgb = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        let sampleImg = try XCTUnwrap(CGContext(
            data: &px,
            width: 64,
            height: 64,
            bitsPerComponent: 8,
            bytesPerRow: 64 * 4,
            space: srgb,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )?.makeImage())
        let f1 = SemanticFrame(
            assetToken: "asset://step1/f1",
            aspectRatio: 0.75,
            orientation: .portrait,
            aestheticsScore: 0.86,
            sharpnessScore: 0.82,
            sceneCategory: .daylight,
            semanticTags: ["coffee", "cup"],
            dominantPalette: ["#927660", "#ECE6DC"],
            saliencyBox: SaliencyBox(x: 0.2, y: 0.2, width: 0.6, height: 0.6),
            clusterId: "c1",
            isCulled: false,
            relativeStopLabel: "01",
            capturedTimeBucket: "下午",
            headroomRatio: 0.20
        )
        let f2 = SemanticFrame(
            assetToken: "asset://step1/f2",
            aspectRatio: 1.33,
            orientation: .landscape,
            aestheticsScore: 0.83,
            sharpnessScore: 0.80,
            sceneCategory: .daylight,
            semanticTags: ["park", "grass"],
            dominantPalette: ["#5B7065", "#EAE7DF"],
            saliencyBox: SaliencyBox(x: 0.2, y: 0.2, width: 0.6, height: 0.6),
            clusterId: "c2",
            isCulled: false,
            relativeStopLabel: "02",
            capturedTimeBucket: "下午",
            headroomRatio: 0.20
        )
        for kind in RealPhotoArtboardLayoutKind.allCases {
            var draft = RealPhotoArtboardDraft(layoutKind: kind)
            draft.customTitle = "街角散步记"
            let snap = FolioSnapshot(
                tripId: "step1_matrix",
                title: "街角散步记",
                publishMode: .artboardPoster,
                frames: [f1, f2],
                userLockedCoverToken: f1.assetToken,
                artboardDraft: draft
            )
            let out = try XCTUnwrap(RealPhotoArtboardEngine.buildArtboard(from: snap, layoutOverride: kind, imageProvider: { _ in sampleImg }))
            let (cg, report) = RealPhotoArtboardEngine.render(output: out, scale: 1.0, strict: true, imageProvider: { _ in sampleImg })
            XCTAssertNotNil(cg, "Failed to render \(kind)")
            XCTAssertTrue(report.unresolvedViolations.isEmpty, "\(kind) had violations: \(report.unresolvedViolations)")
            let bundledFallbacks = report.fontFallbacks.filter {
                $0.contains("SmileySans") || $0.contains("InstrumentSerif") || $0.contains("JetBrainsMono")
            }
            XCTAssertTrue(bundledFallbacks.isEmpty, "\(kind) had bundled OFL font fallbacks: \(bundledFallbacks)")
        }
    }

    func testStep2BundledFilmLUTsAgXRollOffAndHaloRiskGuard() throws {
        // 1. All 3 bundled 33^3 .cube LUTs parse to exact 33 x 33 x 33 x 4 Float32 bytes (574,992 B)
        for lut in ArtboardFilmLUT.allCases {
            let loaded = try XCTUnwrap(ArtboardNativeRenderer.loadBundledCubeLUTData(lut), "Missing LUT \(lut.rawValue)")
            XCTAssertEqual(loaded.dimension, 33)
            XCTAssertEqual(loaded.data.count, 33 * 33 * 33 * 16)
        }

        // 2. AgX highlight roll-off + LUT softens near-clipping glare (250 -> < 248) without crushing blacks
        let glareImg = try makeTwoBandTestImage(
            width: 128,
            height: 128,
            topRGB: (250, 248, 244),
            bottomRGB: (18, 18, 20),
            splitY: 64
        )
        let graded = ArtboardNativeRenderer.shared.applyGrade(
            ArtboardPhotoGrade(lut: .portraWarm, lutIntensity: 0.65, agxRollOff: 0.55),
            to: glareImg,
            cacheKeyPrefix: "step2-lut-agx"
        )
        let (hiR, _, _) = try sampleRGB(from: graded, atTopLeftX: 64, y: 20)
        let (loR, _, _) = try sampleRGB(from: graded, atTopLeftX: 64, y: 100)
        XCTAssertLessThan(hiR, 249, "AgX + Portra LUT must compress harsh highlight glare")
        XCTAssertGreaterThan(loR, 10, "Film toe must not crush deep shadows to 0")

        // 3. Foreground mask haloRisk guard accepts clean silhouette and rejects mushy high-clutter halo mask
        var cleanMaskPx = [UInt8](repeating: 0, count: 64 * 64)
        for y in 16..<52 {
            for x in 18..<46 { cleanMaskPx[y * 64 + x] = 255 }
        }
        let grayCS = CGColorSpaceCreateDeviceGray()
        let cleanMask = try XCTUnwrap(CGContext(
            data: &cleanMaskPx, width: 64, height: 64, bitsPerComponent: 8, bytesPerRow: 64,
            space: grayCS, bitmapInfo: CGImageAlphaInfo.none.rawValue
        )?.makeImage())
        let cleanEval = ArtboardNativeRenderer.evaluateMaskHaloRisk(mask: cleanMask, source: glareImg)
        XCTAssertTrue(cleanEval.isCleanForCutout, "Clean sharp silhouette must pass haloRisk guard, got \(cleanEval)")

        var mushyMaskPx = [UInt8](repeating: 120, count: 64 * 64)
        var checkerPx = [UInt8](repeating: 255, count: 64 * 64 * 4)
        for i in 0..<(64 * 64) {
            let v: UInt8 = ((i + (i / 64)) % 2 == 0) ? 255 : 0
            checkerPx[i * 4] = v; checkerPx[i * 4 + 1] = v; checkerPx[i * 4 + 2] = v; checkerPx[i * 4 + 3] = 255
        }
        let srgb = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        let mushyMask = try XCTUnwrap(CGContext(
            data: &mushyMaskPx, width: 64, height: 64, bitsPerComponent: 8, bytesPerRow: 64,
            space: grayCS, bitmapInfo: CGImageAlphaInfo.none.rawValue
        )?.makeImage())
        let checkerImg = try XCTUnwrap(CGContext(
            data: &checkerPx, width: 64, height: 64, bitsPerComponent: 8, bytesPerRow: 64 * 4,
            space: srgb, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )?.makeImage())
        let haloEval = ArtboardNativeRenderer.evaluateMaskHaloRisk(mask: mushyMask, source: checkerImg)
        XCTAssertFalse(haloEval.isCleanForCutout, "Mushy high-contrast clutter mask must be rejected by haloRisk guard")
    }

    func testPetJournalLandscapeSubjectsKeepConsistentPolaroidBordersAndZeroViolations() throws {
        // Reproduce 05-pet: landscape hero with wide twin-cat protection boxes + landscape dog + portrait dog
        let catLandscapeImg = try makeTwoBandTestImage(width: 960, height: 720, topRGB: (210, 172, 134), bottomRGB: (64, 58, 54), splitY: 360)
        let dogLandscapeImg = try makeTwoBandTestImage(width: 960, height: 640, topRGB: (186, 152, 118), bottomRGB: (118, 108, 96), splitY: 320)
        let dogPortraitImg = try makeTwoBandTestImage(width: 720, height: 960, topRGB: (126, 156, 102), bottomRGB: (42, 44, 48), splitY: 480)

        let imagesByToken: [String: CGImage] = [
            "asset://pet_reg/cat_hero": catLandscapeImg,
            "asset://pet_reg/dog_land": dogLandscapeImg,
            "asset://pet_reg/dog_port": dogPortraitImg,
        ]

        let catFrame = SemanticFrame(
            assetToken: "asset://pet_reg/cat_hero",
            aspectRatio: 1920.0 / 1440.0,
            orientation: .landscape,
            aestheticsScore: 0.90,
            sharpnessScore: 0.88,
            sceneCategory: .indoor,
            semanticTags: ["cat", "pet", "indoor"],
            dominantPalette: ["#D2AC86", "#403A36"],
            saliencyBox: SaliencyBox(x: 0.24, y: 0.24, width: 0.75, height: 0.74),
            clusterId: "pet_1",
            isCulled: false,
            relativeStopLabel: "01",
            capturedTimeBucket: "下午",
            containsPet: true
        )
        let dogLandFrame = SemanticFrame(
            assetToken: "asset://pet_reg/dog_land",
            aspectRatio: 1920.0 / 1280.0,
            orientation: .landscape,
            aestheticsScore: 0.85,
            sharpnessScore: 0.84,
            sceneCategory: .daylight,
            semanticTags: ["dog", "pet", "outdoor"],
            dominantPalette: ["#BA9876", "#766C60"],
            saliencyBox: SaliencyBox(x: 0.05, y: 0.18, width: 0.62, height: 0.80),
            clusterId: "pet_2",
            isCulled: false,
            relativeStopLabel: "02",
            capturedTimeBucket: "下午",
            containsPet: true
        )
        let dogPortFrame = SemanticFrame(
            assetToken: "asset://pet_reg/dog_port",
            aspectRatio: 1536.0 / 2048.0,
            orientation: .portrait,
            aestheticsScore: 0.82,
            sharpnessScore: 0.85,
            sceneCategory: .daylight,
            semanticTags: ["dog", "pet", "grass"],
            dominantPalette: ["#7E9C66", "#2A2C30"],
            saliencyBox: SaliencyBox(x: 0.20, y: 0.20, width: 0.60, height: 0.65),
            clusterId: "pet_3",
            isCulled: false,
            relativeStopLabel: "03",
            capturedTimeBucket: "下午",
            containsPet: true
        )

        let localMeta: [String: FrameLocalMetadata] = [
            "asset://pet_reg/cat_hero": FrameLocalMetadata(
                detectedFaceCount: 0,
                detectedFaceBoxes: [
                    ArtboardFaceBox(box: [0.652, 0.245, 0.348, 0.742], kind: .pet, minor: false),
                    ArtboardFaceBox(box: [0.247, 0.440, 0.298, 0.322], kind: .pet, minor: false),
                ]
            ),
            "asset://pet_reg/dog_land": FrameLocalMetadata(
                detectedFaceCount: 0,
                detectedFaceBoxes: [
                    ArtboardFaceBox(box: [0.001, 0.175, 0.639, 0.816], kind: .pet, minor: false),
                ]
            ),
            "asset://pet_reg/dog_port": FrameLocalMetadata(
                detectedFaceCount: 0,
                detectedFaceBoxes: []
            ),
        ]

        let snapshot = FolioSnapshot(
            tripId: "pet_journal_regression",
            title: "",
            publishMode: .artboardPoster,
            frames: [catFrame, dogLandFrame, dogPortFrame],
            userLockedCoverToken: catFrame.assetToken,
            frameLocalMetadata: localMeta
        )

        let out = try XCTUnwrap(
            RealPhotoArtboardEngine.buildArtboard(
                from: snapshot,
                layoutOverride: .polaroidNote,
                imageProvider: { imagesByToken[$0] }
            )
        )
        let (cg, report) = RealPhotoArtboardEngine.render(
            output: out,
            scale: 1.0,
            strict: true,
            imageProvider: { imagesByToken[$0] }
        )
        XCTAssertNotNil(cg, "Polaroid layout with landscape pet subjects must render cleanly")
        XCTAssertTrue(report.unresolvedViolations.isEmpty, "Expected 0 R1-R4 violations, got: \(report.unresolvedViolations)")
        XCTAssertFalse(
            report.changes.contains(where: { $0.action == "maskDowngradedToSafeRect" }),
            "Landscape pet hero must not downgrade polaroid mask to rect: \(report.changes)"
        )

        let solvedPhotos = report.document.nodes.compactMap { node -> ArtboardPhotoNode? in
            if case .photo(let p) = node { return p }
            return nil
        }
        XCTAssertEqual(solvedPhotos.count, 3)
        for photo in solvedPhotos {
            XCTAssertEqual(photo.mask?.shape, .polaroid, "Photo \(photo.id ?? photo.asset) lost polaroid border consistency")
        }

        // Also verify Wave 1 petJournal uses crisp rectangular print edges with 0 R1-R4 violations
        let petOut = try XCTUnwrap(
            RealPhotoArtboardEngine.buildArtboard(
                from: snapshot,
                layoutOverride: .petJournal,
                imageProvider: { imagesByToken[$0] }
            )
        )
        let (petCG, petReport) = RealPhotoArtboardEngine.render(
            output: petOut,
            scale: 1.0,
            strict: true,
            imageProvider: { imagesByToken[$0] }
        )
        XCTAssertNotNil(petCG)
        XCTAssertTrue(petReport.unresolvedViolations.isEmpty)

        // Also verify R1 slotReshaped accounts for Polaroid border+chin chrome when reshaping a tight portrait slot for a wide pet box
        let tightPolaroidJSON = """
        {
          "schema": "foliozero.artboard/1.0",
          "id": "r1-polaroid-reshape-chrome-test",
          "direction": {
            "title": "Polaroid Reshape Chrome Guard",
            "concept": "Preserve polaroid border on R1 reshape",
            "voice": "clean",
            "why": "regression",
            "axes": { "layout": "poster", "palette": "warm", "type": "sans", "material": "paper", "density": "airy", "voice": "clean" }
          },
          "canvas": { "width": 1200, "height": 1600, "publishMode": "carousel34", "background": "#F5F2EB", "safeInset": 48 },
          "designSystem": {
            "palette": { "ink": "#2C2E30", "paper": "#F5F2EB" },
            "fonts": {
              "caption": { "family": "PingFangSC", "weight": "regular", "size": 24, "fill": "ink" }
            }
          },
          "nodes": [
            {
              "type": "photo",
              "id": "photo::wide_pet",
              "role": "hero",
              "x": 144,
              "y": 142,
              "w": 636,
              "h": 680,
              "asset": "asset://pet_reg/cat_hero",
              "cropIntent": "keepAllFaces",
              "mask": { "shape": "polaroid", "border": 20, "bottom": 84, "frameFill": "#FAF8F3" }
            },
            {
              "type": "text",
              "id": "note::wide_pet",
              "role": "caption",
              "x": 168,
              "y": 752,
              "w": 588,
              "h": 64,
              "text": "双猫对视",
              "style": "caption",
              "align": "center",
              "vAlign": "middle"
            }
          ]
        }
        """
        let tightDoc = try JSONDecoder().decode(ArtboardDocument.self, from: Data(tightPolaroidJSON.utf8))
        let tightMeta = ArtboardAssetMeta(
            file: "asset://pet_reg/cat_hero",
            pixelSize: [960, 720],
            originalPixelSize: [960, 720],
            faces: [
                ArtboardFaceBox(box: [0.652, 0.245, 0.348, 0.742], kind: .pet, minor: false),
                ArtboardFaceBox(box: [0.247, 0.440, 0.298, 0.322], kind: .pet, minor: false),
            ]
        )
        let tightReport = ArtboardConstraintSolver.solve(
            document: tightDoc,
            assets: ["asset://pet_reg/cat_hero": tightMeta],
            imageProvider: { _ in catLandscapeImg }
        )
        XCTAssertTrue(tightReport.unresolvedViolations.isEmpty, "Tight polaroid reshape had violations: \(tightReport.unresolvedViolations)")
        XCTAssertTrue(tightReport.changes.contains(where: { $0.action == "slotReshaped" }))
        XCTAssertFalse(tightReport.changes.contains(where: { $0.action == "maskDowngradedToSafeRect" }))
        let reshapedPhotoOpt: ArtboardPhotoNode? = tightReport.document.nodes.compactMap { node -> ArtboardPhotoNode? in
            if case .photo(let p) = node, p.id == "photo::wide_pet" { return p }
            return nil
        }.first
        let reshapedPhoto = try XCTUnwrap(reshapedPhotoOpt)
        XCTAssertEqual(reshapedPhoto.mask?.shape, .polaroid, "Reshaped polaroid must preserve polaroid mask")
        let shiftedNoteOpt: ArtboardTextNode? = tightReport.document.nodes.compactMap { node -> ArtboardTextNode? in
            if case .text(let t) = node, t.id == "note::wide_pet" { return t }
            return nil
        }.first
        let shiftedNote = try XCTUnwrap(shiftedNoteOpt)
        XCTAssertLessThanOrEqual(shiftedNote.y + shiftedNote.h, reshapedPhoto.y + reshapedPhoto.h + 4, "Bottom-chin caption must track reshaped polaroid bottom edge")
    }

    private func makeTwoBandTestImage(
        width: Int,
        height: Int,
        topRGB: (UInt8, UInt8, UInt8),
        bottomRGB: (UInt8, UInt8, UInt8),
        splitY: Int
    ) throws -> CGImage {
        var px = [UInt8](repeating: 255, count: width * height * 4)
        for y in 0..<height {
            let c = y < splitY ? topRGB : bottomRGB
            for x in 0..<width {
                let i = (y * width + x) * 4
                px[i] = c.0
                px[i + 1] = c.1
                px[i + 2] = c.2
                px[i + 3] = 255
            }
        }
        let srgb = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        let ctx = try XCTUnwrap(CGContext(
            data: &px,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: srgb,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        return try XCTUnwrap(ctx.makeImage())
    }

    private func sampleRGB(from cgImage: CGImage, atTopLeftX x: Int, y: Int) throws -> (UInt8, UInt8, UInt8) {
        let w = cgImage.width
        let h = cgImage.height
        var buf = [UInt8](repeating: 0, count: 4)
        let srgb = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: &buf,
            width: 1,
            height: 1,
            bitsPerComponent: 8,
            bytesPerRow: 4,
            space: srgb,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            throw NSError(domain: "SampleRGB", code: 1)
        }
        // Shift image so top-left pixel (x, y) lands at (0, 0) in 1x1 y-up context
        let yUp = h - 1 - y
        ctx.draw(cgImage, in: CGRect(x: -x, y: -yUp, width: w, height: h))
        return (buf[0], buf[1], buf[2])
    }
}
