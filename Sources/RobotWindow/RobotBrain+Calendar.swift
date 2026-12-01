import Foundation
import RobotKit

/// Calendar: next-up text, pre-event nudges, and quiet mode during events or screen sharing.
extension RobotBrain {

    func attach(calendar: CalendarService) {
        self.calendarService = calendar
        observeChanges { [weak self] in
            guard let self, let calendar = self.calendarService else { return }
            _ = calendar.revision
            self.calendarChanged()
        }
    }

    /// Quiet because of a meeting or screen sharing (not quiet hours).
    var isMeetingQuiet: Bool { inMeeting || isPresenting }

    func setPresenting(_ on: Bool) {
        presentingManually = on
        calendarBeat(now: Date())
    }

    private func calendarChanged() {
        rescheduleEventNotifications()
        calendarBeat(now: Date())
    }

    /// Runs on the heartbeat: meeting quiet mode, next-up text, pre-event bubbles.
    func calendarBeat(now: Date) {
        let wasQuiet = isMeetingQuiet
        if let calendar = calendarService {
            calendar.refreshIfStale()
            inMeeting = calendar.currentEvent(at: now) != nil
            summary?.nextUp = calendar.nextUpText(now: now)
        } else {
            inMeeting = false
        }
        isPresenting = presentingManually || ScreenShareDetector.isSharing()

        let quiet = isMeetingQuiet
        robot.setWanderBlocked(quiet, reason: "meeting")
        robot.setDimmed(quiet && settings.dimDuringEvents)
        if quiet && !wasQuiet {
            bubbles.dismiss()
            Log.ui.info("meeting quiet on")
        } else if !quiet && wasQuiet {
            Log.ui.info("meeting quiet off")
        }

        nudgeUpcomingEvent(now: now)
    }

    /// One bubble per event, `eventLeadMinutes` before it starts.
    private func nudgeUpcomingEvent(now: Date) {
        guard let calendar = calendarService else { return }
        let lead = TimeInterval(settings.eventLeadMinutes * 60)
        for event in calendar.upcomingToday(after: now) {
            let until = event.start.timeIntervalSince(now)
            guard until <= lead else { break }
            let key = "\(event.id)|\(event.start.timeIntervalSince1970)"
            guard !eventNudged.contains(key) else { continue }
            let shown = say(.eventSoon,
                            context: ["event": Self.short(event.title.lowercased(), max: 24),
                                      "minutes": "\(max(1, Int((until / 60).rounded())))"],
                            urgency: .important) { [weak self] in self?.openToday() }
            if shown || isMeetingQuiet { eventNudged.insert(key) }
            return
        }
    }

    /// Notifications are scheduled ahead of time so they fire even mid-meeting.
    func rescheduleEventNotifications() {
        guard let calendar = calendarService, let notifications else { return }
        notifications.cancel(ids: Array(scheduledEventIDs))
        scheduledEventIDs.removeAll()
        let lead = TimeInterval(settings.eventLeadMinutes * 60)
        let time = Date.FormatStyle(date: .omitted, time: .shortened)
        for event in calendar.upcomingToday() {
            let id = "event-\(event.id)-\(Int(event.start.timeIntervalSince1970))"
            notifications.schedule(.event, id: id, title: event.title,
                                   body: "starts at \(event.start.formatted(time).lowercased()) (in \(settings.eventLeadMinutes) min)",
                                   at: event.start.addingTimeInterval(-lead))
            scheduledEventIDs.insert(id)
        }
    }
}
