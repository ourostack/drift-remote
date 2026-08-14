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
            content: CompatibilityView(coordinator: coordinator)
                .frame(width: 393, height: 852)
                .environment(\.dynamicTypeSize, .accessibility5)
        )
        XCTAssertNotNil(compatibilityRenderer.uiImage)
    }
}
