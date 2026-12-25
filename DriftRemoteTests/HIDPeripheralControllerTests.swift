import CoreBluetooth
import XCTest
@testable import DriftRemote

@MainActor
final class HIDPeripheralControllerTests: XCTestCase {
    func testCoreBluetoothManagerAdapterHasSafeSimulatorBoundary() {
        let manager = CBPeripheralManager(delegate: nil, queue: .main)
        let characteristic = CBMutableCharacteristic(
            type: CBUUID(string: HIDContract.reportUUID),
            properties: [.notify],
            value: nil,
            permissions: []
        )
        XCTAssertFalse(manager.notify(Data([0]), characteristic: characteristic, centralID: UUID(), central: nil))
    }

    func testReportModeDragPressMotionAndIdempotentRelease() throws {
        let harness = try makeHarness()
        let central = UUID()
        harness.controller.subscribe(centralID: central, characteristic: harness.reportMouse)
        harness.manager.notifications.removeAll()

        XCTAssertTrue(harness.controller.beginDrag())
        XCTAssertTrue(harness.controller.sendDragMotion(x: 3, y: -2))
        XCTAssertTrue(harness.controller.endDrag())
        XCTAssertFalse(harness.controller.endDrag())
        XCTAssertEqual(harness.manager.notifications.map(\.data), [
            Data([1, 0, 0, 0]), Data([1, 3, 0xFE, 0]), Data([0, 0, 0, 0])
        ])
        XCTAssertTrue(harness.manager.notifications.allSatisfy { $0.centralID == central && $0.characteristic === harness.reportMouse })
    }

    func testBootModeDragUsesBootPackets() throws {
        let harness = try makeHarness()
        let central = UUID()
        harness.controller.writeProtocolMode(0)
        harness.controller.subscribe(centralID: central, characteristic: harness.bootMouse)
        harness.manager.notifications.removeAll()

        XCTAssertTrue(harness.controller.beginDrag())
        XCTAssertTrue(harness.controller.sendDragMotion(x: -4, y: 5))
        XCTAssertTrue(harness.controller.endDrag())
        XCTAssertEqual(harness.manager.notifications.map(\.data), [
            Data([1, 0, 0]), Data([1, 0xFC, 5]), Data([0, 0, 0])
        ])
    }

    func testAcceptedDownReservesReleaseWhenNormalQueueIsAllBarriers() throws {
        let harness = try makeHarness()
        let central = UUID()
        harness.controller.subscribe(centralID: central, characteristic: harness.reportMouse)
        harness.controller.subscribe(centralID: central, characteristic: harness.keyboard)
        harness.manager.notifications.removeAll()
        harness.manager.acceptsNotifications = false

        XCTAssertTrue(harness.controller.beginDrag())
        XCTAssertTrue((0..<54).allSatisfy { _ in harness.controller.send(RemoteKey.back.press) })
        XCTAssertFalse(harness.controller.send(RemoteKey.back.press))
        XCTAssertEqual(harness.controller.pendingReportCount, 55)
        XCTAssertTrue(harness.controller.endDrag())
        XCTAssertEqual(harness.controller.pendingReportCount, 56)
        XCTAssertTrue(harness.controller.hasPendingDragRelease)
    }

    func testHeldMotionCoalescesWithoutConsumingReleaseReservation() throws {
        let harness = try makeHarness()
        let central = UUID()
        harness.controller.subscribe(centralID: central, characteristic: harness.reportMouse)
        harness.manager.notifications.removeAll()
        harness.manager.acceptsNotifications = false

        XCTAssertTrue(harness.controller.beginDrag())
        XCTAssertTrue((0..<80).allSatisfy { index in harness.controller.sendDragMotion(x: Int8(index % 10), y: 1) })
        XCTAssertLessThanOrEqual(harness.controller.pendingReportCount, 55)
        XCTAssertTrue(harness.controller.endDrag())
        XCTAssertTrue(harness.controller.hasPendingDragRelease)
    }

    func testDelayedActionNeutralCannotConsumeDragReleaseReservation() async throws {
        let harness = try makeHarness()
        let central = UUID()
        harness.controller.subscribe(centralID: central, characteristic: harness.reportMouse)
        harness.controller.subscribe(centralID: central, characteristic: harness.keyboard)
        XCTAssertTrue(harness.controller.send(RemoteKey.back.press))
        harness.manager.acceptsNotifications = false

        XCTAssertTrue(harness.controller.beginDrag())
        XCTAssertTrue((0..<54).allSatisfy { _ in harness.controller.send(RemoteKey.back.press) })
        try await Task.sleep(for: .milliseconds(40))
        XCTAssertEqual(harness.controller.pendingReportCount, 56)
        XCTAssertTrue(harness.controller.endDrag())
        XCTAssertTrue(harness.controller.hasPendingDragRelease)
        XCTAssertEqual(harness.controller.pendingReportCount, 57)
    }

    func testBatteryAndDelayedNeutralCannotConsumeDragReleaseReservation() throws {
        let scheduler = ManualActionScheduler()
        let harness = try makeHarness(scheduler: scheduler)
        let central = UUID()
        harness.controller.subscribe(centralID: central, characteristic: harness.reportMouse)
        harness.controller.subscribe(centralID: central, characteristic: harness.keyboard)
        harness.controller.subscribe(centralID: central, characteristic: harness.battery)
        harness.manager.notifications.removeAll()

        XCTAssertTrue(harness.controller.beginDrag())
        XCTAssertTrue(harness.controller.send(RemoteKey.back.press))
        harness.manager.acceptsNotifications = false
        XCTAssertTrue((0..<55).allSatisfy { _ in harness.controller.send(RemoteKey.back.press) })
        harness.controller.batteryChanged(37)
        scheduler.runAll()

        XCTAssertTrue(harness.controller.endDrag(), "a held button must always retain its reserved release")
        XCTAssertFalse(harness.controller.endDrag())
        XCTAssertTrue(harness.controller.hasPendingDragRelease)
        XCTAssertLessThanOrEqual(harness.controller.pendingReportCount, 57)

        harness.manager.acceptsNotifications = true
        for _ in 0..<60 {
            harness.controller.managerReady()
            scheduler.runAll()
        }
        XCTAssertEqual(harness.controller.pendingReportCount, 0)
        XCTAssertEqual(harness.manager.notifications.last?.data, HIDReport.mouseNeutral.data)
    }

    func testReservedReleaseEvictsOnlyDisposableWorkAtInjectedHardCeiling() throws {
        let harness = try makeHarness(
            queueCapacity: HIDQueueCapacity(ordinary: 1, ordinaryWhileHolding: 1, maximum: 1)
        )
        let central = UUID()
        harness.controller.subscribe(centralID: central, characteristic: harness.reportMouse)
        harness.controller.subscribe(centralID: central, characteristic: harness.keyboard)
        harness.manager.notifications.removeAll()

        XCTAssertTrue(harness.controller.beginDrag())
        harness.manager.acceptsNotifications = false
        XCTAssertTrue(harness.controller.send(RemoteKey.back.press))
        XCTAssertEqual(harness.controller.pendingReportCount, 1)

        XCTAssertTrue(harness.controller.endDrag())
        XCTAssertEqual(harness.controller.pendingReportCount, 1)
        XCTAssertTrue(harness.controller.hasPendingDragRelease)
        XCTAssertEqual(harness.controller.diagnosticJournal.last?.label, .queueBackpressured)
        XCTAssertEqual(harness.controller.diagnosticJournal.last?.semantic, .action)
    }

    func testDefensiveReleaseRefusalRollsBackForRetry() throws {
        let scheduler = ManualActionScheduler()
        let harness = try makeHarness(
            scheduler: scheduler,
            queueCapacity: HIDQueueCapacity(ordinary: 1, ordinaryWhileHolding: 1, maximum: 1)
        )
        let central = UUID()
        harness.controller.subscribe(centralID: central, characteristic: harness.reportMouse)
        harness.controller.subscribe(centralID: central, characteristic: harness.keyboard)
        harness.manager.notifications.removeAll()

        XCTAssertTrue(harness.controller.beginDrag())
        XCTAssertTrue(harness.controller.send(RemoteKey.back.press))
        harness.manager.acceptsNotifications = false
        scheduler.runAll()
        XCTAssertEqual(harness.controller.pendingReportCount, 1)

        XCTAssertFalse(harness.controller.endDrag())
        XCTAssertFalse(harness.controller.hasPendingDragRelease)
        XCTAssertEqual(harness.controller.diagnosticJournal.last?.label, .queueBackpressured)
        XCTAssertEqual(harness.controller.diagnosticJournal.last?.semantic, .dragRelease)

        harness.manager.acceptsNotifications = true
        harness.controller.managerReady()
        XCTAssertTrue(harness.controller.endDrag(), "a defensive refusal must leave release ownership retryable")
        XCTAssertFalse(harness.controller.endDrag())
        XCTAssertEqual(harness.manager.notifications.last?.data, HIDReport.mouseNeutral.data)
    }

    func testTakeoverPrioritizesAnExistingExplicitDragRelease() throws {
        let harness = try makeHarness()
        let first = UUID()
        let second = UUID()
        harness.controller.subscribe(centralID: first, characteristic: harness.reportMouse)
        harness.controller.subscribe(centralID: first, characteristic: harness.keyboard)
        harness.manager.notifications.removeAll()
        harness.manager.acceptsNotifications = false

        XCTAssertTrue(harness.controller.beginDrag())
        XCTAssertTrue(harness.controller.send(RemoteKey.back.press))
        XCTAssertTrue(harness.controller.endDrag())
        XCTAssertEqual(harness.controller.pendingReportCount, 3)

        harness.controller.subscribe(centralID: second, characteristic: harness.reportMouse)
        XCTAssertEqual(harness.controller.pendingReportCount, 3)

        harness.manager.acceptsNotifications = true
        harness.controller.managerReady()
        XCTAssertEqual(Array(harness.manager.notifications.prefix(2).map(\.centralID)), [first, second])
        XCTAssertEqual(Array(harness.manager.notifications.prefix(2).map(\.data)), [
            HIDReport.mouseNeutral.data, HIDReport.mouseNeutral.data
        ])
        XCTAssertTrue(harness.controller.latestSnapshot.acceptsUserInput)
    }

    func testRepeatedTakeoverDeduplicatesTheReservedOriginRelease() throws {
        let harness = try makeHarness()
        let first = UUID()
        let second = UUID()
        let third = UUID()
        harness.controller.subscribe(centralID: first, characteristic: harness.reportMouse)
        harness.manager.notifications.removeAll()
        harness.manager.acceptsNotifications = false

        XCTAssertTrue(harness.controller.beginDrag())
        harness.controller.subscribe(centralID: second, characteristic: harness.reportMouse)
        XCTAssertEqual(harness.controller.pendingReportCount, 2)
        harness.controller.subscribe(centralID: third, characteristic: harness.reportMouse)

        XCTAssertEqual(harness.controller.pendingReportCount, 2)
        XCTAssertTrue(harness.controller.hasPendingDragRelease)
        harness.manager.acceptsNotifications = true
        harness.controller.managerReady()
        XCTAssertEqual(harness.manager.notifications.first?.centralID, first)
        XCTAssertEqual(harness.manager.notifications.first?.data, HIDReport.mouseNeutral.data)
        XCTAssertEqual(harness.manager.notifications.last?.centralID, third)
        XCTAssertEqual(harness.manager.notifications.last?.data, HIDReport.mouseNeutral.data)
        XCTAssertTrue(harness.controller.latestSnapshot.acceptsUserInput)
    }

    func testAcceptedCentralTakeoverEndsOldDragBeforeSwitching() throws {
        let harness = try makeHarness()
        let first = UUID()
        let second = UUID()
        harness.controller.subscribe(centralID: first, characteristic: harness.reportMouse)
        harness.manager.notifications.removeAll()
        XCTAssertTrue(harness.controller.beginDrag())

        harness.controller.subscribe(centralID: second, characteristic: harness.reportMouse)
        XCTAssertFalse(harness.controller.sendDragMotion(x: 2, y: 1))
        XCTAssertFalse(harness.controller.endDrag())
        XCTAssertEqual(Array(harness.manager.notifications.suffix(2).map(\.centralID)), [first, second])
        XCTAssertEqual(Array(harness.manager.notifications.suffix(2).map(\.data)), [HIDReport.mouseNeutral.data, HIDReport.mouseNeutral.data])

        harness.manager.notifications.removeAll()
        XCTAssertTrue(harness.controller.sendMotion(x: 1, y: 1))
        XCTAssertEqual(harness.manager.notifications.last?.centralID, second)
    }

    func testAcceptedClickNeutralPrecedesCentralTakeoverAndCannotBeDropped() throws {
        let scheduler = ManualActionScheduler()
        let harness = try makeHarness(scheduler: scheduler)
        let first = UUID()
        let second = UUID()
        harness.controller.subscribe(centralID: first, characteristic: harness.reportMouse)
        harness.manager.notifications.removeAll()
        XCTAssertTrue(harness.controller.sendClick())
        harness.manager.acceptsNotifications = false

        harness.controller.subscribe(centralID: second, characteristic: harness.reportMouse)
        scheduler.runAll()

        XCTAssertEqual(harness.manager.notifications.map(\.centralID), [first])
        XCTAssertEqual(harness.manager.notifications.map(\.data), [HIDReport.primaryClick.data])
        XCTAssertFalse(harness.controller.latestSnapshot.acceptsUserInput)

        harness.manager.acceptsNotifications = true
        harness.controller.managerReady()
        XCTAssertEqual(harness.manager.notifications.map(\.centralID), [first, first, second])
        XCTAssertEqual(harness.manager.notifications.map(\.data), [
            HIDReport.primaryClick.data, HIDReport.mouseNeutral.data, HIDReport.mouseNeutral.data
        ])
        XCTAssertTrue(harness.controller.latestSnapshot.acceptsUserInput)
    }

    func testReentrantTakeoverDuringAcceptedClickPressSerializesOldNeutralBeforeCandidateBaseline() throws {
        let scheduler = ManualActionScheduler()
        let harness = try makeHarness(scheduler: scheduler)
        let first = UUID()
        let second = UUID()
        harness.controller.subscribe(centralID: first, characteristic: harness.reportMouse)
        harness.manager.notifications.removeAll()
        harness.manager.onAcceptedNotification = { [weak manager = harness.manager] notification in
            guard notification.centralID == first, notification.data == HIDReport.primaryClick.data else { return }
            manager?.onAcceptedNotification = nil
            harness.controller.subscribe(centralID: second, characteristic: harness.reportMouse)
        }

        XCTAssertTrue(harness.controller.sendClick())
        scheduler.runAll()

        XCTAssertEqual(harness.manager.notifications.map(\.centralID), [first, first, second])
        XCTAssertEqual(harness.manager.notifications.map(\.data), [
            HIDReport.primaryClick.data, HIDReport.mouseNeutral.data, HIDReport.mouseNeutral.data
        ])
        XCTAssertTrue(harness.controller.latestSnapshot.acceptsUserInput)
    }

    func testBackpressuredActionNeutralRemainsTakeoverBarrierUntilAccepted() throws {
        let scheduler = ManualActionScheduler()
        let harness = try makeHarness(scheduler: scheduler)
        let first = UUID()
        let second = UUID()
        harness.controller.subscribe(centralID: first, characteristic: harness.reportMouse)
        harness.manager.notifications.removeAll()
        XCTAssertTrue(harness.controller.sendClick())
        harness.manager.acceptsNotifications = false
        scheduler.runAll()

        harness.manager.acceptsNotifications = true
        harness.controller.subscribe(centralID: second, characteristic: harness.reportMouse)
        XCTAssertEqual(harness.manager.notifications.map(\.data), [HIDReport.primaryClick.data])
        XCTAssertFalse(harness.controller.latestSnapshot.acceptsUserInput)

        harness.controller.managerReady()
        XCTAssertEqual(harness.manager.notifications.map(\.centralID), [first, first, second])
        XCTAssertEqual(harness.manager.notifications.map(\.data), [
            HIDReport.primaryClick.data, HIDReport.mouseNeutral.data, HIDReport.mouseNeutral.data
        ])
        XCTAssertTrue(harness.controller.latestSnapshot.acceptsUserInput)
    }

    func testRemovedActionRoleBeforeScheduledNeutralCompletesWaitingTakeoverWithoutTrap() throws {
        let scheduler = ManualActionScheduler()
        let harness = try makeHarness(scheduler: scheduler)
        let first = UUID()
        let second = UUID()
        harness.controller.subscribe(centralID: first, characteristic: harness.reportMouse)
        harness.controller.subscribe(centralID: first, characteristic: harness.keyboard)
        harness.manager.notifications.removeAll()
        XCTAssertTrue(harness.controller.send(RemoteKey.back.press))
        harness.controller.subscribe(centralID: second, characteristic: harness.reportMouse)

        harness.controller.unsubscribe(centralID: first, characteristic: harness.keyboard)
        scheduler.runAll()

        XCTAssertEqual(harness.manager.notifications.map(\.centralID), [first, second])
        XCTAssertEqual(harness.manager.notifications.map(\.data), [
            RemoteKey.back.press.data, HIDReport.mouseNeutral.data
        ])
        XCTAssertTrue(harness.controller.latestSnapshot.acceptsUserInput)
    }

    func testActionRoleUnsubscribeDuringPendingDragTakeoverStillReleasesOriginBeforeCandidateBaseline() throws {
        let scheduler = ManualActionScheduler()
        let harness = try makeHarness(scheduler: scheduler)
        let first = UUID()
        let second = UUID()
        harness.controller.subscribe(centralID: first, characteristic: harness.reportMouse)
        harness.controller.subscribe(centralID: first, characteristic: harness.keyboard)
        harness.manager.notifications.removeAll()

        XCTAssertTrue(harness.controller.beginDrag())
        XCTAssertTrue(harness.controller.send(RemoteKey.back.press))
        harness.controller.subscribe(centralID: second, characteristic: harness.reportMouse)

        harness.controller.unsubscribe(centralID: first, characteristic: harness.keyboard)
        scheduler.runAll()

        XCTAssertEqual(harness.manager.notifications.map(\.centralID), [first, first, first, second])
        XCTAssertEqual(harness.manager.notifications.map(\.data), [
            HIDReport.primaryClick.data,
            RemoteKey.back.press.data,
            HIDReport.mouseNeutral.data,
            HIDReport.mouseNeutral.data
        ])
        XCTAssertFalse(harness.controller.hasPendingDragRelease)
        XCTAssertTrue(harness.controller.latestSnapshot.acceptsUserInput)
    }

    func testBackpressuredNeutralIsDiscardedWhenItsRoleUnsubscribesAndTakeoverCompletes() throws {
        let scheduler = ManualActionScheduler()
        let harness = try makeHarness(scheduler: scheduler)
        let first = UUID()
        let second = UUID()
        harness.controller.subscribe(centralID: first, characteristic: harness.reportMouse)
        harness.controller.subscribe(centralID: first, characteristic: harness.keyboard)
        harness.manager.notifications.removeAll()
        XCTAssertTrue(harness.controller.send(RemoteKey.back.press))
        harness.manager.acceptsNotifications = false
        scheduler.runAll()
        harness.controller.subscribe(centralID: second, characteristic: harness.reportMouse)

        harness.manager.acceptsNotifications = true
        harness.controller.unsubscribe(centralID: first, characteristic: harness.keyboard)

        XCTAssertEqual(harness.manager.notifications.map(\.centralID), [first, second])
        XCTAssertEqual(harness.manager.notifications.map(\.data), [
            RemoteKey.back.press.data, HIDReport.mouseNeutral.data
        ])
        XCTAssertEqual(harness.controller.pendingReportCount, 0)
        XCTAssertTrue(harness.controller.latestSnapshot.acceptsUserInput)
    }

    func testActiveRoleAdditionWaitsForAcceptedActionNeutralThenStartsFreshBaselines() throws {
        let scheduler = ManualActionScheduler()
        let harness = try makeHarness(scheduler: scheduler)
        let central = UUID()
        harness.controller.subscribe(centralID: central, characteristic: harness.reportMouse)
        harness.manager.notifications.removeAll()
        XCTAssertTrue(harness.controller.sendClick())

        harness.controller.subscribe(centralID: central, characteristic: harness.keyboard)
        XCTAssertFalse(harness.controller.latestSnapshot.acceptsUserInput)
        XCTAssertEqual(harness.controller.latestSnapshot.baselinePendingRoles, [.reportKeyboard])
        scheduler.runAll()

        XCTAssertEqual(harness.manager.notifications.map(\.data), [
            HIDReport.primaryClick.data,
            HIDReport.mouseNeutral.data,
            HIDReport.mouseNeutral.data,
            HIDReport.keyboardNeutral.data
        ])
        XCTAssertTrue(harness.controller.latestSnapshot.acceptsUserInput)
        XCTAssertEqual(harness.controller.latestSnapshot.capabilities, [.pointer, .click, .drag, .scroll, .back, .type])
    }

    func testActiveRoleRemovalWaitsForUnrelatedActionNeutralThenStartsFreshBaseline() throws {
        let scheduler = ManualActionScheduler()
        let harness = try makeHarness(scheduler: scheduler)
        let central = UUID()
        harness.controller.subscribe(centralID: central, characteristic: harness.reportMouse)
        harness.controller.subscribe(centralID: central, characteristic: harness.keyboard)
        harness.manager.notifications.removeAll()
        XCTAssertTrue(harness.controller.sendClick())

        harness.controller.unsubscribe(centralID: central, characteristic: harness.keyboard)
        XCTAssertFalse(harness.controller.latestSnapshot.acceptsUserInput)
        scheduler.runAll()

        XCTAssertEqual(harness.manager.notifications.map(\.data), [
            HIDReport.primaryClick.data,
            HIDReport.mouseNeutral.data,
            HIDReport.mouseNeutral.data
        ])
        XCTAssertTrue(harness.controller.latestSnapshot.acceptsUserInput)
        XCTAssertEqual(harness.controller.latestSnapshot.capabilities, [.pointer, .click, .drag, .scroll])
    }

    func testOldMouseLossCannotPurgePendingKeyboardNeutralDuringTakeover() throws {
        let scheduler = ManualActionScheduler()
        let harness = try makeHarness(scheduler: scheduler)
        let first = UUID()
        let second = UUID()
        harness.controller.subscribe(centralID: first, characteristic: harness.reportMouse)
        harness.controller.subscribe(centralID: first, characteristic: harness.keyboard)
        harness.manager.notifications.removeAll()
        XCTAssertTrue(harness.controller.send(RemoteKey.back.press))
        harness.controller.subscribe(centralID: second, characteristic: harness.reportMouse)

        harness.controller.unsubscribe(centralID: first, characteristic: harness.reportMouse)
        scheduler.runAll()

        XCTAssertEqual(harness.manager.notifications.map(\.centralID), [first, first, second])
        XCTAssertEqual(harness.manager.notifications.map(\.data), [
            RemoteKey.back.press.data, HIDReport.keyboardNeutral.data, HIDReport.mouseNeutral.data
        ])
        XCTAssertTrue(harness.controller.latestSnapshot.acceptsUserInput)
    }

    func testSynchronousReadyReentryCannotReplayAcceptedMotion() throws {
        let harness = try makeHarness()
        let central = UUID()
        harness.controller.subscribe(centralID: central, characteristic: harness.reportMouse)
        harness.manager.notifications.removeAll()
        harness.manager.acceptsNotifications = false
        XCTAssertTrue(harness.controller.sendMotion(x: 3, y: -2))
        harness.manager.acceptsNotifications = true
        harness.manager.onAcceptedNotification = { [weak manager = harness.manager] notification in
            guard notification.data == HIDReport.mouse(x: 3, y: -2).data else { return }
            manager?.onAcceptedNotification = nil
            harness.controller.managerReady()
        }

        harness.controller.managerReady()

        XCTAssertEqual(harness.manager.notifications.map(\.data), [HIDReport.mouse(x: 3, y: -2).data])
        XCTAssertEqual(harness.controller.pendingReportCount, 0)
    }

    func testLifecycleTransitionCommitsBeforeNeutralCallbackCanReenter() throws {
        let harness = try makeHarness()
        let central = UUID()
        harness.controller.subscribe(centralID: central, characteristic: harness.reportMouse)
        XCTAssertTrue(harness.controller.beginDrag())
        let beforeEpoch = harness.controller.latestSnapshot.connectionEpoch
        harness.manager.onAcceptedNotification = { [weak manager = harness.manager] notification in
            guard notification.data == HIDReport.mouseNeutral.data else { return }
            manager?.onAcceptedNotification = nil
            harness.controller.setApplicationActive(false)
        }

        harness.controller.setApplicationActive(false)

        XCTAssertEqual(harness.controller.latestSnapshot.connectionEpoch, beforeEpoch + 1)
        XCTAssertEqual(harness.controller.latestSnapshot.targetControl, .suspended)
        XCTAssertFalse(harness.controller.latestSnapshot.acceptsUserInput)
    }

    func testLifecycleTransitionReplaysReentrantUnsubscribeBeforeForegroundCanReopenInput() throws {
        let harness = try makeHarness()
        let central = UUID()
        harness.controller.subscribe(centralID: central, characteristic: harness.reportMouse)
        XCTAssertTrue(harness.controller.beginDrag())
        harness.manager.onAcceptedNotification = { [weak manager = harness.manager] notification in
            guard notification.data == HIDReport.mouseNeutral.data else { return }
            manager?.onAcceptedNotification = nil
            harness.controller.unsubscribe(centralID: central, characteristic: harness.reportMouse)
        }

        harness.controller.setApplicationActive(false)
        harness.controller.setApplicationActive(true)

        XCTAssertFalse(harness.controller.latestSnapshot.hasActiveCentral)
        XCTAssertTrue(harness.controller.latestSnapshot.activeSubscribedRoles.isEmpty)
        XCTAssertFalse(harness.controller.latestSnapshot.acceptsUserInput)
        XCTAssertFalse(harness.controller.sendMotion(x: 1, y: 1))
    }

    func testLifecycleTransitionReplaysReentrantSubscribeIntoForegroundBaselines() throws {
        let harness = try makeHarness()
        let central = UUID()
        harness.controller.subscribe(centralID: central, characteristic: harness.reportMouse)
        XCTAssertTrue(harness.controller.beginDrag())
        harness.manager.onAcceptedNotification = { [weak manager = harness.manager] notification in
            guard notification.data == HIDReport.mouseNeutral.data else { return }
            manager?.onAcceptedNotification = nil
            harness.controller.subscribe(centralID: central, characteristic: harness.keyboard)
        }

        harness.controller.setApplicationActive(false)
        harness.controller.setApplicationActive(true)

        XCTAssertEqual(harness.controller.latestSnapshot.activeSubscribedRoles, [.reportMouse, .reportKeyboard])
        XCTAssertEqual(harness.controller.latestSnapshot.capabilities, [.pointer, .click, .drag, .scroll, .back, .type])
        XCTAssertTrue(harness.controller.latestSnapshot.acceptsUserInput)
    }

    func testStopCommitsBeforeNeutralCallbackCanReenter() throws {
        let harness = try makeHarness()
        let central = UUID()
        harness.controller.subscribe(centralID: central, characteristic: harness.reportMouse)
        XCTAssertTrue(harness.controller.beginDrag())
        let stopAdvertisingBefore = harness.manager.stopAdvertisingCount
        let removeAllServicesBefore = harness.manager.removeAllServicesCount
        harness.manager.onAcceptedNotification = { [weak manager = harness.manager] notification in
            guard notification.data == HIDReport.mouseNeutral.data else { return }
            manager?.onAcceptedNotification = nil
            harness.controller.stop()
        }

        harness.controller.stop()

        XCTAssertEqual(harness.controller.diagnosticJournal.filter { $0.label == .controllerStopped }.count, 1)
        XCTAssertEqual(harness.manager.stopAdvertisingCount, stopAdvertisingBefore + 1)
        XCTAssertEqual(harness.manager.removeAllServicesCount, removeAllServicesBefore + 1)
    }

    func testManagerStateTransitionCommitsBeforeNeutralCallbackCanReenter() throws {
        let harness = try makeHarness()
        let central = UUID()
        harness.controller.subscribe(centralID: central, characteristic: harness.reportMouse)
        XCTAssertTrue(harness.controller.beginDrag())
        let beforeEpoch = harness.controller.latestSnapshot.connectionEpoch
        harness.manager.onAcceptedNotification = { [weak manager = harness.manager] notification in
            guard notification.data == HIDReport.mouseNeutral.data else { return }
            manager?.onAcceptedNotification = nil
            harness.controller.managerStateDidChange(.poweredOff)
        }

        harness.controller.managerStateDidChange(.poweredOff)

        XCTAssertEqual(harness.controller.latestSnapshot.managerState, .poweredOff)
        XCTAssertEqual(harness.controller.latestSnapshot.connectionEpoch, beforeEpoch + 2)
        XCTAssertEqual(
            harness.controller.diagnosticJournal.filter { $0.label == .managerChanged && $0.managerState == .poweredOff }.count,
            1
        )
    }

    func testControlPointTransitionCommitsBeforeNeutralCallbackCanReenter() throws {
        let harness = try makeHarness()
        let central = UUID()
        harness.controller.subscribe(centralID: central, characteristic: harness.reportMouse)
        XCTAssertTrue(harness.controller.beginDrag())
        let beforeEpoch = harness.controller.latestSnapshot.connectionEpoch
        harness.manager.onAcceptedNotification = { [weak manager = harness.manager] notification in
            guard notification.data == HIDReport.mouseNeutral.data else { return }
            manager?.onAcceptedNotification = nil
            harness.controller.writeControlPoint(0)
        }

        harness.controller.writeControlPoint(0)

        XCTAssertEqual(harness.controller.latestSnapshot.targetControl, .suspended)
        XCTAssertEqual(harness.controller.latestSnapshot.connectionEpoch, beforeEpoch + 1)
        XCTAssertEqual(harness.controller.diagnosticJournal.filter { $0.label == .suspended }.count, 1)
    }

    func testProtocolModeTransitionCommitsBeforeNeutralCallbackCanReenter() throws {
        let harness = try makeHarness()
        let central = UUID()
        harness.controller.subscribe(centralID: central, characteristic: harness.bootMouse)
        harness.controller.subscribe(centralID: central, characteristic: harness.reportMouse)
        XCTAssertTrue(harness.controller.beginDrag())
        let beforeEpoch = harness.controller.latestSnapshot.connectionEpoch
        harness.manager.onAcceptedNotification = { [weak manager = harness.manager] notification in
            guard notification.data == HIDReport.mouseNeutral.data else { return }
            manager?.onAcceptedNotification = nil
            harness.controller.writeProtocolMode(0)
        }

        harness.controller.writeProtocolMode(0)

        XCTAssertEqual(harness.controller.latestSnapshot.protocolMode, .boot)
        XCTAssertEqual(harness.controller.latestSnapshot.connectionEpoch, beforeEpoch + 1)
        XCTAssertEqual(harness.controller.diagnosticJournal.filter { $0.label == .modeChanged }.count, 1)
    }

    func testPendingCandidateUnsubscribeKeepsOldCentralGatedUntilReleaseAndRebaseline() throws {
        let harness = try makeHarness()
        let first = UUID()
        let candidate = UUID()
        harness.controller.subscribe(centralID: first, characteristic: harness.reportMouse)
        XCTAssertTrue(harness.controller.beginDrag())
        harness.manager.notifications.removeAll()
        harness.manager.acceptsNotifications = false

        harness.controller.subscribe(centralID: candidate, characteristic: harness.reportMouse)
        harness.controller.unsubscribe(centralID: candidate, characteristic: harness.reportMouse)

        XCTAssertFalse(harness.controller.latestSnapshot.acceptsUserInput)
        XCTAssertFalse(harness.controller.sendDragMotion(x: 2, y: 1))
        XCTAssertFalse(harness.controller.sendMotion(x: 2, y: 1))

        harness.manager.acceptsNotifications = true
        harness.controller.managerReady()
        XCTAssertEqual(harness.manager.notifications.map(\.centralID), [first, first])
        XCTAssertEqual(harness.manager.notifications.map(\.data), [
            HIDReport.mouseNeutral.data, HIDReport.mouseNeutral.data
        ])
        XCTAssertTrue(harness.controller.latestSnapshot.acceptsUserInput)
    }

    func testTakeoverWithoutDragSwitchesImmediatelyAndBaselinesCandidate() throws {
        let harness = try makeHarness()
        let first = UUID()
        let second = UUID()
        harness.controller.subscribe(centralID: first, characteristic: harness.reportMouse)
        harness.manager.notifications.removeAll()

        harness.controller.subscribe(centralID: second, characteristic: harness.reportMouse)

        XCTAssertEqual(harness.manager.notifications.map(\.centralID), [second])
        XCTAssertEqual(harness.manager.notifications.map(\.data), [HIDReport.mouseNeutral.data])
        XCTAssertTrue(harness.controller.latestSnapshot.acceptsUserInput)
    }

    func testOriginUnsubscribeNeutralizesLocallyAndAllowsFallback() throws {
        let harness = try makeHarness()
        let first = UUID()
        let second = UUID()
        harness.controller.subscribe(centralID: first, characteristic: harness.reportMouse)
        XCTAssertTrue(harness.controller.beginDrag())
        harness.controller.subscribe(centralID: second, characteristic: harness.reportMouse)
        harness.controller.unsubscribe(centralID: first, characteristic: harness.reportMouse)
        XCTAssertFalse(harness.controller.endDrag())

        harness.manager.notifications.removeAll()
        XCTAssertTrue(harness.controller.sendMotion(x: 1, y: 1))
        XCTAssertEqual(harness.manager.notifications.last?.centralID, second)
    }

    func testOriginUnsubscribeCompletesBackpressuredTakeover() throws {
        let harness = try makeHarness()
        let first = UUID()
        let second = UUID()
        harness.controller.subscribe(centralID: first, characteristic: harness.reportMouse)
        XCTAssertTrue(harness.controller.beginDrag())
        harness.manager.notifications.removeAll()
        harness.manager.acceptsNotifications = false

        harness.controller.subscribe(centralID: second, characteristic: harness.reportMouse)
        harness.controller.unsubscribe(centralID: first, characteristic: harness.reportMouse)

        XCTAssertFalse(harness.controller.latestSnapshot.acceptsUserInput)
        harness.manager.acceptsNotifications = true
        harness.controller.managerReady()
        XCTAssertEqual(harness.manager.notifications.map(\.centralID), [second])
        XCTAssertEqual(harness.manager.notifications.map(\.data), [HIDReport.mouseNeutral.data])
        XCTAssertTrue(harness.controller.latestSnapshot.acceptsUserInput)
    }

    func testSuspendAndModeChangeAttemptOriginReleaseBeforeTransition() throws {
        let harness = try makeHarness()
        let central = UUID()
        harness.controller.subscribe(centralID: central, characteristic: harness.reportMouse)
        harness.controller.subscribe(centralID: central, characteristic: harness.bootMouse)
        XCTAssertTrue(harness.controller.beginDrag())
        harness.manager.notifications.removeAll()

        harness.controller.writeControlPoint(0)
        XCTAssertEqual(harness.manager.notifications.last?.data, Data([0, 0, 0, 0]))
        harness.controller.writeControlPoint(1)
        XCTAssertTrue(harness.controller.beginDrag())
        harness.controller.writeProtocolMode(0)
        XCTAssertEqual(Array(harness.manager.notifications.suffix(2).map(\.data)), [
            Data([0, 0, 0, 0]), Data([0, 0, 0])
        ])

        harness.manager.notifications.removeAll()
        XCTAssertTrue(harness.controller.beginDrag())
        XCTAssertTrue(harness.controller.endDrag())
        XCTAssertEqual(harness.manager.notifications.last?.data, Data([0, 0, 0]))
    }

    func testPowerLossAndStopCannotReplayStalePress() throws {
        let poweredOff = try makeHarness()
        let central = UUID()
        poweredOff.controller.subscribe(centralID: central, characteristic: poweredOff.reportMouse)
        XCTAssertTrue(poweredOff.controller.beginDrag())
        poweredOff.controller.managerStateDidChange(.poweredOff)
        XCTAssertFalse(poweredOff.controller.endDrag())
        poweredOff.controller.managerStateDidChange(.poweredOn)
        XCTAssertEqual(poweredOff.manager.addedServices.count, 3)

        let stopping = try makeHarness()
        stopping.controller.subscribe(centralID: central, characteristic: stopping.reportMouse)
        XCTAssertTrue(stopping.controller.beginDrag())
        stopping.manager.notifications.removeAll()
        stopping.controller.stop()
        XCTAssertEqual(stopping.manager.notifications.last?.data, Data([0, 0, 0, 0]))
        XCTAssertTrue(stopping.manager.didRemoveAllServices)
        XCTAssertFalse(stopping.controller.endDrag())
    }

    func testTerminalManagerStatesDiscardInstalledDatabaseBeforeRecovery() throws {
        for state in [CBManagerState.unauthorized, .unsupported, .resetting] {
            let harness = try makeHarness()
            let priorAdds = harness.manager.addedServices.count

            harness.controller.managerStateDidChange(state)
            harness.controller.managerStateDidChange(.poweredOn)

            XCTAssertEqual(harness.manager.addedServices.count, priorAdds + 1)
        }
    }

    func testRestoredGraphOwnedBeforePoweredOnSurvivesPowerOnAndStartsFreshEpoch() throws {
        let donor = try makeHarness()
        let manager = FakePeripheralManager()
        let controller = HIDPeripheralController(managerFactory: { _ in manager })
        controller.start()
        controller.restore(services: [donor.batteryService, donor.hidService])
        let restoredEpoch = controller.latestSnapshot.connectionEpoch

        controller.managerStateDidChange(.poweredOn)

        XCTAssertEqual(controller.latestSnapshot.databasePhase, .ready)
        XCTAssertEqual(controller.latestSnapshot.databaseOrigin, .restored)
        XCTAssertGreaterThan(controller.latestSnapshot.connectionEpoch, restoredEpoch)
        XCTAssertTrue(manager.addedServices.isEmpty)
        XCTAssertEqual(manager.removeAllServicesCount, 0)
        controller.stop()
        donor.controller.stop()
    }

    func testRestorationReconstructsRepeatedReportRolesAndBaselines() async throws {
        let harness = try makeHarness()
        let central = UUID()
        harness.controller.subscribe(centralID: central, characteristic: harness.reportMouse)
        XCTAssertTrue(harness.controller.beginDrag())
        harness.controller.restore(services: [harness.batteryService, harness.hidService])
        XCTAssertFalse(harness.controller.endDrag())

        harness.manager.notifications.removeAll()
        harness.controller.subscribe(centralID: central, characteristic: harness.reportMouse)
        harness.controller.subscribe(centralID: central, characteristic: harness.keyboard)
        harness.controller.subscribe(centralID: central, characteristic: harness.consumer)
        XCTAssertEqual(harness.manager.notifications.map(\.data), [
            Data([0, 0, 0, 0]),
            Data([0, 0, 0, 0]), Data(repeating: 0, count: 8),
            Data([0, 0, 0, 0]), Data(repeating: 0, count: 8), Data([0, 0])
        ])
        harness.manager.notifications.removeAll()
        XCTAssertTrue(harness.controller.send(RemoteKey.back.press))
        try await Task.sleep(for: .milliseconds(40))
        XCTAssertTrue(harness.controller.send(RemoteKey.home.press))
        try await Task.sleep(for: .milliseconds(40))
        XCTAssertTrue(harness.controller.send(RemoteKey.playPause.press))
        XCTAssertTrue(harness.manager.notifications.contains { $0.characteristic === harness.keyboard && $0.data == RemoteKey.back.press.data })
        XCTAssertTrue(harness.manager.notifications.contains { $0.characteristic === harness.consumer && $0.data == RemoteKey.home.press.data })
    }

    func testRestoredDatabaseSurvivesFollowingPoweredOnCallback() throws {
        let harness = try makeHarness()
        let addedBeforeRestore = harness.manager.addedServices.count
        let removalsBeforeRestore = harness.manager.removeAllServicesCount

        harness.controller.restore(services: [harness.batteryService, harness.hidService])
        harness.controller.managerStateDidChange(.poweredOn)

        XCTAssertEqual(harness.manager.addedServices.count, addedBeforeRestore)
        XCTAssertEqual(harness.manager.removeAllServicesCount, removalsBeforeRestore)
    }

    func testDuplicateRestorationOfOwnedGraphPreservesActiveTopologyAndCounters() throws {
        let harness = try makeHarness()
        let advertisement: [String: Any] = [
            CBAdvertisementDataLocalNameKey: HIDContract.advertisedName,
            CBAdvertisementDataServiceUUIDsKey: [CBUUID(string: HIDContract.hidServiceUUID)]
        ]
        harness.controller.restore(
            services: [harness.batteryService, harness.hidService],
            advertisementData: advertisement
        )
        let central = UUID()
        harness.controller.subscribe(centralID: central, characteristic: harness.reportMouse)
        harness.manager.notifications.removeAll()
        let before = harness.controller.latestSnapshot
        let journalBefore = harness.controller.diagnosticJournal

        harness.controller.restore(
            services: [harness.hidService, harness.batteryService],
            advertisementData: advertisement
        )

        XCTAssertEqual(harness.controller.latestSnapshot, before)
        XCTAssertEqual(harness.controller.diagnosticJournal, journalBefore)
        XCTAssertTrue(harness.controller.latestSnapshot.acceptsUserInput)
        XCTAssertTrue(harness.controller.sendMotion(x: 1, y: -1))
        XCTAssertEqual(harness.manager.notifications.map(\.data), [HIDReport.mouse(x: 1, y: -1).data])
    }

    func testDuplicateRestorationUpdatesAdvertisingTruthWithoutReplacingTopology() throws {
        let harness = try makeHarness()
        let advertisement: [String: Any] = [
            CBAdvertisementDataLocalNameKey: HIDContract.advertisedName,
            CBAdvertisementDataServiceUUIDsKey: [CBUUID(string: HIDContract.hidServiceUUID)]
        ]
        harness.controller.restore(
            services: [harness.batteryService, harness.hidService],
            advertisementData: advertisement
        )
        let central = UUID()
        harness.controller.subscribe(centralID: central, characteristic: harness.reportMouse)
        let before = harness.controller.latestSnapshot
        let advertisingRequestsBefore = harness.manager.startAdvertisingCount

        harness.controller.restore(services: [harness.hidService, harness.batteryService])

        XCTAssertFalse(harness.controller.latestSnapshot.isAdvertising)
        XCTAssertEqual(harness.controller.latestSnapshot.databaseGeneration, before.databaseGeneration)
        XCTAssertEqual(harness.controller.latestSnapshot.connectionEpoch, before.connectionEpoch)
        XCTAssertEqual(harness.controller.latestSnapshot.activeSubscribedRoles, before.activeSubscribedRoles)
        XCTAssertEqual(harness.manager.startAdvertisingCount, advertisingRequestsBefore + 1)

        harness.controller.restore(
            services: [harness.batteryService, harness.hidService],
            advertisementData: advertisement
        )

        XCTAssertTrue(harness.controller.latestSnapshot.isAdvertising)
        XCTAssertEqual(harness.controller.latestSnapshot.databaseGeneration, before.databaseGeneration)
        XCTAssertEqual(harness.controller.latestSnapshot.connectionEpoch, before.connectionEpoch)
        XCTAssertTrue(harness.controller.latestSnapshot.acceptsUserInput)
    }

    func testLifecycleTransitionReplaysReentrantRestorationAfterCommit() throws {
        let harness = try makeHarness()
        let central = UUID()
        let advertisement: [String: Any] = [
            CBAdvertisementDataLocalNameKey: HIDContract.advertisedName,
            CBAdvertisementDataServiceUUIDsKey: [CBUUID(string: HIDContract.hidServiceUUID)]
        ]
        harness.controller.subscribe(centralID: central, characteristic: harness.reportMouse)
        XCTAssertTrue(harness.controller.beginDrag())
        harness.manager.onAcceptedNotification = { [weak manager = harness.manager] notification in
            guard notification.data == HIDReport.mouseNeutral.data else { return }
            manager?.onAcceptedNotification = nil
            harness.controller.restore(
                services: [harness.batteryService, harness.hidService],
                advertisementData: advertisement
            )
        }

        harness.controller.setApplicationActive(false)

        XCTAssertEqual(harness.controller.latestSnapshot.databasePhase, .ready)
        XCTAssertEqual(harness.controller.latestSnapshot.databaseOrigin, .restored)
        XCTAssertEqual(harness.controller.latestSnapshot.targetControl, .suspended)
        XCTAssertFalse(harness.controller.latestSnapshot.acceptsUserInput)
        XCTAssertEqual(harness.controller.diagnosticJournal.last?.label, .restorationAdopted)
    }

    func testDuplicateRestorationWithMutatedOwnedGraphRejectsTheIdempotentFastPath() throws {
        let harness = try makeHarness()
        let advertisement: [String: Any] = [
            CBAdvertisementDataLocalNameKey: HIDContract.advertisedName,
            CBAdvertisementDataServiceUUIDsKey: [CBUUID(string: HIDContract.hidServiceUUID)]
        ]
        harness.controller.restore(
            services: [harness.batteryService, harness.hidService],
            advertisementData: advertisement
        )
        let priorAdds = harness.manager.addedServices.count
        let priorRemovals = harness.manager.removeAllServicesCount
        harness.reportMouse.descriptors = []

        harness.controller.restore(
            services: [harness.batteryService, harness.hidService],
            advertisementData: advertisement
        )

        XCTAssertEqual(harness.controller.latestSnapshot.databasePhase, .installing)
        XCTAssertEqual(harness.controller.latestSnapshot.databaseOrigin, .none)
        XCTAssertEqual(harness.manager.addedServices.count, priorAdds + 1)
        XCTAssertEqual(harness.manager.removeAllServicesCount, priorRemovals + 1)
    }

    func testRefusedReleaseOnDestructiveTransitionNeutralizesLocally() throws {
        let harness = try makeHarness()
        let central = UUID()
        harness.controller.subscribe(centralID: central, characteristic: harness.reportMouse)
        XCTAssertTrue(harness.controller.beginDrag())
        harness.manager.acceptsNotifications = false
        harness.controller.writeProtocolMode(0)
        XCTAssertFalse(harness.controller.endDrag())
        harness.manager.acceptsNotifications = true
        harness.controller.subscribe(centralID: central, characteristic: harness.bootMouse)
        harness.manager.notifications.removeAll()
        XCTAssertTrue(harness.controller.sendMotion(x: 1, y: 1))
        XCTAssertEqual(harness.manager.notifications.last?.data, Data([0, 1, 1]))
    }

    func testFullQueueRefusesDragPressBeforeStateOwnership() throws {
        let harness = try makeHarness()
        let central = UUID()
        harness.controller.subscribe(centralID: central, characteristic: harness.reportMouse)
        harness.controller.subscribe(centralID: central, characteristic: harness.keyboard)
        harness.manager.acceptsNotifications = false

        XCTAssertTrue((0..<56).allSatisfy { _ in harness.controller.send(RemoteKey.back.press) })
        XCTAssertEqual(harness.controller.pendingReportCount, 56)
        XCTAssertFalse(harness.controller.beginDrag())
        XCTAssertFalse(harness.controller.endDrag())
    }

    func testScrollUsesWheelOnlyAndCoalescesOnlyAdjacentWorkAtQueueClamp() throws {
        let harness = try makeHarness()
        let central = UUID()
        harness.controller.subscribe(centralID: central, characteristic: harness.reportMouse)
        harness.manager.notifications.removeAll()
        harness.manager.acceptsNotifications = false

        XCTAssertTrue(harness.controller.sendScroll(detents: 8))
        XCTAssertTrue(harness.controller.sendScroll(detents: 8))
        XCTAssertTrue(harness.controller.sendScroll(detents: 8))
        XCTAssertTrue(harness.controller.sendScroll(detents: 8))
        XCTAssertTrue(harness.controller.sendScroll(detents: 8))
        XCTAssertEqual(harness.controller.pendingReportCount, 1)

        harness.manager.acceptsNotifications = true
        harness.controller.managerReady()

        XCTAssertEqual(harness.manager.notifications.map(\.data), [Data([0, 0, 0, 32])])
    }

    func testOpposingAdjacentScrollCancelsWithoutSendingAZeroReport() throws {
        let harness = try makeHarness()
        let central = UUID()
        harness.controller.subscribe(centralID: central, characteristic: harness.reportMouse)
        harness.manager.notifications.removeAll()
        harness.manager.acceptsNotifications = false

        XCTAssertTrue(harness.controller.sendScroll(detents: 3))
        XCTAssertTrue(harness.controller.sendScroll(detents: -3))
        XCTAssertEqual(harness.controller.pendingReportCount, 0)

        harness.manager.acceptsNotifications = true
        harness.controller.managerReady()
        XCTAssertTrue(harness.manager.notifications.isEmpty)
    }

    func testScrollCannotCoalesceAcrossActionBarrierOrPassDragRelease() throws {
        let scheduler = ManualActionScheduler()
        let harness = try makeHarness(scheduler: scheduler)
        let central = UUID()
        harness.controller.subscribe(centralID: central, characteristic: harness.reportMouse)
        harness.manager.notifications.removeAll()
        harness.manager.acceptsNotifications = false

        XCTAssertTrue(harness.controller.sendScroll(detents: 3))
        XCTAssertTrue(harness.controller.sendClick())
        XCTAssertTrue(harness.controller.sendScroll(detents: 4))
        XCTAssertEqual(harness.controller.pendingReportCount, 3)

        harness.manager.acceptsNotifications = true
        harness.controller.managerReady()
        scheduler.runAll()

        XCTAssertEqual(harness.manager.notifications.map(\.data), [
            Data([0, 0, 0, 3]),
            HIDReport.primaryClick.data,
            HIDReport.mouseNeutral.data,
            Data([0, 0, 0, 4])
        ])

        harness.manager.notifications.removeAll()
        XCTAssertTrue(harness.controller.beginDrag())
        harness.manager.acceptsNotifications = false
        XCTAssertFalse(harness.controller.sendScroll(detents: 1))
        XCTAssertTrue(harness.controller.endDrag())
        harness.manager.acceptsNotifications = true
        harness.controller.managerReady()
        XCTAssertEqual(harness.manager.notifications.last?.data, HIDReport.mouseNeutral.data)
    }

    func testScrollIsReportOnlyAndQueuedScrollCannotCrossEpoch() throws {
        let harness = try makeHarness()
        let central = UUID()
        harness.controller.subscribe(centralID: central, characteristic: harness.reportMouse)
        harness.manager.notifications.removeAll()
        harness.manager.acceptsNotifications = false

        XCTAssertTrue(harness.controller.sendScroll(detents: -2))
        XCTAssertEqual(harness.controller.pendingReportCount, 1)
        harness.controller.setApplicationActive(false)
        harness.controller.setApplicationActive(true)
        harness.manager.acceptsNotifications = true
        harness.controller.managerReady()
        XCTAssertFalse(harness.manager.notifications.contains { $0.data == Data([0, 0, 0, 0xFE]) })

        harness.controller.subscribe(centralID: central, characteristic: harness.bootMouse)
        harness.controller.writeProtocolMode(0)
        XCTAssertFalse(harness.controller.sendScroll(detents: 1))
        XCTAssertFalse(harness.controller.latestSnapshot.capabilities.contains(.scroll))
    }

    func testClickAndReadinessRepublishUseLiveSubscription() async throws {
        let harness = try makeHarness()
        let recorder = PeripheralSnapshotRecorder()
        harness.controller.delegate = recorder
        let central = UUID()
        harness.controller.subscribe(centralID: central, characteristic: harness.reportMouse)
        harness.manager.notifications.removeAll()

        XCTAssertTrue(harness.controller.sendClick())
        try await Task.sleep(for: .milliseconds(100))
        XCTAssertEqual(harness.manager.notifications.map(\.data), [HIDReport.primaryClick.data, HIDReport.mouseNeutral.data])
        let publicationCount = recorder.snapshots.count
        harness.controller.republishReadiness()
        XCTAssertEqual(recorder.snapshots.count, publicationCount)
    }

    func testOutOfPhaseServiceFailureIsIgnoredWithoutDestroyingLiveTransport() throws {
        let harness = try makeHarness()
        let central = UUID()
        harness.controller.subscribe(centralID: central, characteristic: harness.reportMouse)
        XCTAssertTrue(harness.controller.beginDrag())
        let stopsBefore = harness.manager.stopAdvertisingCount
        let removalsBefore = harness.manager.removeAllServicesCount

        harness.controller.serviceDidAdd(harness.hidService, error: NSError(domain: "test", code: 1))
        XCTAssertEqual(harness.manager.stopAdvertisingCount, stopsBefore)
        XCTAssertEqual(harness.manager.removeAllServicesCount, removalsBefore)
        XCTAssertEqual(harness.controller.latestSnapshot.databasePhase, .ready)
        XCTAssertTrue(harness.controller.endDrag())
    }

    func testQueuedBaselineAndBatteryUpdateDrainWhenManagerRecovers() throws {
        let harness = try makeHarness()
        let central = UUID()
        harness.manager.acceptsNotifications = false
        harness.controller.subscribe(centralID: central, characteristic: harness.battery)
        XCTAssertEqual(harness.controller.pendingReportCount, 1)

        harness.manager.acceptsNotifications = true
        harness.controller.managerReady()
        XCTAssertEqual(harness.controller.pendingReportCount, 0)
        harness.manager.notifications.removeAll()

        harness.manager.acceptsNotifications = false
        harness.controller.batteryChanged(42)
        XCTAssertEqual(harness.controller.pendingReportCount, 1)
        harness.manager.acceptsNotifications = true
        harness.controller.managerReady()
        XCTAssertEqual(harness.manager.notifications.last?.data, Data([42]))
    }

    func testInvalidRestorationReinstallsServices() throws {
        let harness = try makeHarness()
        let priorCount = harness.manager.addedServices.count
        let priorRemovals = harness.manager.removeAllServicesCount
        harness.controller.restore(services: [])
        XCTAssertEqual(harness.manager.addedServices.count, priorCount + 1)
        XCTAssertEqual(harness.manager.removeAllServicesCount, priorRemovals + 1)

        harness.controller.managerStateDidChange(.poweredOn)
        XCTAssertEqual(harness.manager.addedServices.count, priorCount + 1)
        XCTAssertEqual(harness.manager.removeAllServicesCount, priorRemovals + 1)
    }

    func testInvalidRestorationWhilePoweredOffStaysAbsentWithoutInstalling() throws {
        let harness = try makeHarness()
        harness.controller.managerStateDidChange(.poweredOff)
        let priorGeneration = harness.controller.latestSnapshot.databaseGeneration
        let priorEpoch = harness.controller.latestSnapshot.connectionEpoch
        let priorAdds = harness.manager.addedServices.count
        let priorRemovals = harness.manager.removeAllServicesCount

        harness.controller.restore(services: [])

        XCTAssertEqual(harness.controller.latestSnapshot.databasePhase, .absent)
        XCTAssertEqual(harness.controller.latestSnapshot.databaseOrigin, .none)
        XCTAssertEqual(harness.controller.latestSnapshot.databaseGeneration, priorGeneration + 1)
        XCTAssertEqual(harness.controller.latestSnapshot.connectionEpoch, priorEpoch + 1)
        XCTAssertEqual(harness.manager.addedServices.count, priorAdds)
        XCTAssertEqual(harness.manager.removeAllServicesCount, priorRemovals)
    }

    func testRejectedDatabaseForgetsEveryCharacteristicIdentity() throws {
        let harness = try makeHarness()
        harness.controller.reset()
        let battery = try XCTUnwrap(harness.manager.addedServices.last)
        harness.controller.serviceDidAdd(battery, error: nil)
        let hid = try XCTUnwrap(harness.manager.addedServices.last)
        let characteristics = try XCTUnwrap(hid.characteristics as? [CBMutableCharacteristic])
        let staleMouse = try XCTUnwrap(characteristics.first { characteristic in
            let descriptor = characteristic.descriptors?.first {
                $0.uuid == CBUUID(string: HIDContract.reportReferenceUUID)
            }
            return (descriptor?.value as? Data)?.first == 1
        })
        harness.controller.serviceDidAdd(hid, error: NSError(domain: "test", code: 1))
        let rejected = harness.controller.latestSnapshot

        harness.controller.subscribe(centralID: UUID(), characteristic: staleMouse)

        XCTAssertEqual(harness.controller.latestSnapshot, rejected)
        XCTAssertEqual(harness.controller.latestSnapshot.databasePhase, .rejected)
        XCTAssertFalse(harness.controller.latestSnapshot.hasActiveCentral)
    }

    func testMalformedPoweredOffRestorationDoesNotExposePartiallyValidatedRoles() throws {
        let harness = try makeHarness()
        let characteristics = try XCTUnwrap(harness.hidService.characteristics as? [CBMutableCharacteristic])
        let finalCharacteristic = try XCTUnwrap(characteristics.last)
        finalCharacteristic.descriptors = [
            CBMutableDescriptor(
                type: CBUUID(string: HIDContract.reportReferenceUUID),
                value: Data([0x7F, 0x01])
            )
        ]
        harness.controller.managerStateDidChange(.poweredOff)

        harness.controller.restore(services: [harness.batteryService, harness.hidService])
        let discarded = harness.controller.latestSnapshot
        harness.controller.subscribe(centralID: UUID(), characteristic: harness.reportMouse)

        XCTAssertEqual(harness.controller.latestSnapshot, discarded)
        XCTAssertEqual(harness.controller.latestSnapshot.databasePhase, .absent)
        XCTAssertFalse(harness.controller.latestSnapshot.hasActiveCentral)
    }

    func testResetNeutralizesAndBeginsANewGeneratedInstall() throws {
        let harness = try makeHarness()
        let central = UUID()
        harness.controller.subscribe(centralID: central, characteristic: harness.reportMouse)
        XCTAssertTrue(harness.controller.beginDrag())
        harness.manager.notifications.removeAll()
        let priorGeneration = harness.controller.latestSnapshot.databaseGeneration
        let priorEpoch = harness.controller.latestSnapshot.connectionEpoch
        let priorAdds = harness.manager.addedServices.count
        let priorRemovals = harness.manager.removeAllServicesCount

        harness.controller.reset()

        XCTAssertEqual(harness.manager.notifications.last?.data, HIDReport.mouseNeutral.data)
        XCTAssertEqual(harness.controller.latestSnapshot.databasePhase, .installing)
        XCTAssertEqual(harness.controller.latestSnapshot.databaseOrigin, .none)
        XCTAssertEqual(harness.controller.latestSnapshot.databaseGeneration, priorGeneration + 1)
        XCTAssertEqual(harness.controller.latestSnapshot.connectionEpoch, priorEpoch + 1)
        XCTAssertFalse(harness.controller.latestSnapshot.acceptsUserInput)
        XCTAssertEqual(harness.manager.addedServices.count, priorAdds + 1)
        XCTAssertEqual(harness.manager.removeAllServicesCount, priorRemovals + 1)

        harness.controller.stop()
        let stoppedEpoch = harness.controller.latestSnapshot.connectionEpoch
        harness.controller.reset()
        XCTAssertEqual(harness.controller.latestSnapshot.connectionEpoch, stoppedEpoch)
    }

    func testResetWhilePoweredOffInvalidatesExactlyOnceWithoutInstalling() throws {
        let harness = try makeHarness()
        harness.controller.managerStateDidChange(.poweredOff)
        let priorGeneration = harness.controller.latestSnapshot.databaseGeneration
        let priorEpoch = harness.controller.latestSnapshot.connectionEpoch
        let priorAdds = harness.manager.addedServices.count
        let priorRemovals = harness.manager.removeAllServicesCount

        harness.controller.reset()

        XCTAssertEqual(harness.controller.latestSnapshot.databasePhase, .absent)
        XCTAssertEqual(harness.controller.latestSnapshot.databaseOrigin, .none)
        XCTAssertEqual(harness.controller.latestSnapshot.databaseGeneration, priorGeneration + 1)
        XCTAssertEqual(harness.controller.latestSnapshot.connectionEpoch, priorEpoch + 1)
        XCTAssertEqual(harness.manager.addedServices.count, priorAdds)
        XCTAssertEqual(harness.manager.removeAllServicesCount, priorRemovals + 1)
    }

    func testConstructibleCoreBluetoothDelegateBridgesForward() throws {
        let harness = try makeHarness()
        let systemManager = CBPeripheralManager(delegate: nil, queue: .main)
        harness.controller.peripheralManagerDidUpdateState(systemManager)
        harness.controller.peripheralManager(systemManager, didAdd: harness.batteryService, error: nil)
        harness.controller.peripheralManagerIsReady(toUpdateSubscribers: systemManager)
        harness.controller.peripheralManager(
            systemManager,
            willRestoreState: [CBPeripheralManagerRestoredStateServicesKey: [harness.batteryService, harness.hidService]]
        )
    }

    func testDatabaseGenerationRejectsOutOfOrderAndStaleServiceCallbacks() throws {
        let manager = FakePeripheralManager()
        let controller = HIDPeripheralController(managerFactory: { _ in manager })
        let recorder = PeripheralSnapshotRecorder()
        controller.delegate = recorder
        controller.start()

        controller.managerStateDidChange(.poweredOn)
        let firstInstalling = controller.latestSnapshot
        XCTAssertEqual(firstInstalling.managerState, .poweredOn)
        XCTAssertEqual(firstInstalling.databasePhase, .installing)
        XCTAssertEqual(firstInstalling.databaseOrigin, .none)
        XCTAssertGreaterThan(firstInstalling.databaseGeneration, 0)
        XCTAssertFalse(firstInstalling.acceptsUserInput)

        let firstBattery = try XCTUnwrap(manager.addedServices.last)
        let unrelatedHID = CBMutableService(type: CBUUID(string: HIDContract.hidServiceUUID), primary: true)
        controller.serviceDidAdd(unrelatedHID, error: nil)
        XCTAssertEqual(manager.addedServices.count, 1)
        XCTAssertEqual(controller.latestSnapshot.databasePhase, .installing)

        controller.managerStateDidChange(.poweredOff)
        controller.managerStateDidChange(.poweredOn)
        let secondBattery = try XCTUnwrap(manager.addedServices.last)
        let secondGeneration = controller.latestSnapshot.databaseGeneration
        XCTAssertGreaterThan(secondGeneration, firstInstalling.databaseGeneration)

        controller.serviceDidAdd(firstBattery, error: nil)
        XCTAssertEqual(manager.addedServices.count, 2, "a stale service object must not advance the new install")

        controller.serviceDidAdd(secondBattery, error: nil)
        let secondHID = try XCTUnwrap(manager.addedServices.last)
        XCTAssertEqual(manager.addedServices.count, 3)
        controller.serviceDidAdd(unrelatedHID, error: nil)
        XCTAssertEqual(manager.startAdvertisingCount, 0)
        controller.serviceDidAdd(secondHID, error: nil)
        controller.advertisingDidStart(error: nil)

        XCTAssertEqual(controller.latestSnapshot.databaseGeneration, secondGeneration)
        XCTAssertEqual(controller.latestSnapshot.databasePhase, .ready)
        XCTAssertEqual(controller.latestSnapshot.databaseOrigin, .installed)
        XCTAssertTrue(controller.latestSnapshot.isAdvertising)
        XCTAssertEqual(manager.startAdvertisingCount, 1)

        let beforeDuplicate = recorder.snapshots.count
        let beforeEpoch = controller.latestSnapshot.connectionEpoch
        controller.managerStateDidChange(.poweredOn)
        controller.republishReadiness()
        XCTAssertEqual(recorder.snapshots.count, beforeDuplicate)
        XCTAssertEqual(controller.latestSnapshot.connectionEpoch, beforeEpoch)
    }

    func testPartialServiceFailureRejectsInstallAndInvalidatesItsToken() throws {
        let manager = FakePeripheralManager()
        let controller = HIDPeripheralController(managerFactory: { _ in manager })
        controller.start()
        controller.managerStateDidChange(.poweredOn)
        let battery = try XCTUnwrap(manager.addedServices.last)
        let generation = controller.latestSnapshot.databaseGeneration
        let epoch = controller.latestSnapshot.connectionEpoch

        controller.serviceDidAdd(battery, error: NSError(domain: "unit", code: 1))
        XCTAssertEqual(controller.latestSnapshot.databasePhase, .rejected)
        XCTAssertGreaterThan(controller.latestSnapshot.databaseGeneration, generation)
        XCTAssertGreaterThan(controller.latestSnapshot.connectionEpoch, epoch)
        XCTAssertFalse(controller.latestSnapshot.acceptsUserInput)

        let addCount = manager.addedServices.count
        controller.serviceDidAdd(battery, error: nil)
        XCTAssertEqual(manager.addedServices.count, addCount)
        XCTAssertEqual(controller.latestSnapshot.databasePhase, .rejected)
    }

    func testRefusedMouseBaselineClosesGateAndNeverQueuesUserIntent() throws {
        let harness = try makeHarness()
        let central = UUID()
        harness.manager.acceptsNotifications = false

        harness.controller.subscribe(centralID: central, characteristic: harness.reportMouse)
        XCTAssertEqual(harness.controller.latestSnapshot.baselinePendingRoles, [.reportMouse])
        XCTAssertFalse(harness.controller.latestSnapshot.acceptsUserInput)
        XCTAssertEqual(harness.controller.pendingReportCount, 1)
        XCTAssertFalse(harness.controller.sendMotion(x: 4, y: -3))
        XCTAssertFalse(harness.controller.sendClick())
        XCTAssertEqual(harness.controller.pendingReportCount, 1, "user intent must not queue behind a baseline")

        harness.manager.acceptsNotifications = true
        harness.controller.managerReady()
        XCTAssertEqual(harness.manager.notifications.last?.data, Data([0, 0, 0, 0]))
        XCTAssertTrue(harness.controller.latestSnapshot.baselinePendingRoles.isEmpty)
        XCTAssertTrue(harness.controller.latestSnapshot.acceptsUserInput)
        XCTAssertTrue(harness.controller.sendMotion(x: 4, y: -3))
    }

    func testAddingCurrentModeRoleStartsFreshOrderedBaselines() throws {
        let harness = try makeHarness()
        let central = UUID()
        harness.controller.subscribe(centralID: central, characteristic: harness.reportMouse)
        harness.manager.notifications.removeAll()
        let mouseEpoch = harness.controller.latestSnapshot.connectionEpoch

        harness.manager.notificationResponses = [true, false]
        harness.controller.subscribe(centralID: central, characteristic: harness.keyboard)
        XCTAssertGreaterThan(harness.controller.latestSnapshot.connectionEpoch, mouseEpoch)
        XCTAssertEqual(harness.manager.notifications.map(\.data), [HIDReport.mouseNeutral.data])
        XCTAssertEqual(harness.controller.latestSnapshot.baselinePendingRoles, [.reportKeyboard])
        XCTAssertEqual(harness.controller.latestSnapshot.capabilities, [.pointer, .click, .drag, .scroll])
        XCTAssertFalse(harness.controller.latestSnapshot.acceptsUserInput)
        XCTAssertFalse(harness.controller.send(RemoteKey.back.press))

        harness.manager.notificationResponses = [true]
        harness.controller.managerReady()
        XCTAssertEqual(harness.manager.notifications.map(\.data), [HIDReport.mouseNeutral.data, HIDReport.keyboardNeutral.data])
        XCTAssertEqual(harness.controller.latestSnapshot.capabilities, [.pointer, .click, .drag, .scroll, .back, .type])
        XCTAssertTrue(harness.controller.latestSnapshot.acceptsUserInput)
    }

    func testSameIdentifierResubscribeIsANewEpochAndRequiresANewBaseline() throws {
        let harness = try makeHarness()
        let central = UUID()
        harness.controller.subscribe(centralID: central, characteristic: harness.reportMouse)
        let firstEpoch = harness.controller.latestSnapshot.connectionEpoch
        harness.controller.unsubscribe(centralID: central, characteristic: harness.reportMouse)
        let unsubscribedEpoch = harness.controller.latestSnapshot.connectionEpoch
        XCTAssertGreaterThan(unsubscribedEpoch, firstEpoch)

        harness.manager.acceptsNotifications = false
        harness.controller.subscribe(centralID: central, characteristic: harness.reportMouse)
        XCTAssertGreaterThan(harness.controller.latestSnapshot.connectionEpoch, unsubscribedEpoch)
        XCTAssertEqual(harness.controller.latestSnapshot.baselinePendingRoles, [.reportMouse])
        XCTAssertFalse(harness.controller.sendMotion(x: 1, y: 1))

        harness.manager.acceptsNotifications = true
        harness.controller.managerReady()
        XCTAssertTrue(harness.controller.latestSnapshot.acceptsUserInput)
    }

    func testActiveKeyboardUnsubscribeStartsFreshMouseOnlyBaseline() throws {
        let harness = try makeHarness()
        let central = UUID()
        harness.controller.subscribe(centralID: central, characteristic: harness.reportMouse)
        harness.controller.subscribe(centralID: central, characteristic: harness.keyboard)
        harness.manager.notifications.removeAll()
        let priorEpoch = harness.controller.latestSnapshot.connectionEpoch

        harness.controller.unsubscribe(centralID: central, characteristic: harness.keyboard)

        XCTAssertGreaterThan(harness.controller.latestSnapshot.connectionEpoch, priorEpoch)
        XCTAssertEqual(harness.manager.notifications.map(\.data), [HIDReport.mouseNeutral.data])
        XCTAssertEqual(harness.controller.latestSnapshot.capabilities, [.pointer, .click, .drag, .scroll])
        XCTAssertTrue(harness.controller.latestSnapshot.acceptsUserInput)
    }

    func testUnsubscribedBatteryDropsItsQueuedStaleUpdate() throws {
        let harness = try makeHarness()
        let central = UUID()
        harness.manager.acceptsNotifications = false
        harness.controller.subscribe(centralID: central, characteristic: harness.battery)
        XCTAssertEqual(harness.controller.pendingReportCount, 1)

        harness.controller.unsubscribe(centralID: central, characteristic: harness.battery)
        harness.manager.acceptsNotifications = true
        harness.controller.managerReady()

        XCTAssertEqual(harness.controller.pendingReportCount, 0)
        XCTAssertTrue(harness.manager.notifications.isEmpty)
        XCTAssertEqual(harness.controller.diagnosticJournal.last?.label, .staleWorkDropped)
    }

    func testDelayedNeutralCannotCrossModeEpoch() throws {
        let scheduler = ManualActionScheduler()
        let harness = try makeHarness(scheduler: scheduler)
        let central = UUID()
        harness.controller.subscribe(centralID: central, characteristic: harness.reportMouse)
        harness.controller.subscribe(centralID: central, characteristic: harness.keyboard)
        harness.manager.notifications.removeAll()

        XCTAssertTrue(harness.controller.send(RemoteKey.back.press))
        XCTAssertEqual(harness.manager.notifications.map(\.data), [RemoteKey.back.press.data])
        let reportEpoch = harness.controller.latestSnapshot.connectionEpoch
        harness.controller.writeProtocolMode(0)
        XCTAssertGreaterThan(harness.controller.latestSnapshot.connectionEpoch, reportEpoch)
        let countAfterModeChange = harness.manager.notifications.count

        scheduler.runAll()
        XCTAssertEqual(harness.manager.notifications.count, countAfterModeChange)
        XCTAssertTrue(harness.controller.diagnosticJournal.contains { $0.label == .staleWorkDropped })
    }

    func testSuspensionSendsNothingAndResumeRequiresFreshBaselines() throws {
        let harness = try makeHarness()
        let central = UUID()
        harness.controller.subscribe(centralID: central, characteristic: harness.reportMouse)
        harness.manager.notifications.removeAll()
        let activeEpoch = harness.controller.latestSnapshot.connectionEpoch

        harness.controller.setApplicationActive(false)
        XCTAssertGreaterThan(harness.controller.latestSnapshot.connectionEpoch, activeEpoch)
        XCTAssertEqual(harness.controller.latestSnapshot.targetControl, .suspended)
        XCTAssertFalse(harness.controller.latestSnapshot.acceptsUserInput)
        XCTAssertFalse(harness.controller.sendMotion(x: 1, y: 1))

        harness.controller.subscribe(centralID: central, characteristic: harness.keyboard)
        harness.controller.batteryChanged(42)
        harness.controller.managerReady()
        XCTAssertTrue(harness.manager.notifications.isEmpty, "no notification is attempted while app lifecycle is suspended")

        harness.manager.notificationResponses = [true, false]
        harness.controller.setApplicationActive(true)
        XCTAssertEqual(harness.manager.notifications.map(\.data), [HIDReport.mouseNeutral.data])
        XCTAssertEqual(harness.controller.latestSnapshot.baselinePendingRoles, [.reportKeyboard])
        XCTAssertFalse(harness.controller.latestSnapshot.acceptsUserInput)
        harness.manager.notificationResponses = [true]
        harness.controller.managerReady()
        XCTAssertEqual(harness.manager.notifications.map(\.data), [HIDReport.mouseNeutral.data, HIDReport.keyboardNeutral.data])
        XCTAssertTrue(harness.controller.latestSnapshot.acceptsUserInput)
    }

    func testControllerStartsLifecycleInactiveAndRestorationCannotNotifyBeforeForeground() throws {
        let donor = try makeHarness()
        let manager = FakePeripheralManager()
        let controller = HIDPeripheralController(managerFactory: { _ in manager })
        let central = UUID()
        controller.start()
        controller.managerStateDidChange(.poweredOn)
        controller.restore(services: [donor.batteryService, donor.hidService])
        controller.subscribe(centralID: central, characteristic: donor.reportMouse)
        controller.managerReady()

        XCTAssertEqual(controller.latestSnapshot.targetControl, .suspended)
        XCTAssertFalse(controller.latestSnapshot.acceptsUserInput)
        XCTAssertTrue(manager.notifications.isEmpty)

        controller.setApplicationActive(true)
        XCTAssertEqual(manager.notifications.map(\.data), [HIDReport.mouseNeutral.data])
        XCTAssertTrue(controller.latestSnapshot.acceptsUserInput)
        controller.stop()
        donor.controller.stop()
    }

    func testAdvertisingSnapshotChangesOnlyAfterObservedCompletionAndRestorationData() throws {
        let manager = FakePeripheralManager()
        let controller = HIDPeripheralController(managerFactory: { _ in manager })
        controller.start()
        controller.setApplicationActive(true)
        controller.managerStateDidChange(.poweredOn)
        let battery = try XCTUnwrap(manager.addedServices.last)
        controller.serviceDidAdd(battery, error: nil)
        let hid = try XCTUnwrap(manager.addedServices.last)
        controller.serviceDidAdd(hid, error: nil)

        XCTAssertFalse(controller.latestSnapshot.isAdvertising)
        controller.advertisingDidStart(error: NSError(domain: "unit", code: 1))
        XCTAssertFalse(controller.latestSnapshot.isAdvertising)
        XCTAssertEqual(manager.startAdvertisingCount, 1)

        controller.setApplicationActive(false)
        controller.setApplicationActive(true)
        XCTAssertEqual(manager.startAdvertisingCount, 2, "foregrounding retries an observed advertising failure")

        controller.restore(services: [battery, hid], advertisementData: nil)
        XCTAssertFalse(controller.latestSnapshot.isAdvertising)
        controller.advertisingDidStart(error: nil)
        XCTAssertTrue(controller.latestSnapshot.isAdvertising)
        controller.restore(
            services: [battery, hid],
            advertisementData: [
                CBAdvertisementDataLocalNameKey: HIDContract.advertisedName,
                CBAdvertisementDataServiceUUIDsKey: [CBUUID(string: HIDContract.hidServiceUUID)]
            ]
        )
        XCTAssertTrue(controller.latestSnapshot.isAdvertising)
        controller.stop()
    }

    func testAdvertisingDelegateForwardsCurrentCompletionAndRejectsStaleCompletion() throws {
        let manager = FakePeripheralManager()
        let controller = HIDPeripheralController(managerFactory: { _ in manager })
        controller.start()
        controller.advertisingDidStart(error: nil)
        XCTAssertTrue(controller.diagnosticJournal.contains {
            $0.label == .staleWorkDropped && $0.semantic == .serviceCallback
        })

        controller.setApplicationActive(true)
        controller.managerStateDidChange(.poweredOn)
        let battery = try XCTUnwrap(manager.addedServices.last)
        controller.serviceDidAdd(battery, error: nil)
        let hid = try XCTUnwrap(manager.addedServices.last)
        controller.serviceDidAdd(hid, error: nil)

        let systemManager = CBPeripheralManager(delegate: nil, queue: .main)
        controller.peripheralManagerDidStartAdvertising(systemManager, error: nil)
        XCTAssertTrue(controller.latestSnapshot.isAdvertising)
        controller.stop()
    }

    func testInactiveBootMouseSubscriptionBecomesActiveAfterModeWrite() throws {
        let harness = try makeHarness()
        let central = UUID()
        harness.controller.subscribe(centralID: central, characteristic: harness.bootMouse)
        XCTAssertFalse(harness.controller.latestSnapshot.hasActiveCentral)
        harness.manager.notifications.removeAll()

        harness.controller.writeProtocolMode(0)

        XCTAssertEqual(harness.manager.notifications.map(\.centralID), [central])
        XCTAssertEqual(harness.manager.notifications.map(\.data), [HIDReport.bootMouseNeutral.data])
        XCTAssertEqual(harness.controller.latestSnapshot.protocolMode, .boot)
        XCTAssertTrue(harness.controller.latestSnapshot.acceptsUserInput)
    }

    func testActiveDragCentralTakeoverSerializesReleaseBeforeNewBaseline() throws {
        let harness = try makeHarness()
        let first = UUID()
        let second = UUID()
        harness.controller.subscribe(centralID: first, characteristic: harness.reportMouse)
        harness.manager.notifications.removeAll()
        XCTAssertTrue(harness.controller.beginDrag())
        harness.manager.notifications.removeAll()
        harness.manager.acceptsNotifications = false

        harness.controller.subscribe(centralID: second, characteristic: harness.reportMouse)
        XCTAssertFalse(harness.controller.latestSnapshot.acceptsUserInput)
        XCTAssertFalse(harness.controller.sendDragMotion(x: 1, y: 1))
        XCTAssertTrue(harness.manager.notifications.isEmpty)

        harness.manager.acceptsNotifications = true
        harness.controller.managerReady()
        XCTAssertGreaterThanOrEqual(harness.manager.notifications.count, 2)
        XCTAssertEqual(Array(harness.manager.notifications.prefix(2).map(\.centralID)), [first, second])
        XCTAssertEqual(Array(harness.manager.notifications.prefix(2).map(\.data)), [HIDReport.mouseNeutral.data, HIDReport.mouseNeutral.data])
        harness.manager.notifications.removeAll()
        XCTAssertTrue(harness.controller.sendMotion(x: 1, y: 1))
        XCTAssertEqual(harness.manager.notifications.last?.centralID, second)
    }

    func testActiveRoleChangesCannotCancelBackpressuredCentralTakeover() throws {
        let harness = try makeHarness()
        let first = UUID()
        let second = UUID()
        harness.controller.subscribe(centralID: first, characteristic: harness.reportMouse)
        XCTAssertTrue(harness.controller.beginDrag())
        harness.manager.notifications.removeAll()
        harness.manager.acceptsNotifications = false

        harness.controller.subscribe(centralID: second, characteristic: harness.reportMouse)
        harness.controller.subscribe(centralID: first, characteristic: harness.keyboard)
        harness.controller.unsubscribe(centralID: first, characteristic: harness.keyboard)

        XCTAssertFalse(harness.controller.latestSnapshot.acceptsUserInput)
        harness.manager.acceptsNotifications = true
        harness.controller.managerReady()
        XCTAssertEqual(Array(harness.manager.notifications.prefix(2).map(\.centralID)), [first, second])
        XCTAssertEqual(Array(harness.manager.notifications.prefix(2).map(\.data)), [
            HIDReport.mouseNeutral.data, HIDReport.mouseNeutral.data
        ])
        harness.manager.notifications.removeAll()
        XCTAssertTrue(harness.controller.sendMotion(x: 1, y: 1))
        XCTAssertEqual(harness.manager.notifications.last?.centralID, second)
    }

    func testAmbiguousRestoredReportDescriptorIsDiscardedAndReinstalled() throws {
        let donor = try makeHarness()
        let descriptors = donor.reportMouse.descriptors ?? []
        donor.reportMouse.descriptors = descriptors + [
            CBMutableDescriptor(
                type: CBUUID(string: HIDContract.reportReferenceUUID),
                value: Data([0x02, 0x01])
            )
        ]
        let manager = FakePeripheralManager()
        let controller = HIDPeripheralController(managerFactory: { _ in manager })
        controller.start()
        controller.setApplicationActive(true)
        controller.managerStateDidChange(.poweredOn)
        let addsBeforeRestore = manager.addedServices.count

        controller.restore(services: [donor.batteryService, donor.hidService])

        XCTAssertEqual(controller.latestSnapshot.databasePhase, .installing)
        XCTAssertEqual(controller.latestSnapshot.databaseOrigin, .none)
        XCTAssertFalse(controller.latestSnapshot.acceptsUserInput)
        XCTAssertEqual(manager.addedServices.count, addsBeforeRestore + 1)
        controller.stop()
        donor.controller.stop()
    }

    func testReentrantUnsubscribeCannotLetAcceptedBaselineOpenGate() throws {
        let harness = try makeHarness()
        let central = UUID()
        harness.manager.onAcceptedNotification = { [weak controller = harness.controller, weak characteristic = harness.reportMouse] notification in
            guard let controller, let characteristic, notification.characteristic === characteristic else { return }
            harness.manager.onAcceptedNotification = nil
            controller.unsubscribe(centralID: central, characteristic: characteristic)
        }

        harness.controller.subscribe(centralID: central, characteristic: harness.reportMouse)
        XCTAssertFalse(harness.controller.latestSnapshot.hasActiveCentral)
        XCTAssertFalse(harness.controller.latestSnapshot.acceptsUserInput)
        XCTAssertFalse(harness.controller.sendMotion(x: 1, y: 1))
    }

    func testReentrantUnsubscribeCannotLetAcceptedActionNeutralMutateNewEpoch() throws {
        let scheduler = ManualActionScheduler()
        let harness = try makeHarness(scheduler: scheduler)
        let central = UUID()
        harness.controller.subscribe(centralID: central, characteristic: harness.reportMouse)
        harness.controller.subscribe(centralID: central, characteristic: harness.keyboard)
        XCTAssertTrue(harness.controller.send(RemoteKey.back.press))
        harness.manager.onAcceptedNotification = { [weak manager = harness.manager] _ in
            manager?.onAcceptedNotification = nil
            harness.controller.unsubscribe(centralID: central, characteristic: harness.keyboard)
        }

        scheduler.runAll()

        XCTAssertFalse(harness.controller.latestSnapshot.activeSubscribedRoles.contains(.reportKeyboard))
        XCTAssertTrue(harness.controller.latestSnapshot.acceptsUserInput)
        XCTAssertTrue(harness.controller.diagnosticJournal.contains {
            $0.label == .staleWorkDropped && $0.semantic == .requiredNeutral
        })
    }

    func testDeferredActiveMouseRemovalSelectsSubscribedFallbackAfterActionNeutral() throws {
        let scheduler = ManualActionScheduler()
        let harness = try makeHarness(scheduler: scheduler)
        let fallback = UUID()
        let active = UUID()
        harness.controller.subscribe(centralID: fallback, characteristic: harness.reportMouse)
        harness.controller.subscribe(centralID: active, characteristic: harness.reportMouse)
        harness.controller.subscribe(centralID: active, characteristic: harness.keyboard)
        XCTAssertTrue(harness.controller.send(RemoteKey.back.press))
        harness.manager.notifications.removeAll()

        harness.controller.unsubscribe(centralID: active, characteristic: harness.reportMouse)
        scheduler.runAll()

        XCTAssertTrue(harness.controller.latestSnapshot.acceptsUserInput)
        XCTAssertEqual(harness.controller.latestSnapshot.activeSubscribedRoles, [.reportMouse])
        XCTAssertTrue(harness.controller.sendMotion(x: 2, y: -1))
        XCTAssertEqual(harness.manager.notifications.last?.centralID, fallback)
    }

    func testStaleUnsubscribeFromPriorSameIdentifierConnectionCannotRemoveReplacement() throws {
        let harness = try makeHarness()
        let centralID = UUID()
        let firstConnection = NSObject()
        let replacementConnection = NSObject()
        harness.controller.subscribe(
            centralID: centralID,
            connectionSource: firstConnection,
            characteristic: harness.reportMouse
        )
        let firstEpoch = harness.controller.latestSnapshot.connectionEpoch
        harness.manager.notifications.removeAll()

        harness.controller.subscribe(
            centralID: centralID,
            connectionSource: replacementConnection,
            characteristic: harness.reportMouse
        )
        XCTAssertGreaterThan(harness.controller.latestSnapshot.connectionEpoch, firstEpoch)
        harness.controller.unsubscribe(
            centralID: centralID,
            connectionSource: firstConnection,
            characteristic: harness.reportMouse
        )

        XCTAssertEqual(harness.controller.latestSnapshot.activeSubscribedRoles, [.reportMouse])
        XCTAssertTrue(harness.controller.latestSnapshot.acceptsUserInput)
        XCTAssertTrue(harness.controller.sendMotion(x: 1, y: 1))
        XCTAssertEqual(harness.manager.notifications.last?.centralID, centralID)
    }

    func testReplacementConnectionWithSameIdentifierAndKeyboardFirstSelectsFallback() throws {
        let harness = try makeHarness()
        let fallback = UUID()
        let centralID = UUID()
        let firstConnection = NSObject()
        let replacementConnection = NSObject()
        harness.controller.subscribe(centralID: fallback, characteristic: harness.reportMouse)
        harness.controller.subscribe(
            centralID: centralID,
            connectionSource: firstConnection,
            characteristic: harness.reportMouse
        )
        harness.controller.subscribe(
            centralID: centralID,
            connectionSource: firstConnection,
            characteristic: harness.keyboard
        )
        harness.manager.notifications.removeAll()

        harness.controller.subscribe(
            centralID: centralID,
            connectionSource: replacementConnection,
            characteristic: harness.keyboard
        )

        XCTAssertEqual(harness.controller.latestSnapshot.activeSubscribedRoles, [.reportMouse])
        XCTAssertTrue(harness.controller.latestSnapshot.acceptsUserInput)
        XCTAssertTrue(harness.controller.sendMotion(x: 1, y: -1))
        XCTAssertEqual(harness.manager.notifications.last?.centralID, fallback)
    }

    func testReentrantRoleRemovalDuringAcceptedNeutralCompletesPendingTakeover() throws {
        let scheduler = ManualActionScheduler()
        let harness = try makeHarness(scheduler: scheduler)
        let first = UUID()
        let second = UUID()
        harness.controller.subscribe(centralID: first, characteristic: harness.reportMouse)
        harness.controller.subscribe(centralID: first, characteristic: harness.keyboard)
        XCTAssertTrue(harness.controller.send(RemoteKey.back.press))
        harness.controller.subscribe(centralID: second, characteristic: harness.reportMouse)
        harness.manager.onAcceptedNotification = { [weak manager = harness.manager] notification in
            guard notification.characteristic === harness.keyboard else { return }
            manager?.onAcceptedNotification = nil
            harness.controller.unsubscribe(centralID: first, characteristic: harness.keyboard)
        }

        scheduler.runAll()

        XCTAssertEqual(Array(harness.manager.notifications.suffix(2).map(\.centralID)), [first, second])
        XCTAssertEqual(Array(harness.manager.notifications.suffix(2).map(\.data)), [
            HIDReport.keyboardNeutral.data, HIDReport.mouseNeutral.data
        ])
        XCTAssertTrue(harness.controller.latestSnapshot.acceptsUserInput)
    }

    func testAcceptedBatterySubscriptionPublishesCurrentLogicalValue() throws {
        let harness = try makeHarness()
        let central = UUID()

        harness.controller.batteryChanged(37)
        harness.controller.subscribe(centralID: central, characteristic: harness.battery)

        XCTAssertEqual(harness.manager.notifications.last?.centralID, central)
        XCTAssertEqual(harness.manager.notifications.last?.data, Data([37]))
        XCTAssertEqual(harness.controller.pendingReportCount, 0)
    }

    func testBootModeCapabilitiesNeverIncludeScrollOrConsumerActions() throws {
        let harness = try makeHarness()
        let central = UUID()
        harness.controller.subscribe(centralID: central, characteristic: harness.reportMouse)
        harness.controller.subscribe(centralID: central, characteristic: harness.bootMouse)
        harness.controller.subscribe(centralID: central, characteristic: harness.consumer)

        harness.controller.writeProtocolMode(0)
        XCTAssertEqual(harness.controller.latestSnapshot.protocolMode, .boot)
        XCTAssertEqual(harness.controller.latestSnapshot.capabilities, [.pointer, .click, .drag])
        XCTAssertFalse(harness.controller.latestSnapshot.capabilities.contains(.scroll))
        XCTAssertFalse(harness.controller.send(RemoteKey.home.press))
        XCTAssertFalse(harness.controller.send(RemoteKey.playPause.press))
    }

    func testStopResetAndJournalAreIdempotentBoundedAndAnonymous() throws {
        let clock = FakeMonotonicClock()
        let manager = FakePeripheralManager()
        let controller = HIDPeripheralController(managerFactory: { _ in manager }, monotonicNow: { clock.now })
        controller.start()
        controller.setApplicationActive(true)
        controller.managerStateDidChange(.poweredOn)
        let battery = try XCTUnwrap(manager.addedServices.last)
        controller.serviceDidAdd(battery, error: nil)
        let hid = try XCTUnwrap(manager.addedServices.last)
        controller.serviceDidAdd(hid, error: nil)
        controller.advertisingDidStart(error: nil)

        for _ in 0..<20 {
            clock.now += 0.11
            controller.setApplicationActive(false)
            clock.now += 0.11
            controller.setApplicationActive(true)
        }
        XCTAssertEqual(controller.diagnosticJournal.count, 32)
        XCTAssertTrue(zip(controller.diagnosticJournal, controller.diagnosticJournal.dropFirst()).allSatisfy { $0.sequence < $1.sequence })
        XCTAssertTrue(zip(controller.diagnosticJournal, controller.diagnosticJournal.dropFirst()).allSatisfy { $0.elapsedDeciseconds <= $1.elapsedDeciseconds })
        XCTAssertTrue(controller.diagnosticJournal.allSatisfy { entry in
            let labels = Mirror(reflecting: entry).children.compactMap(\.label)
            return !labels.contains(where: { $0.localizedCaseInsensitiveContains("identifier") || $0.localizedCaseInsensitiveContains("uuid") })
        })

        let beforeStopEpoch = controller.latestSnapshot.connectionEpoch
        controller.stop()
        let stoppedEpoch = controller.latestSnapshot.connectionEpoch
        XCTAssertGreaterThan(stoppedEpoch, beforeStopEpoch)
        XCTAssertEqual(controller.diagnosticJournal.last?.label, .controllerStopped)
        controller.stop()
        XCTAssertEqual(controller.latestSnapshot.connectionEpoch, stoppedEpoch)
        XCTAssertEqual(controller.diagnosticJournal.last?.label, .controllerStopped)

        controller.start()
        XCTAssertEqual(controller.diagnosticJournal.first?.label, .controllerStarted)
    }

    func testStoppedCallbacksCannotMutateStateOrPoisonAReplacementRun() {
        let first = FakePeripheralManager()
        let second = FakePeripheralManager()
        var managers = [first, second]
        let controller = HIDPeripheralController(managerFactory: { _ in managers.removeFirst() })
        controller.start()
        controller.stop()
        let stoppedSnapshot = controller.latestSnapshot
        let stoppedJournal = controller.diagnosticJournal

        controller.managerStateDidChange(.poweredOn)
        controller.restore(services: [])

        XCTAssertEqual(controller.latestSnapshot, stoppedSnapshot)
        XCTAssertEqual(controller.diagnosticJournal, stoppedJournal)
        controller.start()
        controller.managerStateDidChange(.poweredOn)
        XCTAssertEqual(second.addedServices.count, 1)
        XCTAssertEqual(controller.latestSnapshot.databasePhase, .installing)
    }

    func testStartOwnsManagerBeforePublishedSnapshotCanReentrantlyStopController() {
        let manager = FakePeripheralManager()
        let controller = HIDPeripheralController(managerFactory: { _ in manager })
        let recorder = PeripheralSnapshotRecorder()
        recorder.onSnapshot = { [weak controller] in controller?.stop() }
        controller.delegate = recorder

        controller.start()

        XCTAssertEqual(manager.stopAdvertisingCount, 1)
        XCTAssertEqual(manager.removeAllServicesCount, 1)
        XCTAssertEqual(controller.diagnosticJournal.last?.label, .controllerStopped)
    }

    func testSupersededSystemManagerRestorationCallbackIsIgnoredAfterRestart() {
        var systemManagers: [CBPeripheralManager] = []
        let controller = HIDPeripheralController(managerFactory: { _ in
            let manager = CBPeripheralManager(delegate: nil, queue: .main)
            systemManagers.append(manager)
            return manager
        })
        controller.start()
        controller.stop()
        controller.start()
        let before = controller.latestSnapshot

        XCTAssertFalse(controller.callbackSourceIsCurrent(systemManagers[0]))
        XCTAssertTrue(controller.callbackSourceIsCurrent(systemManagers[1]))

        controller.peripheralManager(
            systemManagers[0],
            willRestoreState: [CBPeripheralManagerRestoredStateServicesKey: [CBMutableService]()]
        )

        XCTAssertEqual(controller.latestSnapshot, before)
        XCTAssertEqual(controller.diagnosticJournal.last?.label, .controllerStarted)
        controller.stop()
    }

    // MARK: Keys

    private func connectedHarness(scheduler: ManualActionScheduler) throws -> (Harness, UUID) {
        let harness = try makeHarness(scheduler: scheduler)
        let central = UUID()
        for characteristic in [harness.reportMouse, harness.keyboard, harness.consumer] {
            harness.controller.subscribe(centralID: central, characteristic: characteristic)
        }
        harness.manager.notifications.removeAll()
        return (harness, central)
    }

    func testEveryKeyGoesDownAndComesUpOnItsOwnReport() throws {
        let scheduler = ManualActionScheduler()
        let (harness, _) = try connectedHarness(scheduler: scheduler)
        for key in RemoteKey.allCases {
            harness.manager.notifications.removeAll()
            XCTAssertTrue(harness.controller.send(key.press), key.rawValue)
            scheduler.runAll()
            XCTAssertEqual(harness.manager.notifications.map(\.data), [key.press.data, key.press.neutral], key.rawValue)
            let expected = key == .back ? harness.keyboard : harness.consumer
            XCTAssertTrue(harness.manager.notifications.allSatisfy { $0.characteristic === expected }, key.rawValue)
        }
    }

    func testTypedKeysArriveOnceInOrderWithEveryKeyUpBetweenThem() throws {
        let scheduler = ManualActionScheduler()
        let (harness, _) = try connectedHarness(scheduler: scheduler)
        let recorder = PeripheralSnapshotRecorder()
        harness.controller.delegate = recorder
        var typed = TypingQueue()
        let controller = harness.controller
        func pump() {
            guard controller.isIdle, let press = typed.takeNext() else { return }
            if !controller.send(press) { typed.putBack(press) }
        }
        recorder.onIdle = pump

        // "Aa" needs a release between the two, or the second is the same key still held.
        let presses = "Aa b2!".compactMap(KeyStroke.press)
        XCTAssertEqual(presses.count, 6)
        for (index, press) in presses.enumerated() {
            typed.add(press)
            pump()
            // iOS refuses some along the way.
            harness.manager.acceptsNotifications = index % 2 == 0
        }
        harness.manager.acceptsNotifications = true
        for _ in 0..<40 {
            controller.managerReady()
            scheduler.runAll()
        }

        XCTAssertTrue(typed.isEmpty)
        XCTAssertTrue(controller.isIdle)
        XCTAssertEqual(harness.manager.notifications.map(\.data), presses.flatMap { [$0.data, $0.neutral] })
    }

    func testAReleaseRefusedWhileLeavingIsSentAtTheNextChanceEvenInTheBackground() throws {
        let scheduler = ManualActionScheduler()
        let (harness, central) = try connectedHarness(scheduler: scheduler)
        XCTAssertTrue(harness.controller.send(RemoteKey.volumeUp.press))
        harness.manager.notifications.removeAll()

        harness.manager.acceptsNotifications = false
        harness.controller.setApplicationActive(false)
        XCTAssertTrue(harness.manager.notifications.isEmpty)
        harness.controller.managerReady()
        XCTAssertTrue(harness.manager.notifications.isEmpty, "still refused, so still waiting")

        harness.manager.acceptsNotifications = true
        harness.controller.managerReady()
        XCTAssertEqual(harness.manager.notifications.map(\.data), [HIDReport.consumerNeutral.data])
        XCTAssertEqual(harness.manager.notifications.first?.centralID, central)

        harness.controller.managerReady()
        XCTAssertEqual(harness.manager.notifications.count, 1, "sent once")
    }

    func testADragReleaseRefusedWhileLeavingIsSentAtTheNextChance() throws {
        let scheduler = ManualActionScheduler()
        let (harness, _) = try connectedHarness(scheduler: scheduler)
        XCTAssertTrue(harness.controller.beginDrag())
        harness.manager.notifications.removeAll()
        harness.manager.acceptsNotifications = false
        harness.controller.setApplicationActive(false)
        harness.manager.acceptsNotifications = true
        harness.controller.managerReady()
        XCTAssertEqual(harness.manager.notifications.map(\.data), [HIDReport.mouseNeutral.data])
    }

    func testARefusedReleaseIsForgottenWhenItsDeviceIsGone() throws {
        let scheduler = ManualActionScheduler()
        let (harness, central) = try connectedHarness(scheduler: scheduler)
        XCTAssertTrue(harness.controller.send(RemoteKey.volumeUp.press))
        harness.manager.notifications.removeAll()
        harness.manager.acceptsNotifications = false
        harness.controller.setApplicationActive(false)
        harness.controller.unsubscribe(centralID: central, characteristic: harness.consumer)
        harness.manager.acceptsNotifications = true
        harness.controller.managerReady()
        XCTAssertTrue(harness.manager.notifications.isEmpty)
    }

    private func makeHarness(
        scheduler: ManualActionScheduler? = nil,
        queueCapacity: HIDQueueCapacity = .production
    ) throws -> Harness {
        let manager = FakePeripheralManager()
        let controller = if let scheduler {
            HIDPeripheralController(
                managerFactory: { _ in manager },
                queueCapacity: queueCapacity,
                actionNeutralScheduler: { scheduler.schedule($0) }
            )
        } else {
            HIDPeripheralController(managerFactory: { _ in manager }, queueCapacity: queueCapacity)
        }
        controller.start()
        controller.setApplicationActive(true)
        controller.managerStateDidChange(.poweredOn)
        let battery = try XCTUnwrap(manager.addedServices.last)
        controller.serviceDidAdd(battery, error: nil)
        let hid = try XCTUnwrap(manager.addedServices.last)
        controller.serviceDidAdd(hid, error: nil)
        controller.advertisingDidStart(error: nil)
        return try Harness(controller: controller, manager: manager, batteryService: battery, hidService: hid)
    }
}

@MainActor
private struct Harness {
    let controller: HIDPeripheralController
    let manager: FakePeripheralManager
    let batteryService: CBMutableService
    let hidService: CBMutableService
    let battery: CBMutableCharacteristic
    let reportMouse: CBMutableCharacteristic
    let bootMouse: CBMutableCharacteristic
    let keyboard: CBMutableCharacteristic
    let consumer: CBMutableCharacteristic

    init(controller: HIDPeripheralController, manager: FakePeripheralManager, batteryService: CBMutableService, hidService: CBMutableService) throws {
        self.controller = controller
        self.manager = manager
        self.batteryService = batteryService
        self.hidService = hidService
        battery = try XCTUnwrap(batteryService.characteristics?.first as? CBMutableCharacteristic)
        let characteristics = try XCTUnwrap(hidService.characteristics as? [CBMutableCharacteristic])
        reportMouse = try XCTUnwrap(characteristics.first { Self.reportID($0) == 1 })
        keyboard = try XCTUnwrap(characteristics.first { Self.reportID($0) == 2 })
        consumer = try XCTUnwrap(characteristics.first { Self.reportID($0) == 4 })
        bootMouse = try XCTUnwrap(characteristics.first { $0.uuid == CBUUID(string: HIDContract.bootMouseInputUUID) })
    }

    private static func reportID(_ characteristic: CBMutableCharacteristic) -> UInt8? {
        let descriptor = characteristic.descriptors?.first { $0.uuid == CBUUID(string: HIDContract.reportReferenceUUID) }
        return (descriptor?.value as? Data)?.first
    }
}

@MainActor
private final class FakePeripheralManager: PeripheralManaging {
    struct Notification {
        let data: Data
        let characteristic: CBMutableCharacteristic
        let centralID: UUID
    }

    var state: CBManagerState = .poweredOn
    var acceptsNotifications = true
    var notificationResponses: [Bool] = []
    var onAcceptedNotification: ((Notification) -> Void)?
    var addedServices: [CBMutableService] = []
    var notifications: [Notification] = []
    var removeAllServicesCount = 0
    var didRemoveAllServices: Bool { removeAllServicesCount > 0 }
    var didStopAdvertising = false
    var stopAdvertisingCount = 0
    var startAdvertisingCount = 0

    func stopAdvertising() { didStopAdvertising = true; stopAdvertisingCount += 1 }
    func removeAllServices() { removeAllServicesCount += 1 }
    func add(_ service: CBMutableService) { addedServices.append(service) }
    func startAdvertising(_ advertisementData: [String: Any]?) { startAdvertisingCount += 1 }
    func notify(_ data: Data, characteristic: CBMutableCharacteristic, centralID: UUID, central: CBCentral?) -> Bool {
        let accepts = notificationResponses.isEmpty ? acceptsNotifications : notificationResponses.removeFirst()
        guard accepts else { return false }
        let notification = Notification(data: data, characteristic: characteristic, centralID: centralID)
        notifications.append(notification)
        onAcceptedNotification?(notification)
        return true
    }
}

@MainActor
private final class PeripheralSnapshotRecorder: HIDPeripheralControllerDelegate {
    var snapshots: [HIDConnectionSnapshotV1] = []
    var onSnapshot: (() -> Void)?

    func peripheralController(_ controller: any HIDPeripheralEventSource, didPublish snapshot: HIDConnectionSnapshotV1) {
        snapshots.append(snapshot)
        onSnapshot?()
    }

    var onIdle: (() -> Void)?
    func peripheralControllerDidBecomeIdle(_ controller: any HIDPeripheralEventSource) { onIdle?() }
}

@MainActor
private final class ManualActionScheduler {
    private var actions: [@MainActor () -> Void] = []

    func schedule(_ action: @escaping @MainActor () -> Void) {
        actions.append(action)
    }

    func runAll() {
        let pending = actions
        actions.removeAll()
        pending.forEach { $0() }
    }
}

@MainActor
private final class FakeMonotonicClock {
    var now: TimeInterval = 0
}
