import SwiftUI
import Observation
import UserNotifications

// MARK: - Phase

enum TimerPhase: Equatable {
    case focus
    case breakTime

    var label: String {
        switch self {
        case .focus: "FOCUS"
        case .breakTime: "BREAK"
        }
    }

    var notificationTitle: String {
        switch self {
        case .focus: "Focus session complete"
        case .breakTime: "Break's over"
        }
    }

    var notificationBody: String {
        switch self {
        case .focus: "Time to take a break."
        case .breakTime: "Ready for the next focus session?"
        }
    }

    var tint: Color {
        switch self {
        case .focus: .accent
        case .breakTime: .cyan
        }
    }
}

extension Color {
    static let accent = Color(red: 0.43, green: 0.86, blue: 0.69)
}

// MARK: - Model

@MainActor
@Observable
final class TimerModel {

    // MARK: Constants

    static let focusRange = 1...90
    static let breakRange = 1...30
    /// Max phases to fast-forward after a long suspension before giving up and resetting.
    static let maxCatchUpTransitions = 4

    private enum Keys {
        static let focus = "focusMinutes"
        static let breakTime = "breakMinutes"
        static let autoStart = "autoStartNextPhase"
        static let sessions = "sessionCount"
        static let sessionsDay = "sessionCountDay"
    }

    private static let notificationID = "timer.phase.end"

    // MARK: Dependencies (injectable for tests)

    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let now: () -> Date
    @ObservationIgnored private let notificationsEnabled: Bool

    // MARK: Persisted settings

    var focusMinutes: Int = 25 {
        didSet {
            defaults.set(focusMinutes, forKey: Keys.focus)
            applyDurationChangeIfIdle(for: .focus)
        }
    }

    var breakMinutes: Int = 5 {
        didSet {
            defaults.set(breakMinutes, forKey: Keys.breakTime)
            applyDurationChangeIfIdle(for: .breakTime)
        }
    }

    var autoStartNextPhase: Bool = true {
        didSet { defaults.set(autoStartNextPhase, forKey: Keys.autoStart) }
    }

    // MARK: Timer state

    private(set) var phase: TimerPhase = .focus
    private(set) var secondsRemaining: Int = 25 * 60
    /// Length of the current phase in seconds, captured when the phase begins,
    /// so changing a setting never corrupts progress.
    private(set) var phaseTotal: Int = 25 * 60
    private(set) var isRunning = false
    private(set) var sessionCount = 0
    /// Increments each time a phase finishes on its own. Use as a haptic trigger.
    private(set) var phaseCompletions = 0

    @ObservationIgnored private var endDate: Date?
    @ObservationIgnored private var sessionCountDay = Date.distantPast

    // MARK: Derived

    var progress: Double {
        guard phaseTotal > 0 else { return 0 }
        return min(max(1 - Double(secondsRemaining) / Double(phaseTotal), 0), 1)
    }

    var timeString: String {
        String(format: "%02d:%02d", secondsRemaining / 60, secondsRemaining % 60)
    }

    // MARK: Init

    init(
        defaults: UserDefaults = .standard,
        now: @escaping () -> Date = { Date() },
        notificationsEnabled: Bool = true
    ) {
        self.defaults = defaults
        self.now = now
        self.notificationsEnabled = notificationsEnabled

        let focus = defaults.object(forKey: Keys.focus) as? Int ?? 25
        let brk = defaults.object(forKey: Keys.breakTime) as? Int ?? 5
        focusMinutes = min(max(focus, Self.focusRange.lowerBound), Self.focusRange.upperBound)
        breakMinutes = min(max(brk, Self.breakRange.lowerBound), Self.breakRange.upperBound)
        autoStartNextPhase = defaults.object(forKey: Keys.autoStart) as? Bool ?? true

        sessionCount = defaults.integer(forKey: Keys.sessions)
        sessionCountDay = defaults.object(forKey: Keys.sessionsDay) as? Date ?? .distantPast
        refreshDay()

        phaseTotal = focusMinutes * 60
        secondsRemaining = phaseTotal
    }

    // MARK: Intents

    func toggle() {
        isRunning ? pause() : start()
    }

    func reset() {
        halt()
        phaseTotal = duration(for: phase)
        secondsRemaining = phaseTotal
    }

    /// Jump to the next phase. Skipping a focus session does not count it.
    func skip() {
        let wasRunning = isRunning
        halt()
        togglePhase(countSession: false)
        if wasRunning { start() }
    }

    /// Call from a ~1s (or faster) loop while running.
    func tick() {
        guard isRunning, let endDate else { return }
        let remaining = Int(ceil(endDate.timeIntervalSince(now())))
        if remaining <= 0 {
            advance(finishedAt: endDate)
        } else if remaining != secondsRemaining {
            secondsRemaining = remaining
        }
    }

    /// Call when the scene becomes active again.
    func sync() {
        refreshDay()
        tick()
    }

    // MARK: Start / pause

    private func start() {
        guard secondsRemaining > 0 else { return }
        endDate = now().addingTimeInterval(TimeInterval(secondsRemaining))
        isRunning = true
        scheduleNotification()
    }

    private func pause() {
        if let endDate {
            secondsRemaining = max(0, Int(ceil(endDate.timeIntervalSince(now()))))
        }
        halt()
    }

    /// Stops the clock and clears any pending alert without touching `secondsRemaining`.
    private func halt() {
        isRunning = false
        endDate = nil
        cancelNotification()
    }

    // MARK: Phase transitions

    private func duration(for phase: TimerPhase) -> Int {
        (phase == .focus ? focusMinutes : breakMinutes) * 60
    }

    private func togglePhase(countSession: Bool) {
        if phase == .focus {
            if countSession { incrementSessions() }
            phase = .breakTime
        } else {
            phase = .focus
        }
        phaseTotal = duration(for: phase)
        secondsRemaining = phaseTotal
    }

    /// Chains the next phase from the *previous end date* (no drift) and
    /// fast-forwards through any phases that elapsed while suspended.
    private func advance(finishedAt: Date) {
        phaseCompletions += 1
        var end = finishedAt
        var transitions = 0

        while true {
            togglePhase(countSession: true)
            transitions += 1

            guard autoStartNextPhase else {
                halt()
                return
            }

            end = end.addingTimeInterval(TimeInterval(phaseTotal))
            if end > now() { break }

            if transitions >= Self.maxCatchUpTransitions {
                // Away far too long; start fresh rather than inflating the session count.
                halt()
                phase = .focus
                phaseTotal = duration(for: .focus)
                secondsRemaining = phaseTotal
                return
            }
        }

        endDate = end
        secondsRemaining = max(0, Int(ceil(end.timeIntervalSince(now()))))
        scheduleNotification()
    }

    private func applyDurationChangeIfIdle(for changed: TimerPhase) {
        guard !isRunning, phase == changed else { return }
        phaseTotal = duration(for: changed)
        secondsRemaining = phaseTotal
    }

    // MARK: Sessions (reset daily)

    private func incrementSessions() {
        refreshDay()
        sessionCount += 1
        defaults.set(sessionCount, forKey: Keys.sessions)
    }

    private func refreshDay() {
        let current = now()
        if !Calendar.current.isDate(sessionCountDay, inSameDayAs: current) {
            sessionCount = 0
            sessionCountDay = current
            defaults.set(0, forKey: Keys.sessions)
            defaults.set(current, forKey: Keys.sessionsDay)
        }
    }

    // MARK: Notifications

    /// Schedules an alert for the end of the *current* phase. If the app is
    /// suspended, this is what tells the user; on return, `sync()` catches the
    /// timer up and schedules the next one.
    private func scheduleNotification() {
        guard notificationsEnabled, let scheduledEnd = endDate else { return }
        let phase = self.phase
        let interval = max(1, scheduledEnd.timeIntervalSince(now()))

        Task {
            let center = UNUserNotificationCenter.current()
            // Returns immediately once the user has already decided.
            _ = try? await center.requestAuthorization(options: [.alert, .sound])

            // The user may have paused/reset while the permission prompt was up.
            guard isRunning, endDate == scheduledEnd else { return }

            let content = UNMutableNotificationContent()
            content.title = phase.notificationTitle
            content.body = phase.notificationBody
            content.sound = .default

            let request = UNNotificationRequest(
                identifier: Self.notificationID,
                content: content,
                trigger: UNTimeIntervalNotificationTrigger(timeInterval: interval, repeats: false)
            )
            center.removePendingNotificationRequests(withIdentifiers: [Self.notificationID])
            try? await center.add(request)
        }
    }

    private func cancelNotification() {
        guard notificationsEnabled else { return }
        UNUserNotificationCenter.current()
            .removePendingNotificationRequests(withIdentifiers: [Self.notificationID])
    }
}
