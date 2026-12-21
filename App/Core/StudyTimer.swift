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

    var isRunning: Bool { endsAt != nil }
    func remaining(at now: Date) -> TimeInterval {
        if let endsAt { return max(0, endsAt.timeIntervalSince(now)) }
        return left
    }

    mutating func start(study: Int, rest: Int, now: Date) {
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
    mutating func resume(now: Date) {
        guard !isRunning, phase != .idle else { return }
        endsAt = now.addingTimeInterval(left); left = 0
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
            phase = .rest
            length = restLength
            startedAt = end
            endsAt = end.addingTimeInterval(restLength)
            _ = advance(now: now)
            return done
        }
        // The break is over. If the app is open the next batch starts, as in v1.
        // If it ended while the app was closed, wait: otherwise fake study time would be logged.
        let study = lastStudy
        if now.timeIntervalSince(end) < 3, let study {
            phase = .study; length = study; startedAt = now; endsAt = now.addingTimeInterval(study)
        } else {
            phase = .idle; endsAt = nil; left = 0; startedAt = nil
        }
        return nil
    }
    var lastStudy: TimeInterval?

    private mutating func log(seconds: TimeInterval) -> StudyLog? {
        lastStudy = length
        guard seconds >= 60, let startedAt else { return nil }
        return StudyLog(start: startedAt, seconds: Int(seconds), deadlineID: deadlineID, courseID: courseID)
    }
}
