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
    private let endpoint: any IdleTimerApplying
    private var priorValue: Bool?

    init(endpoint: any IdleTimerApplying = ApplicationIdleTimerEndpoint()) {
        self.endpoint = endpoint
    }

    func setDemand(_ demanded: Bool) {
        if demanded {
            if priorValue == nil {
                priorValue = endpoint.isIdleTimerDisabled
            }
            if !endpoint.isIdleTimerDisabled {
                endpoint.isIdleTimerDisabled = true
            }
        } else if let priorValue {
            if endpoint.isIdleTimerDisabled != priorValue {
                endpoint.isIdleTimerDisabled = priorValue
            }
            self.priorValue = nil
        }
    }
}
