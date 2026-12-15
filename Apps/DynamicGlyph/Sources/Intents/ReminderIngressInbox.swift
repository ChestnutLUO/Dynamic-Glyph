import Combine
import Foundation

/// Where a long cooldown reminder's Open Ingress leaves its request for the
/// app's screens: the alarm's button (`OpenIngressFromReminderIntent`) and a
/// tap on the notification (`AppNotificationDelegate`) post the same one.
///
/// On a cold launch either arrives before the home screen exists, so the
/// request is kept here rather than only announced; `posted` tells a screen
/// that is already up.
@MainActor
final class ReminderIngressInbox {
    static let shared = ReminderIngressInbox()

    private var request = ReminderIngressRequest()
    private let postedSubject = PassthroughSubject<Void, Never>()

    var posted: AnyPublisher<Void, Never> { postedSubject.eraseToAnyPublisher() }

    init() {}

    func post() {
        request.receive(at: ProcessInfo.processInfo.systemUptime)
        postedSubject.send()
    }

    func resolve(_ app: ReminderIngressRequest.AppState) -> ReminderIngressRequest.Outcome {
        request.resolve(app, at: ProcessInfo.processInfo.systemUptime)
    }
}
