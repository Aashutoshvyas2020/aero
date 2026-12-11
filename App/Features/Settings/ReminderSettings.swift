import Observation
import SwiftUI
import UIKit
@preconcurrency import UserNotifications

@MainActor
@Observable
final class ReminderSettings {
  private static let identifier = "aero.daily-drill-reminder"
  private static let timeKey = "aero.daily-drill-reminder.time"
  private static let defaultMinute = 18 * 60

  private let center = UNUserNotificationCenter.current()
  private let defaults = UserDefaults.standard

  private(set) var minute = UserDefaults.standard.object(forKey: ReminderSettings.timeKey) as? Int
    ?? ReminderSettings.defaultMinute
  private(set) var scheduledMinute = UserDefaults.standard.object(forKey: ReminderSettings.identifier) as? Int
  private(set) var isBlocked = false
  private(set) var isBusy = false
  private(set) var issue: String?

  var isEnabled: Bool { scheduledMinute != nil }
  var time: Date { Self.date(for: minute) }

  // The picker edits a wall-clock time, independent of today's date and daylight saving.
  static func date(for minute: Int) -> Date {
    Date(timeIntervalSinceReferenceDate: TimeInterval(minute * 60))
  }

  func chooseTime(_ date: Date) {
    let parts = Calendar(identifier: .gregorian).dateComponents(in: .gmt, from: date)
    if let hour = parts.hour, let minute = parts.minute {
      setTime(hour * 60 + minute)
    }
  }

  func refresh() async {
    guard !isBusy else { return }
    isBusy = true
    defer { isBusy = false }
    await reconcileSchedule()
  }

  func schedule(requestPermission: Bool) async {
    guard !isBusy else { return }
    isBusy = true
    issue = nil
    defer { isBusy = false }

    do {
      var status = await center.notificationSettings().authorizationStatus
      if status == .notDetermined, requestPermission {
        _ = try await center.requestAuthorization(options: [.alert, .sound])
        status = await center.notificationSettings().authorizationStatus
      }
      guard canSchedule(status) else {
        removeReminder()
        if !isBlocked { issue = String(localized: "Turn on notifications to schedule your reminder.") }
        return
      }

      let plannedMinute = minute
      let content = UNMutableNotificationContent()
      content.title = String(localized: "Time to train")
      content.body = String(localized: "Pick a drill and log your next soccer session.")
      content.sound = .default
      let trigger = UNCalendarNotificationTrigger(
        dateMatching: DateComponents(hour: plannedMinute / 60, minute: plannedMinute % 60),
        repeats: true
      )
      assert(trigger.nextTriggerDate() != nil)
      let request = UNNotificationRequest(identifier: Self.identifier, content: content, trigger: trigger)
      try await center.add(request)
      rememberSchedule(plannedMinute)
    } catch {
      await reconcileSchedule()
      issue = String(localized: "Couldn’t save the reminder. \(error.localizedDescription)")
    }
  }

  func disable(resetTime: Bool = false) {
    removeReminder()
    issue = nil
    if resetTime {
      minute = Self.defaultMinute
      defaults.removeObject(forKey: Self.timeKey)
    }
  }

  private func reconcileSchedule() async {
    let status = await center.notificationSettings().authorizationStatus
    guard canSchedule(status) else {
      if isBlocked || isEnabled { removeReminder() }
      return
    }

    let pending = await center.pendingNotificationRequests().first { $0.identifier == Self.identifier }
    if let trigger = pending?.trigger as? UNCalendarNotificationTrigger,
       let hour = trigger.dateComponents.hour, let minute = trigger.dateComponents.minute {
      let actualTime = hour * 60 + minute
      if scheduledMinute == nil || self.minute == scheduledMinute { setTime(actualTime) }
      rememberSchedule(actualTime)
    } else if isEnabled {
      rememberSchedule(nil)
      issue = String(localized: "No reminder is scheduled. Turn it on again to retry.")
    }
  }

  private func canSchedule(_ status: UNAuthorizationStatus) -> Bool {
    let authorized = status == .authorized || status == .provisional || status == .ephemeral
    isBlocked = !authorized && status != .notDetermined
    return authorized
  }

  private func setTime(_ value: Int) {
    guard minute != value else { return }
    minute = value
    defaults.set(value, forKey: Self.timeKey)
  }

  private func rememberSchedule(_ value: Int?) {
    guard scheduledMinute != value else { return }
    scheduledMinute = value
    if let value {
      defaults.set(value, forKey: Self.identifier)
    } else {
      defaults.removeObject(forKey: Self.identifier)
    }
  }

  private func removeReminder() {
    center.removePendingNotificationRequests(withIdentifiers: [Self.identifier])
    center.removeDeliveredNotifications(withIdentifiers: [Self.identifier])
    rememberSchedule(nil)
  }
}

struct SettingsReminderSection: View {
  let settings: ReminderSettings
  @Environment(\.scenePhase) private var scenePhase
  @Environment(\.openURL) private var openURL

  var body: some View {
    Section {
      Toggle(isOn: Binding(
        get: { settings.isEnabled },
        set: { enabled in
          if enabled {
            Task { await settings.schedule(requestPermission: true) }
          } else {
            settings.disable()
          }
        }
      )) {
        Label("Daily Reminder", systemImage: "bell")
      }
      .disabled(settings.isBlocked || settings.isBusy)

      DatePicker(selection: Binding(
        get: { settings.time },
        set: { settings.chooseTime($0) }
      ), displayedComponents: .hourAndMinute) {
        Label("Time", systemImage: "clock")
      }
      .environment(\.timeZone, .gmt)
      .disabled(settings.isBusy)

      if let scheduled = settings.scheduledMinute, scheduled != settings.minute {
        Text("Scheduled for \(ReminderSettings.date(for: scheduled), style: .time).")
          .font(AeroTheme.body(.footnote))
          .foregroundStyle(AeroTheme.muted)
          .environment(\.timeZone, .gmt)
        Button("Save New Time") {
          Task { await settings.schedule(requestPermission: false) }
        }
        .disabled(settings.isBusy)
      }

      if settings.isBlocked, let url = URL(string: UIApplication.openNotificationSettingsURLString) {
        Button {
          openURL(url)
        } label: {
          Label("Open iPhone Settings", systemImage: "gearshape")
        }
      }
    } header: {
      Text("Reminders")
    } footer: {
      if settings.isBlocked || settings.issue != nil {
        VStack(alignment: .leading, spacing: 6) {
          if settings.isBlocked {
            Text("Notifications are off for Aero. Allow them in iPhone Settings, then turn on Daily Reminder here.")
          }
          if let issue = settings.issue {
            Text(issue)
          }
        }
      }
    }
    .listRowBackground(AeroTheme.surface)
    .onChange(of: scenePhase, initial: true) {
      if scenePhase == .active { Task { await settings.refresh() } }
    }
  }
}
