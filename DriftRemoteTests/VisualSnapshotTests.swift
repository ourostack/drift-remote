import SwiftUI
import UIKit
import XCTest
@testable import DriftRemote

@MainActor
final class VisualSnapshotTests: XCTestCase {
    func testConnectedLandscapeSnapshot() throws {
        let isPad = UIDevice.current.userInterfaceIdiom == .pad
        let size = isPad ? CGSize(width: 1_376, height: 1_032) : CGSize(width: 874, height: 402)
        let coordinator = RemoteCoordinator(
            preferences: DriftPreferences(backend: MemoryPreferenceBackend()),
            fixtureName: "connected",
            haptic: { _ in }
        )
        let renderer = ImageRenderer(
            content: RemoteView(coordinator: coordinator)
                .frame(width: size.width, height: size.height)
                .preferredColorScheme(.dark)
        )
        renderer.scale = isPad ? 2 : 3

        let image = try XCTUnwrap(renderer.uiImage)
        XCTAssertGreaterThan(image.size.width, image.size.height)
        let attachment = XCTAttachment(image: image)
        attachment.name = "landscape-connected"
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    func testAccessibilityHelpAndCompatibilityLayoutsRender() throws {
        XCTAssertTrue(CompatibilityLayout.stacksVertically(for: .accessibility5))
        XCTAssertFalse(CompatibilityLayout.stacksVertically(for: .large))
        var target = TargetKind.iphone
        let targetBinding = Binding(
            get: { target },
            set: { target = $0 }
        )
        let coordinator = RemoteCoordinator(
            preferences: DriftPreferences(backend: MemoryPreferenceBackend()),
            fixtureName: "compatibilityMixed",
            haptic: { _ in }
        )
        let helpRenderer = ImageRenderer(
            content: PairingHelpView(target: targetBinding, coordinator: coordinator)
                .frame(width: 393, height: 852)
                .environment(\.dynamicTypeSize, .accessibility5)
        )
        XCTAssertNotNil(helpRenderer.uiImage)

        let compatibilityRenderer = ImageRenderer(
            content: NavigationStack {
                CompatibilityView(coordinator: coordinator)
            }
                .frame(width: 393, height: 852)
                .environment(\.dynamicTypeSize, .accessibility5)
        )
        XCTAssertNotNil(compatibilityRenderer.uiImage)

        var report = coordinator.physicalReport
        report.targetOS = .version(.init(major: 26, minor: 4, patch: 1))
        coordinator.savePhysicalReport(report)
        let reportRenderer = ImageRenderer(
            content: NavigationStack {
                TestReportView(coordinator: coordinator)
            }
                .frame(width: 393, height: 852)
                .environment(\.dynamicTypeSize, .accessibility5)
        )
        XCTAssertNotNil(reportRenderer.uiImage)

        let diagnosticsRenderer = ImageRenderer(
            content: NavigationStack {
                DiagnosticsView(coordinator: coordinator)
            }
                .frame(width: 393, height: 852)
                .environment(\.dynamicTypeSize, .accessibility5)
        )
        XCTAssertNotNil(diagnosticsRenderer.uiImage)
    }

    func testReportFieldsStackOnlyAtAccessibilitySizes() {
        XCTAssertTrue(TestReportLayout.stacksFields(for: .accessibility1))
        XCTAssertTrue(TestReportLayout.stacksFields(for: .accessibility5))
        XCTAssertFalse(TestReportLayout.stacksFields(for: .large))
        XCTAssertFalse(TestReportLayout.stacksFields(for: .xxxLarge))
    }

    func testStatusHeaderUsesIntrinsicHeightAndCompleteCopyAtAccessibilitySizes() {
        XCTAssertFalse(StatusHeaderLayout.usesIntrinsicHeight(for: .large))
        XCTAssertFalse(StatusHeaderLayout.usesIntrinsicHeight(for: .xxxLarge))
        XCTAssertTrue(StatusHeaderLayout.usesIntrinsicHeight(for: .accessibility1))
        XCTAssertTrue(StatusHeaderLayout.usesIntrinsicHeight(for: .accessibility5))

        XCTAssertEqual(StatusHeaderLayout.titleLineLimit(for: .large), 1)
        XCTAssertEqual(StatusHeaderLayout.detailLineLimit(for: .large), 2)
        XCTAssertNil(StatusHeaderLayout.titleLineLimit(for: .accessibility1))
        XCTAssertNil(StatusHeaderLayout.titleLineLimit(for: .accessibility5))
        XCTAssertNil(StatusHeaderLayout.detailLineLimit(for: .accessibility1))
        XCTAssertNil(StatusHeaderLayout.detailLineLimit(for: .accessibility5))

        XCTAssertTrue(StatusHeaderLayout.usesCompactInstructions(compact: true, dynamicTypeSize: .large))
        XCTAssertFalse(StatusHeaderLayout.usesCompactInstructions(compact: true, dynamicTypeSize: .accessibility1))
        XCTAssertFalse(StatusHeaderLayout.usesCompactInstructions(compact: true, dynamicTypeSize: .accessibility5))
        XCTAssertFalse(StatusHeaderLayout.usesCompactInstructions(compact: false, dynamicTypeSize: .large))
    }

    func testReportErrorStateRenders() {
        let backend = MemoryPreferenceBackend()
        let store = PhysicalTestReportStore(
            backend: backend,
            encoder: { _ in throw CocoaError(.fileWriteUnknown) }
        )
        let coordinator = RemoteCoordinator(
            preferences: DriftPreferences(backend: backend),
            fixtureName: "testReport",
            haptic: { _ in },
            physicalReportStore: store
        )
        coordinator.savePhysicalReport(coordinator.physicalReport)

        let renderer = ImageRenderer(
            content: NavigationStack {
                TestReportView(coordinator: coordinator)
            }
                .frame(width: 393, height: 852)
        )

        XCTAssertNotNil(renderer.uiImage)
    }
}
