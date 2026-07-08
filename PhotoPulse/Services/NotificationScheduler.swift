//  NotificationScheduler.swift
//  Schedules the monthly "unused photos ready to clean" local notification.

import Foundation
import os
import UserNotifications

private let logger = Logger(subsystem: "com.photopulse.app", category: "NotificationScheduler")

enum NotificationScheduler {

    /// Stable identifier so re-scheduling replaces the previous request.
    private static let monthlyReminderIdentifier = "com.photopulse.notification.monthlyReminder"

    static func requestAuthorization() async -> Bool {
        do {
            return try await UNUserNotificationCenter.current()
                .requestAuthorization(options: [.alert, .badge, .sound])
        } catch {
            logger.error("Notification authorization failed: \(error.localizedDescription)")
            return false
        }
    }

    /// Monthly repeating local notification on the 1st of each month at 09:00.
    /// Adding with the same identifier replaces any previously scheduled reminder.
    static func scheduleMonthlyReminder(unusedBytes: Int64) {
        let content = UNMutableNotificationContent()
        content.title = "Monthly Photo Cleanup"
        content.body = "You have \(formattedBytes(unusedBytes)) of unused photos ready to clean"
        content.sound = .default

        var dateComponents = DateComponents()
        dateComponents.day = 1
        dateComponents.hour = 9
        let trigger = UNCalendarNotificationTrigger(dateMatching: dateComponents, repeats: true)

        let request = UNNotificationRequest(
            identifier: monthlyReminderIdentifier,
            content: content,
            trigger: trigger
        )
        UNUserNotificationCenter.current().add(request) { error in
            if let error {
                logger.error("Failed to schedule monthly reminder: \(error.localizedDescription)")
            }
        }
    }

    static func cancelMonthlyReminder() {
        UNUserNotificationCenter.current()
            .removePendingNotificationRequests(withIdentifiers: [monthlyReminderIdentifier])
    }
}
