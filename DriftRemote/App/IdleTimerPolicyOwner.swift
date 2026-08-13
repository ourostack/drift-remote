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
final class IdleTimerPolicyOwner {
    init(endpoint: any IdleTimerApplying = ApplicationIdleTimerEndpoint()) {}

    func setDemand(_ demanded: Bool) {}
}
