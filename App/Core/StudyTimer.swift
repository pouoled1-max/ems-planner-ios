import Foundation

/// Timer based on clock time, not on ticks, so it stays right when the phone is locked
/// or the app is closed (v1 counted ticks and stopped when the screen turned off).
struct StudyTimer: Codable, Equatable {
    enum Phase: String, Codable { case idle, study, rest }

    var phase: Phase = .idle
    var endsAt: Date?               // set while running
    var left: TimeInterval = 0      // seconds left while paused
    var length: TimeInterval = 0    // full length of this phase
    var startedAt: Date?
    var restLength: TimeInterval = 300
    var deadlineID: UUID?
    var courseID: UUID?

    var inRow = 0                   // batches finished back to back, for the long break
    var lastEnd: Date?

    var isRunning: Bool { endsAt != nil }
    func remaining(at now: Date) -> TimeInterval {
        if let endsAt { return max(0, endsAt.timeIntervalSince(now)) }
        return left
    }

    mutating func start(study: Int, rest: Int, now: Date) {
        if let lastEnd, now.timeIntervalSince(lastEnd) < 3600 {} else { inRow = 0 }
        phase = .study
        length = TimeInterval(study * 60)
        restLength = TimeInterval(rest * 60)
        startedAt = now
        left = 0
        endsAt = now.addingTimeInterval(length)
    }
    mutating func pause(now: Date) {
        guard isRunning else { return }
        left = remaining(at: now); endsAt = nil
    }
    /// Resuming on another day first logs the part already studied, under the day it was studied.
    @discardableResult mutating func resume(now: Date) -> StudyLog? {
        guard !isRunning, phase != .idle else { return nil }
        var done: StudyLog?
        if phase == .study, let startedAt, !Cal.g.isDate(startedAt, inSameDayAs: now) {
            done = log(seconds: length - left)
            if done != nil { length = left; self.startedAt = now }
        }
        endsAt = now.addingTimeInterval(left); left = 0
        return done
    }

    /// Ends early. Study time of a minute or more is still logged.
    mutating func stop(now: Date) -> StudyLog? {
        defer { phase = .idle; endsAt = nil; left = 0; startedAt = nil }
        guard phase == .study else { return nil }
        return log(seconds: length - remaining(at: now))
    }

    /// Call every second and whenever the app opens.
    mutating func advance(now: Date) -> StudyLog? {
        guard let end = endsAt, now >= end else { return nil }
        if phase == .study {
            let done = log(seconds: length)
            inRow += 1
            lastEnd = end
            phase = .rest
            length = nextRest(after: inRow)
            startedAt = end
            endsAt = end.addingTimeInterval(length)
            _ = advance(now: now)
            return done
        }
        // The break is over. Wait for the user: starting by itself would log study time nobody did.
        lastEnd = end
        phase = .idle; endsAt = nil; left = 0; startedAt = nil
        return nil
    }

    /// The usual break, or the long one after every 4 batches in a row.
    func nextRest(after n: Int) -> TimeInterval {
        n % 4 == 0 ? max(restLength, TimeInterval(StudyPlan.longBreak * 60)) : restLength
    }

    private func log(seconds: TimeInterval) -> StudyLog? {
        guard seconds >= 60, let startedAt else { return nil }
        return StudyLog(start: startedAt, seconds: Int(seconds), deadlineID: deadlineID, courseID: courseID)
    }
}
