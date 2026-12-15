import Combine
import Foundation
import Testing
import UserNotifications

@Suite("Reminder's Open Ingress")
struct ReminderIngressTests {
    typealias AppState = ReminderIngressRequest.AppState

    static let idle = AppState(isActive: true, isSettingUp: false, capture: .idle)
    static let capturing = AppState(isActive: true, isSettingUp: false, capture: .capturing)
    static let busy = AppState(isActive: true, isSettingUp: false, capture: .busy)
    static let launching = AppState(isActive: false, isSettingUp: false, capture: .idle)

    // MARK: - The request

    @Test("Nothing happens until a reminder asks")
    func nothingAsked() {
        var request = ReminderIngressRequest()
        #expect(request.resolve(Self.idle, at: 10) == .none)
        #expect(request.resolve(Self.capturing, at: 10) == .none)
        #expect(!request.isPending)
    }

    @Test("Capturing, the game opens at once, and once")
    func capturing() {
        var request = ReminderIngressRequest()
        request.receive(at: 5)
        #expect(request.resolve(Self.capturing, at: 5.1) == .openIngress)
        #expect(!request.isPending)
        #expect(request.resolve(Self.capturing, at: 6) == .none)
    }

    @Test("Idle, the app asks for screen sharing, then opens the game")
    func idle() {
        var request = ReminderIngressRequest()
        request.receive(at: 5)
        #expect(request.resolve(Self.idle, at: 5.1) == .startThenOpenIngress)
        #expect(!request.isPending)
        // The sheet coming and going activates the app again: nothing more.
        #expect(request.resolve(Self.idle, at: 8) == .none)
    }

    @Test("A cold launch keeps the request until the app is in front, then acts once")
    func coldLaunch() {
        var request = ReminderIngressRequest()
        // The alarm's intent or the notification arrives before the home screen is up.
        request.receive(at: 0)
        #expect(request.resolve(Self.launching, at: 0.1) == .wait)
        #expect(request.resolve(Self.launching, at: 1.5) == .wait)
        #expect(request.isPending)
        #expect(request.resolve(Self.idle, at: 2) == .startThenOpenIngress)
        #expect(request.resolve(Self.idle, at: 3) == .none)
    }

    @Test("Waiting for sharing or stopping, the app is only brought forward, and nothing is kept for after")
    func busy() {
        var request = ReminderIngressRequest()
        request.receive(at: 0)
        #expect(request.resolve(Self.busy, at: 0.2) == .skip(.busy))
        #expect(!request.isPending)
        // Once the sheet is answered or Stop is done, the reminder does not come back.
        #expect(request.resolve(Self.idle, at: 4) == .none)
        #expect(request.resolve(Self.capturing, at: 5) == .none)
    }

    @Test("Setup is left as it is, and the request is not kept for after it")
    func setup() {
        var request = ReminderIngressRequest()
        request.receive(at: 0)
        let launchingIntoSetup = AppState(isActive: false, isSettingUp: true, capture: .idle)
        #expect(request.resolve(launchingIntoSetup, at: 0.1) == .wait)
        let settingUp = AppState(isActive: true, isSettingUp: true, capture: .idle)
        #expect(request.resolve(settingUp, at: 0.5) == .skip(.setup))
        #expect(request.resolve(Self.idle, at: 20) == .none)
    }

    @Test("A request the app never came forward for expires")
    func expiry() {
        var request = ReminderIngressRequest()
        request.receive(at: 0)
        #expect(request.resolve(Self.launching, at: 10) == .wait)
        #expect(request.resolve(Self.capturing, at: ReminderIngressRequest.patience + 1) == .skip(.expired))
        #expect(!request.isPending)
        #expect(request.resolve(Self.capturing, at: ReminderIngressRequest.patience + 2) == .none)
    }

    @Test("Taps before the app looks are one request, timed from the latest")
    func tapsMerge() {
        var request = ReminderIngressRequest()
        request.receive(at: 0)
        request.receive(at: 20)
        #expect(request.resolve(Self.launching, at: 25) == .wait)
        #expect(request.resolve(Self.idle, at: 40) == .startThenOpenIngress)
        #expect(request.resolve(Self.idle, at: 41) == .none)
    }

    // MARK: - The inbox

    @MainActor
    @Test("The inbox keeps a cold launch's request and tells a screen that is up")
    func inbox() {
        let inbox = ReminderIngressInbox()
        var announcements = 0
        let subscription = inbox.posted.sink { announcements += 1 }
        #expect(inbox.resolve(Self.idle) == .none)
        inbox.post()
        #expect(announcements == 1)
        #expect(inbox.resolve(Self.launching) == .wait)
        #expect(inbox.resolve(Self.idle) == .startThenOpenIngress)
        #expect(inbox.resolve(Self.idle) == .none)
        inbox.post()
        #expect(announcements == 2)
        #expect(inbox.resolve(Self.capturing) == .openIngress)
        subscription.cancel()
    }

    // MARK: - The game after the start

    @Test("A reminder's start opens the game when capture starts, once")
    func firesOnce() {
        var afterStart = IngressAfterStart()
        afterStart.askedForSharing(byReminder: true)
        #expect(afterStart.isArmed)
        #expect(afterStart.captureStarted() == true)
        #expect(!afterStart.isArmed)
        // A later capture, after Stop and a Start of the player's own.
        afterStart.ended()
        afterStart.askedForSharing(byReminder: false)
        #expect(afterStart.captureStarted() == false)
    }

    @Test("A Start of the player's own never opens the game")
    func ownStart() {
        var afterStart = IngressAfterStart()
        afterStart.askedForSharing(byReminder: false)
        #expect(!afterStart.isArmed)
        #expect(afterStart.captureStarted() == false)
    }

    @Test("A cancelled or failed start leaves nothing for the player's next Start")
    func cancelledOrFailed() {
        var afterStart = IngressAfterStart()
        afterStart.askedForSharing(byReminder: true)
        // Cancel, or iOS refusing the sheet, ends the start.
        afterStart.ended()
        #expect(!afterStart.isArmed)
        #expect(afterStart.captureStarted() == false)
        afterStart.askedForSharing(byReminder: false)
        #expect(afterStart.captureStarted() == false)
    }

    @Test("Stop while waiting for sharing leaves nothing for the next capture")
    func stopped() {
        var afterStart = IngressAfterStart()
        afterStart.askedForSharing(byReminder: true)
        afterStart.ended()
        #expect(afterStart.captureStarted() == false)
    }

    @Test("A reminder's start after a cancelled one opens the game")
    func againAfterCancel() {
        var afterStart = IngressAfterStart()
        afterStart.askedForSharing(byReminder: true)
        afterStart.ended()
        afterStart.askedForSharing(byReminder: true)
        #expect(afterStart.captureStarted() == true)
        #expect(afterStart.captureStarted() == false)
    }

    // MARK: - The notification

    @Test("Only a tap on a long cooldown's notification opens the game")
    func notificationTap() {
        let tap = UNNotificationDefaultActionIdentifier
        #expect(AppNotificationDelegate.opensIngress(identifier: "long-cooldown.portal-1", action: tap))
        #expect(!AppNotificationDelegate.opensIngress(identifier: "recording-limit.photos", action: tap))
        #expect(!AppNotificationDelegate.opensIngress(identifier: "long-cooldown.portal-1",
                                                      action: UNNotificationDismissActionIdentifier))
        #expect(!AppNotificationDelegate.opensIngress(identifier: "other.long-cooldown.", action: tap))
    }
}
