//
//  StackTask.swift
//  Stack
//
//  A stack-based todo item model
//

import Foundation

final class StackTask: Codable, Identifiable {
    var id: UUID
    var title: String
    var startedAt: Date?
    var totalDuration: TimeInterval

    init(title: String) {
        self.id = UUID()
        self.title = title
        self.startedAt = nil
        self.totalDuration = 0
    }

    /// Start tracking time for this task
    func startTimer() {
        if startedAt == nil {
            startedAt = Date()
        }
    }

    /// Stop tracking time and accumulate duration
    func stopTimer() {
        if let started = startedAt {
            totalDuration += Date().timeIntervalSince(started)
            startedAt = nil
        }
    }

    /// Get the current elapsed time (including accumulated)
    func currentDuration(at now: Date = Date()) -> TimeInterval {
        var duration = totalDuration
        if let startedAt {
            duration += now.timeIntervalSince(startedAt)
        }
        return duration
    }

    /// Format duration as human-readable string
    func formattedDuration(at now: Date = Date()) -> String {
        let duration = currentDuration(at: now)
        let hours = Int(duration) / 3600
        let minutes = (Int(duration) % 3600) / 60
        let seconds = Int(duration) % 60

        if hours > 0 {
            return String(format: "%dh %dm", hours, minutes)
        } else if minutes > 0 {
            return String(format: "%dm %ds", minutes, seconds)
        } else {
            return String(format: "%ds", seconds)
        }
    }
}
