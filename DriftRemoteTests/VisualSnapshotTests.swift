import SwiftUI
import UIKit
import XCTest
@testable import DriftRemote

@MainActor
final class VisualSnapshotTests: XCTestCase {
    func testEveryStateRendersUprightAndSideways() throws {
        for name in SessionKind.allCases.map(\.rawValue) + ["firstConnection", "typing", "night", "connectedMouseOnly"] {
            let coordinator = RemoteCoordinator(preferences: DriftPreferences(backend: MemoryPreferenceBackend()), fixtureName: name, haptic: { _ in })
            XCTAssertEqual(coordinator.session.fixtureName, name)
            for size in [CGSize(width: 393, height: 759), CGSize(width: 759, height: 372)] {
                let renderer = ImageRenderer(content: RemoteView(coordinator: coordinator).frame(width: size.width, height: size.height).preferredColorScheme(.dark))
                XCTAssertNotNil(renderer.uiImage, name)
            }
        }
    }
}
