import Foundation
import UserNotifications

/// 本地通知（iOS）：
/// - 效期提醒：为每条「在库且未过期」记录安排「过期前 2 分钟」本地通知（对应 Android ExpiryAlarmScheduler/Receiver）
///   userInfo 带 open_record_id，点击后由 ExpiryChannels 通知 Flutter 直接弹「处理记录」。
/// - 每日打烊：每天打烊时刻（设置页可配）发本地通知提醒打开 App 清理；
///   iOS 本地通知无法在后台执行清理代码，打开 App（点击通知或主动进入）时由 Dart 按同一规则归档 cleared。
final class ExpiryNotifications: NSObject, UNUserNotificationCenterDelegate {

  static let shared = ExpiryNotifications()

  private let expirePrefix = "expiry.expire."
  private let closeId = "expiry.close"
  private let idsKey = "expiry.scheduledExpireIds"
  private let closeTimesKey = "expiry.closeTimes"
  private let defaults = UserDefaults.standard

  private override init() {
    super.init()
  }

  /// App 启动时调用：设代理 + 申请通知权限
  func setup() {
    let center = UNUserNotificationCenter.current()
    center.delegate = self
    center.requestAuthorization(options: [.alert, .sound, .badge]) { granted, error in
      NSLog("[ExpiryNotify] auth granted=%@ error=%@", granted ? "true" : "false", String(describing: error))
    }
  }

  private var scheduledIds: [String] {
    get { defaults.stringArray(forKey: idsKey) ?? [] }
    set { defaults.set(newValue, forKey: idsKey) }
  }

  /// 重排「过期前 2 分钟」提醒（items: [{id,title,at(ms)}]）
  func reschedule(items: [[String: Any]]) {
    let center = UNUserNotificationCenter.current()
    let old = scheduledIds.map { expirePrefix + $0 }
    if !old.isEmpty {
      center.removePendingNotificationRequests(withIdentifiers: old)
    }
    let nowMs = Date().timeIntervalSince1970 * 1000.0
    var newIds: [String] = []
    for m in items {
      guard let id = m["id"] as? String, !id.isEmpty else { continue }
      guard let at = (m["at"] as? NSNumber)?.doubleValue, at > 0 else { continue }
      let title = (m["title"] as? String) ?? "物料"
      let content = UNMutableNotificationContent()
      content.title = "效期提醒"
      content.body = "「\(title)」将在 2 分钟后过期，请及时处理"
      content.sound = .default
      content.userInfo = ["open_record_id": id]
      let interval = max(1.0, (at - nowMs) / 1000.0)
      let trigger = UNTimeIntervalNotificationTrigger(timeInterval: interval, repeats: false)
      center.add(UNNotificationRequest(identifier: expirePrefix + id, content: content, trigger: trigger)) { err in
        if let err = err { NSLog("[ExpiryNotify] add expire failed: %@", String(describing: err)) }
      }
      if !newIds.contains(id) { newIds.append(id) }
    }
    scheduledIds = newIds
    logPending("schedule")
  }

  /// 每日打烊提醒（重复日历触发）
  func scheduleClose(hour: Int, minute: Int, openHour: Int, openMinute: Int) {
    let h = (0...23).contains(hour) ? hour : 21
    let m = (0...59).contains(minute) ? minute : 0
    let oh = (0...23).contains(openHour) ? openHour : 7
    let om = (0...59).contains(openMinute) ? openMinute : 0
    defaults.set([h, m, oh, om], forKey: closeTimesKey)

    let center = UNUserNotificationCenter.current()
    center.removePendingNotificationRequests(withIdentifiers: [closeId])
    let content = UNMutableNotificationContent()
    content.title = "打烊时间到"
    content.body = "点击打开「古茗效期」，清理到下次营业前到期的物料"
    content.sound = .default
    var comps = DateComponents()
    comps.hour = h
    comps.minute = m
    let trigger = UNCalendarNotificationTrigger(dateMatching: comps, repeats: true)
    center.add(UNNotificationRequest(identifier: closeId, content: content, trigger: trigger)) { err in
      if let err = err { NSLog("[ExpiryNotify] add close failed: %@", String(describing: err)) }
    }
    logPending("scheduleClose")
  }

  /// 诊断日志：当前待触发的本地通知（可在 Console / simctl log 查看）
  private func logPending(_ tag: String) {
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
      UNUserNotificationCenter.current().getPendingNotificationRequests { reqs in
        let ids = reqs.map { $0.identifier }.sorted().joined(separator: ",")
        NSLog("[ExpiryNotify] %@ pending=%d ids=[%@]", tag, reqs.count, ids)
      }
    }
  }

  // MARK: - UNUserNotificationCenterDelegate

  func userNotificationCenter(
    _ center: UNUserNotificationCenter,
    willPresent notification: UNNotification,
    withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
  ) {
    // App 在前台也展示横幅 + 响铃（对应 Android 高优先级通知）
    completionHandler([.banner, .sound, .badge])
  }

  func userNotificationCenter(
    _ center: UNUserNotificationCenter,
    didReceive response: UNNotificationResponse,
    withCompletionHandler completionHandler: @escaping () -> Void
  ) {
    let info = response.notification.request.content.userInfo
    if let id = info["open_record_id"] as? String, !id.isEmpty {
      ExpiryChannels.shared.onOpenRecord(id)
    }
    completionHandler()
  }
}
