//
//  HomeFormatting.swift
//  MeadowHub
//
//  Ports of meadow-web's src/utils/time.ts and text.ts helpers the home page uses.
//

import Foundation

enum HomeFormatting {
    /// "1 item", "17,283 items"
    static func pluralize(_ count: Int, _ single: String, _ plural: String) -> String {
        "\(count.formatted()) \(count == 1 ? single : plural)"
    }

    /// Whole 24-hour periods since `seconds` (not calendar days, like the web).
    static func daysAgo(_ seconds: Double, now: Date = .now) -> Int {
        Int(floor((now.timeIntervalSince1970 - seconds) / 86_400))
    }

    /// "Today", "Yesterday", "Monday", "Mar 4", "Mar 4, 2025"
    static func timestamp(_ seconds: Double, now: Date = .now) -> String {
        let date = Date(timeIntervalSince1970: seconds)
        let days = daysAgo(seconds, now: now)
        if days == 0 { return "Today" }
        if days == 1 { return "Yesterday" }

        var iso = Calendar(identifier: .iso8601)
        iso.timeZone = .current
        if iso.isDate(date, equalTo: now, toGranularity: .weekOfYear) {
            return date.formatted(.dateTime.weekday(.wide))
        }
        if Calendar.current.isDate(date, equalTo: now, toGranularity: .year) {
            return date.formatted(.dateTime.month(.abbreviated).day())
        }
        return date.formatted(.dateTime.month(.abbreviated).day().year())
    }

    /// "Just now", "5 minutes ago", "Yesterday", "2 months ago"
    static func timeAgo(_ seconds: Double, now: Date = .now) -> String {
        let diff = Int(floor(now.timeIntervalSince1970 - seconds))
        if diff < 60 { return "Just now" }

        let minutes = diff / 60
        if minutes == 1 { return "1 minute ago" }
        if minutes < 60 { return "\(minutes) minutes ago" }

        let hours = minutes / 60
        if hours == 1 { return "1 hour ago" }
        if hours < 24 { return "\(hours) hours ago" }

        let days = hours / 24
        if days == 1 { return "Yesterday" }
        if days < 30 { return "\(days) days ago" }

        return "\(pluralize(days / 30, "month", "months")) ago"
    }

    /// "5:32 PM" today, otherwise how long ago.
    static func timeOrTimeAgo(_ seconds: Double, now: Date = .now) -> String {
        if daysAgo(seconds, now: now) == 0 {
            return Date(timeIntervalSince1970: seconds).formatted(.dateTime.hour().minute())
        }
        return timeAgo(seconds, now: now)
    }

    static func syncCaption(_ status: DeviceSyncStatus, now: Date = .now) -> String {
        switch status.status {
        case "error": "Sync error \(timeOrTimeAgo(status.updatedAt, now: now))"
        case "pending": "Pending sync"
        case "syncing": "Syncing"
        default: "Synced \(timeOrTimeAgo(status.updatedAt, now: now))"
        }
    }

    static func syncDetails(_ status: DeviceSyncStatus) -> (title: String, caption: String) {
        switch status.status {
        case "error":
            ("Sync error", status.error.flatMap { $0.isEmpty ? nil : $0 }
                ?? "Something went wrong while syncing your Meadow. Try restarting your Meadow if this keeps happening.")
        case "pending":
            ("Pending sync", "Make sure your Meadow is connected to Wi-Fi to sync! You can check its status by heading to the device's sync settings.")
        case "syncing":
            ("Syncing", "Your Meadow is syncing. Sit tight for a sec while it finishes up!")
        default:
            ("Synced", "Your Meadow is all up to date!")
        }
    }

    /// meters → miles, one decimal: 3.15mi → "3.2" (as the web shows it).
    static func miles(_ meters: Double) -> String {
        let rounded = (meters * 0.000621371 * 10).rounded() / 10
        return rounded.formatted(.number.precision(.fractionLength(0...1)))
    }

    /// Drops list markers ("- ", "- [ ] ", "* [x] ") from each line, like the web's notePreview.
    static func notePreview(_ text: String) -> String {
        text.split(separator: "\n", omittingEmptySubsequences: false)
            .map { $0.replacing(/^( *)[-*] (?:\[[ xX]\] )?/, with: "") }
            .joined(separator: "\n")
    }
}
