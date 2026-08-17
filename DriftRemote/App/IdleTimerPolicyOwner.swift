import UIKit

@MainActor
protocol IdleTimerApplying: AnyObject {
    var isIdleTimerDisabled: Bool { get set }
}

@MainActor
final class ApplicationIdleTimerEndpoint: IdleTimerApplying {
    var isIdleTimerDisabled: Bool {
        get { UIApplication.shared.isIdleTimerDisabled }
        set { UIApplication.shared.isIdleTimerDisabled = newValue }
    }
}

@MainActor
final class IdleTimerLeaseCoordinator {
    static let shared = IdleTimerLeaseCoordinator(endpoint: ApplicationIdleTimerEndpoint())

    private let endpoint: any IdleTimerApplying
    private var owners: Set<ObjectIdentifier> = []
    private var priorValue: Bool?

    init(endpoint: any IdleTimerApplying = ApplicationIdleTimerEndpoint()) {
        self.endpoint = endpoint
    }

    func setDemand(_ demanded: Bool, owner: AnyObject) {
        let ownerID = ObjectIdentifier(owner)
        if demanded {
            let inserted = owners.insert(ownerID).inserted
            if inserted, owners.count == 1 {
                priorValue = endpoint.isIdleTimerDisabled
            }
            if !endpoint.isIdleTimerDisabled {
                endpoint.isIdleTimerDisabled = true
            }
        } else {
            release(owner: owner)
        }
    }

    func release(owner: AnyObject) {
        guard owners.remove(ObjectIdentifier(owner)) != nil else { return }
        guard owners.isEmpty, let priorValue else { return }
        if endpoint.isIdleTimerDisabled != priorValue {
            endpoint.isIdleTimerDisabled = priorValue
        }
        self.priorValue = nil
    }
}

private final class IdleTimerLeaseToken {}

@MainActor
final class IdleTimerPolicyOwner {
    private let leaseCoordinator: IdleTimerLeaseCoordinator
    private let leaseToken = IdleTimerLeaseToken()

    init(leaseCoordinator: IdleTimerLeaseCoordinator = .shared) {
        self.leaseCoordinator = leaseCoordinator
    }

    convenience init(endpoint: any IdleTimerApplying) {
        self.init(leaseCoordinator: IdleTimerLeaseCoordinator(endpoint: endpoint))
    }

    func setDemand(_ demanded: Bool) {
        leaseCoordinator.setDemand(demanded, owner: leaseToken)
    }

    isolated deinit {
        leaseCoordinator.release(owner: leaseToken)
    }
}
