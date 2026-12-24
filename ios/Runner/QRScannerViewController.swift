import AVFoundation
import AudioToolbox
import Flutter
import UIKit

/// iOS 连续扫码页（AVFoundation 二维码识别，多码同框版）：
/// - 同框多个二维码一帧全部识别（一个镜头扫遍整排），扫到即记录、重复标签不计；
/// - 每个识别到的二维码**下方实时标注信息**：彩色状态角标（已过期 X / 今日到期 / 剩 X）+ 物料名 + 到期时间；
/// - 点「完 成」把全部条目以 JSON 回传 Flutter（{"items":[{raw,code,tpl,exp,qty,name}]}）。
final class QRScannerViewController: UIViewController, AVCaptureMetadataOutputObjectsDelegate {

  private let configJson: String
  private let onDone: (String?) -> Void

  // 配置（来自 Flutter config JSON）
  private var warn1: Double = 24
  private var warn2: Double = 72
  private var matByCode: [String: String] = [:]

  // 相机
  private let session = AVCaptureSession()
  private let sessionQueue = DispatchQueue(label: "com.workbuddy.expiry.scan")
  private var previewLayer: AVCaptureVideoPreviewLayer?
  private var configured = false

  // 扫描结果
  private struct Hit {
    let raw: String
    let code: String
    let tpl: String
    let exp: Int64
    let qty: Int
    let name: String
  }

  private struct Parsed {
    let code: String
    let exp: Int64
    let qty: Int
    let tpl: String
  }

  private var items: [Hit] = []
  private var dupCount = 0
  /// 同一 raw 的 3 秒冷却（多码同框：按码各自冷却）
  private var rawSeenAt: [String: TimeInterval] = [:]
  private let dupWindow: TimeInterval = 3.0
  /// 码离开画面后标注保留时长（防抖动闪烁）
  private let labelTTL: TimeInterval = 1.5
  private var finished = false

  // UI
  private let topBar = UIView()
  private let counterLabel = UILabel()
  private let doneButton = UIButton(type: .system)
  private let labelContainer = UIView()
  private let bottomBar = UIView()
  private let hintLabel = UILabel()
  private let recentStack = UIStackView()
  private var recentLines: [(String, UIColor)] = []

  /// 码下标注卡（按二维码内容索引）
  private var labelViews: [String: CodeLabelView] = [:]
  private var labelLastSeen: [String: TimeInterval] = [:]
  private var boxViews: [String: UIView] = [:]

  // 状态色按 WCAG AA 校准：填充色上白字 / 白底上彩字均 ≥ 4.5:1
  private static let cExpired = UIColor(red: 0xC0 / 255.0, green: 0x30 / 255.0, blue: 0x1F / 255.0, alpha: 1)
  private static let cUrgent = UIColor(red: 0xB4 / 255.0, green: 0x53 / 255.0, blue: 0x09 / 255.0, alpha: 1)
  private static let cSoon = UIColor(red: 0x25 / 255.0, green: 0x63 / 255.0, blue: 0xC9 / 255.0, alpha: 1)
  private static let cOk = UIColor(red: 0x18 / 255.0, green: 0x7A / 255.0, blue: 0x43 / 255.0, alpha: 1)
  private static let cGray = UIColor(red: 0x6B / 255.0, green: 0x72 / 255.0, blue: 0x80 / 255.0, alpha: 1)

  private static let codeRegex = try! NSRegularExpression(
    pattern: "^\\s*(\\d{6,26})\\s*\\*\\s*(\\d{1,3})\\s*\\*\\s*(\\d{2,4}-\\d{1,2}-\\d{1,2}[ T]\\d{1,2}:\\d{2})\\s*\\*\\s*(\\d{1,4})\\s*\\*\\s*(\\d{1,6})\\s*$"
  )

  init(configJson: String, onDone: @escaping (String?) -> Void) {
    self.configJson = configJson
    self.onDone = onDone
    super.init(nibName: nil, bundle: nil)
    parseConfig(configJson)
  }

  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  override var supportedInterfaceOrientations: UIInterfaceOrientationMask { .portrait }

  // MARK: - Lifecycle

  override func viewDidLoad() {
    super.viewDidLoad()
    view.backgroundColor = .black
    buildUI()
    setupCamera()
    let tap = UITapGestureRecognizer(target: self, action: #selector(handleTap))
    view.addGestureRecognizer(tap)
  }

  override func viewDidAppear(_ animated: Bool) {
    super.viewDidAppear(animated)
    if !configured {
      if !finished { finish(message: "打不开相机，请检查相机是否可用") }
      return
    }
    sessionQueue.async { [weak self] in
      guard let self = self else { return }
      if !self.session.isRunning { self.session.startRunning() }
    }
  }

  override func viewWillDisappear(_ animated: Bool) {
    super.viewWillDisappear(animated)
    sessionQueue.async { [weak self] in
      guard let self = self else { return }
      if self.session.isRunning { self.session.stopRunning() }
    }
  }

  override func viewDidLayoutSubviews() {
    super.viewDidLayoutSubviews()
    let w = view.bounds.width
    let h = view.bounds.height
    let safeTop = view.safeAreaInsets.top
    let safeBottom = view.safeAreaInsets.bottom
    previewLayer?.frame = view.bounds
    topBar.frame = CGRect(x: 0, y: 0, width: w, height: safeTop + 52)
    counterLabel.frame = CGRect(x: 16, y: safeTop, width: w - 110, height: 52)
    doneButton.frame = CGRect(x: w - 92, y: safeTop, width: 76, height: 52)
    labelContainer.frame = view.bounds
    let barH = 92 + safeBottom
    bottomBar.frame = CGRect(x: 0, y: h - barH, width: w, height: barH)
    hintLabel.frame = CGRect(x: 16, y: 10, width: w - 32, height: 34)
    recentStack.frame = CGRect(x: 16, y: 48, width: w - 32, height: 42)
  }

  // MARK: - UI

  private func buildUI() {
    topBar.backgroundColor = UIColor(white: 0, alpha: 0.7)
    view.addSubview(topBar)

    counterLabel.text = "已扫 0 件"
    counterLabel.textColor = .white
    counterLabel.font = .boldSystemFont(ofSize: 15)
    topBar.addSubview(counterLabel)

    doneButton.setTitle("完 成", for: .normal)
    doneButton.setTitleColor(UIColor(red: 0x8A / 255.0, green: 0xB4 / 255.0, blue: 0xF8 / 255.0, alpha: 1), for: .normal)
    doneButton.titleLabel?.font = .systemFont(ofSize: 15, weight: .medium)
    doneButton.addTarget(self, action: #selector(handleDone), for: .touchUpInside)
    topBar.addSubview(doneButton)

    // 码下标注层（每个识别到的二维码下方一张信息卡）
    labelContainer.isUserInteractionEnabled = false
    view.addSubview(labelContainer)

    bottomBar.backgroundColor = UIColor(white: 0, alpha: 0.6)
    view.addSubview(bottomBar)

    hintLabel.text = "对准标签连续扫 · 同框多码一次全识别\n小码对不上焦：点一下屏幕"
    hintLabel.textColor = UIColor(white: 1, alpha: 0.86)
    hintLabel.font = .systemFont(ofSize: 12.5)
    hintLabel.lineBreakMode = .byTruncatingTail
    hintLabel.numberOfLines = 2
    bottomBar.addSubview(hintLabel)

    recentStack.axis = .vertical
    recentStack.alignment = .leading
    recentStack.spacing = 2
    bottomBar.addSubview(recentStack)
  }

  // MARK: - Config

  private func parseConfig(_ json: String) {
    guard let data = json.data(using: .utf8),
          let any = try? JSONSerialization.jsonObject(with: data),
          let obj = any as? [String: Any] else { return }
    if let v = obj["warn1"] as? NSNumber { warn1 = v.doubleValue }
    if let v = obj["warn2"] as? NSNumber { warn2 = v.doubleValue }
    if let arr = obj["materials"] as? [[String: Any]] {
      for m in arr {
        let code = (m["code"] as? String) ?? ""
        let name = (m["name"] as? String) ?? ""
        if !code.isEmpty { matByCode[code] = name }
      }
    }
  }

  // MARK: - Camera

  private func setupCamera() {
    guard let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back)
      ?? AVCaptureDevice.default(for: .video) else { return }
    do {
      let input = try AVCaptureDeviceInput(device: device)
      if session.canAddInput(input) { session.addInput(input) }
      let output = AVCaptureMetadataOutput()
      if session.canAddOutput(output) {
        session.addOutput(output)
        output.setMetadataObjectsDelegate(self, queue: .main)
        if output.availableMetadataObjectTypes.contains(.qr) {
          output.metadataObjectTypes = [.qr]
        }
      }
      let layer = AVCaptureVideoPreviewLayer(session: session)
      layer.videoGravity = .resizeAspectFill
      layer.frame = view.bounds
      if let conn = layer.connection {
        if #available(iOS 17.0, *) {
          if conn.isVideoRotationAngleSupported(90) { conn.videoRotationAngle = 90 }
        } else if conn.isVideoOrientationSupported {
          conn.videoOrientation = .portrait
        }
      }
      view.layer.insertSublayer(layer, at: 0)
      previewLayer = layer
      configureFocus(device)
      configured = true
    } catch {
      configured = false
    }
  }

  private func configureFocus(_ device: AVCaptureDevice) {
    do {
      try device.lockForConfiguration()
      if device.isFocusModeSupported(.continuousAutoFocus) {
        device.focusMode = .continuousAutoFocus
      }
      if device.isExposureModeSupported(.continuousAutoExposure) {
        device.exposureMode = .continuousAutoExposure
      }
      device.unlockForConfiguration()
    } catch { }
  }

  /// 点屏幕触发一次中心对焦（小码容易失焦）
  @objc private func handleTap() {
    guard let device = (session.inputs.first as? AVCaptureDeviceInput)?.device else { return }
    do {
      try device.lockForConfiguration()
      if device.isFocusPointOfInterestSupported {
        device.focusPointOfInterest = CGPoint(x: 0.5, y: 0.5)
        if device.isFocusModeSupported(.autoFocus) { device.focusMode = .autoFocus }
      }
      if device.isExposurePointOfInterestSupported {
        device.exposurePointOfInterest = CGPoint(x: 0.5, y: 0.5)
        if device.isExposureModeSupported(.autoExpose) { device.exposureMode = .autoExpose }
      }
      device.unlockForConfiguration()
    } catch { }
  }

  // MARK: - Metadata（同框多码：一帧里所有码全部处理）

  func metadataOutput(_ output: AVCaptureMetadataOutput, didOutput metadataObjects: [AVMetadataObject], from connection: AVCaptureConnection) {
    guard !finished else { return }
    var seen = Set<String>()
    for obj in metadataObjects {
      guard let code = obj as? AVMetadataMachineReadableCodeObject,
            code.type == .qr,
            let raw = code.stringValue, !raw.isEmpty else { continue }
      if seen.contains(raw) { continue }
      seen.insert(raw)
      // 屏幕坐标（预览层已做旋转/缩放映射）
      var bounds: CGRect? = nil
      if let preview = previewLayer, let transformed = preview.transformedMetadataObject(for: code) as? AVMetadataMachineReadableCodeObject {
        bounds = transformed.bounds
      }
      updateLabel(raw: raw, bounds: bounds, now: Date().timeIntervalSince1970)
      handleHit(raw)
    }
    // 清理离场超过 labelTTL 的标注
    let now = Date().timeIntervalSince1970
    for (raw, t) in labelLastSeen where now - t > labelTTL {
      labelViews[raw]?.removeFromSuperview()
      labelViews[raw] = nil
      boxViews[raw]?.removeFromSuperview()
      boxViews[raw] = nil
      labelLastSeen[raw] = nil
    }
    // 同框多卡两两避让，防止标注互相叠压
    resolveLabelOverlaps()
  }

  /// 标注卡两两防重叠：重叠的按最小穿透轴推开（等分位移），迭代两轮收敛，最后夹回屏内
  private func resolveLabelOverlaps() {
    // 按 key 排序保证逐帧顺序稳定，避免字典遍历顺序抖动
    let views = labelViews.sorted { $0.key < $1.key }.map { $0.value }
    guard views.count > 1 else { return }
    let w = labelContainer.bounds.width, h = labelContainer.bounds.height
    guard w > 0, h > 0 else { return }
    let gap: CGFloat = 3
    for _ in 0..<2 {
      for i in 0..<views.count {
        for j in (i + 1)..<views.count {
          let a = views[i], b = views[j]
          var fa = a.frame, fb = b.frame
          let overlapX = min(fa.maxX, fb.maxX) - max(fa.minX, fb.minX)
          let overlapY = min(fa.maxY, fb.maxY) - max(fa.minY, fb.minY)
          guard overlapX > 0, overlapY > 0 else { continue }
          if overlapX <= overlapY {
            let push = (overlapX + gap) / 2
            if fa.midX <= fb.midX { fa.origin.x -= push; fb.origin.x += push }
            else { fa.origin.x += push; fb.origin.x -= push }
          } else {
            let push = (overlapY + gap) / 2
            if fa.midY <= fb.midY { fa.origin.y -= push; fb.origin.y += push }
            else { fa.origin.y += push; fb.origin.y -= push }
          }
          a.frame = fa; b.frame = fb
        }
      }
    }
    // 推开后夹回屏内
    for v in views {
      var f = v.frame
      f.origin.x = max(6, min(f.origin.x, w - f.width - 6))
      f.origin.y = max(56, min(f.origin.y, h - f.height - 20))
      v.frame = f
    }
  }

  /// 更新/创建某个二维码的下方标注卡
  private func updateLabel(raw: String, bounds: CGRect?, now: TimeInterval) {
    labelLastSeen[raw] = now
    let v = labelViews[raw] ?? {
      let nv = CodeLabelView()
      labelContainer.addSubview(nv)
      labelViews[raw] = nv
      return nv
    }()

    // 标注内容
    let color: UIColor
    if let parsed = parseCode(raw) {
      let exp = parsed.exp
      let nowMs = Int64(now * 1000.0)
      let rest = exp - nowMs
      let badge: String
      if rest <= 0 {
        badge = "已过期 \(humanize(-rest))"
        color = Self.cExpired
      } else if Double(rest) <= warn1 * 3600000.0 {
        badge = isSameDay(exp, nowMs) ? "今日到期" : "剩 \(humanize(rest))"
        color = Self.cUrgent
      } else if Double(rest) <= warn2 * 3600000.0 {
        badge = "剩 \(humanize(rest))"
        color = Self.cSoon
      } else {
        badge = "剩 \(humanize(rest))"
        color = Self.cOk
      }
      let name = (matByCode[parsed.code]?.isEmpty == false) ? matByCode[parsed.code]! : "未建档物料 \(parsed.code)"
      v.update(badge: badge, color: color, line1: name, line2: "到期 \(fmtTime(exp))")
    } else {
      color = Self.cGray
      v.update(badge: "非效期标签", color: Self.cGray, line1: "没有识别出标准结构", line2: "已忽略，不计数")
    }

    // 码外框：沿识别到的二维码画彩色描边方框（跟随效期状态着色）
    if let b = bounds, b.width > 0 {
      let boxV = boxViews[raw] ?? {
        let nv = UIView()
        nv.layer.borderWidth = 2.5
        nv.layer.cornerRadius = 8
        labelContainer.addSubview(nv)
        labelContainer.sendSubviewToBack(nv)
        boxViews[raw] = nv
        return nv
      }()
      boxV.layer.borderColor = color.cgColor
      boxV.layer.backgroundColor = color.withAlphaComponent(0.15).cgColor
      let pad = max(b.width, b.height) * 0.12
      boxV.frame = b.insetBy(dx: -pad, dy: -pad)
    }

    // 位置：贴在码的下方居中（放不下就放上方），防出界
    guard let b = bounds, b.width > 0 else { return }
    let size = v.sizeThatFits(CGSize(width: labelContainer.bounds.width - 24, height: 120))
    let w = view.bounds.width
    let h = view.bounds.height
    var top = b.maxY + 6
    var left = b.midX - size.width / 2
    left = max(6, min(left, w - size.width - 6))
    if top + size.height > h - 96 { top = b.minY - size.height - 6 } // 下方放不下 → 放码上方
    top = max(56, min(top, h - size.height - 8))
    v.frame = CGRect(x: left, y: top, width: size.width, height: size.height)
    labelContainer.bringSubviewToFront(v)
  }

  private func handleHit(_ raw: String) {
    let now = Date().timeIntervalSince1970
    if let prev = rawSeenAt[raw], now - prev < dupWindow { return }
    rawSeenAt[raw] = now

    guard let parsed = parseCode(raw) else {
      appendRecent("✗ 非效期标签，已忽略", color: Self.cUrgent)
      return
    }

    let codeId = parsed.code
    let exp = parsed.exp
    let qty = parsed.qty
    let tpl = parsed.tpl
    let name = (matByCode[codeId]?.isEmpty == false) ? matByCode[codeId]! : "未建档物料 \(codeId)"
    let nowMs = Int64(now * 1000.0)
    let rest = exp - nowMs
    let color: UIColor
    let state: String
    if rest <= 0 {
      color = Self.cExpired
      state = "已过期 \(humanize(-rest))"
    } else if Double(rest) <= warn1 * 3600000.0 {
      color = Self.cUrgent
      state = "24 小时内到期 · 剩 \(humanize(rest))"
    } else if Double(rest) <= warn2 * 3600000.0 {
      color = Self.cSoon
      state = "3 天内到期 · 剩 \(humanize(rest))"
    } else {
      color = Self.cOk
      state = "正常 · 剩 \(humanize(rest))"
    }

    if items.contains(where: { $0.raw == raw }) {
      dupCount += 1
      bumpCounter()
      appendRecent("✗ \(name) · 这个标签本次已扫过，重复不计", color: Self.cUrgent)
      return
    }

    items.append(Hit(raw: raw, code: codeId, tpl: tpl, exp: exp, qty: qty, name: name))
    bumpCounter()
    appendRecent("✓ \(name) · \(state)", color: color)

    let fb = UINotificationFeedbackGenerator()
    if rest <= 0 {
      fb.notificationOccurred(.error)
    } else if Double(rest) <= warn1 * 3600000.0 {
      fb.notificationOccurred(.warning)
    } else {
      fb.notificationOccurred(.success)
    }
    AudioServicesPlaySystemSound(1104)
  }

  // MARK: - Parsing

  private func parseCode(_ raw: String) -> Parsed? {
    let ns = raw as NSString
    let range = NSRange(location: 0, length: ns.length)
    guard let m = Self.codeRegex.firstMatch(in: raw, options: [], range: range),
          m.numberOfRanges >= 6 else { return nil }
    let code = ns.substring(with: m.range(at: 1))
    let stamp = ns.substring(with: m.range(at: 3)).trimmingCharacters(in: .whitespaces)
    guard let exp = parseStamp(stamp) else { return nil }
    let qty = Int(ns.substring(with: m.range(at: 4))) ?? 1
    let tpl = ns.substring(with: m.range(at: 5))
    return Parsed(code: code, exp: exp, qty: qty, tpl: tpl)
  }

  private func parseStamp(_ s: String) -> Int64? {
    let v = s.replacingOccurrences(of: "T", with: " ").trimmingCharacters(in: .whitespaces)
    let f = DateFormatter()
    f.locale = Locale(identifier: "en_US_POSIX")
    f.isLenient = false
    f.dateFormat = v.range(of: "^\\d{2}-", options: .regularExpression) != nil ? "yy-M-d H:m" : "yyyy-M-d H:m"
    guard let d = f.date(from: v) else { return nil }
    return Int64(d.timeIntervalSince1970 * 1000.0)
  }

  private func humanize(_ ms: Int64) -> String {
    let day: Int64 = 86400000
    let hour: Int64 = 3600000
    let min: Int64 = 60000
    let d = ms / day
    let h = (ms % day) / hour
    let m = (ms % hour) / min
    if d > 0 { return "\(d) 天" + (h > 0 ? " \(h) 小时" : "") }
    if h > 0 { return "\(h) 小时" + (m > 0 ? " \(m) 分" : "") }
    return "\(max(1, m)) 分钟"
  }

  private func fmtTime(_ ts: Int64) -> String {
    let f = DateFormatter()
    f.locale = Locale(identifier: "zh_CN")
    f.dateFormat = "M月d日 HH:mm"
    return f.string(from: Date(timeIntervalSince1970: Double(ts) / 1000.0))
  }

  private func isSameDay(_ a: Int64, _ b: Int64) -> Bool {
    let ca = Calendar.current
    let da = Date(timeIntervalSince1970: Double(a) / 1000.0)
    let db = Date(timeIntervalSince1970: Double(b) / 1000.0)
    return ca.isDate(da, inSameDayAs: db)
  }

  // MARK: - Feedback UI

  private func bumpCounter() {
    counterLabel.text = "已扫 \(items.count) 件" + (dupCount > 0 ? "（重复 \(dupCount)）" : "")
  }

  /// 黑底上的提示文字色：状态色偏深，在黑底上提亮才够对比度
  private static func onDarkText(_ c: UIColor) -> UIColor {
    if c == cExpired { return UIColor(red: 0xFF / 255.0, green: 0x8A / 255.0, blue: 0x7A / 255.0, alpha: 1) }
    if c == cUrgent { return UIColor(red: 0xFF / 255.0, green: 0xB4 / 255.0, blue: 0x54 / 255.0, alpha: 1) }
    if c == cSoon { return UIColor(red: 0x7A / 255.0, green: 0xB0 / 255.0, blue: 0xFF / 255.0, alpha: 1) }
    if c == cOk { return UIColor(red: 0x6C / 255.0, green: 0xC9 / 255.0, blue: 0x8F / 255.0, alpha: 1) }
    return .white
  }

  private func appendRecent(_ line: String, color: UIColor) {
    recentLines.append((line, color))
    while recentLines.count > 3 { recentLines.removeFirst() }
    for v in recentStack.arrangedSubviews { v.removeFromSuperview() }
    var idx = recentLines.count - 1
    while idx >= 0 {
      let entry = recentLines[idx]
      let label = UILabel()
      label.text = entry.0
      let isNewest = idx == recentLines.count - 1
      label.textColor = isNewest ? Self.onDarkText(entry.1) : UIColor(white: 1, alpha: 0.62)
      label.font = .systemFont(ofSize: isNewest ? 13 : 12)
      recentStack.addArrangedSubview(label)
      idx -= 1
    }
  }

  // MARK: - Finish

  @objc private func handleDone() {
    finish()
  }

  private func finish(message: String? = nil) {
    guard !finished else { return }
    finished = true
    sessionQueue.async { [weak self] in
      if self?.session.isRunning == true { self?.session.stopRunning() }
    }
    let out: String
    if let message = message {
      out = "__ERR__" + message
    } else {
      let payload: [String: Any] = [
        "items": items.map {
          ["raw": $0.raw, "code": $0.code, "tpl": $0.tpl, "exp": $0.exp, "qty": $0.qty, "name": $0.name] as [String: Any]
        }
      ]
      if let d = try? JSONSerialization.data(withJSONObject: payload),
         let s = String(data: d, encoding: .utf8) {
        out = s
      } else {
        out = "{\"items\":[]}"
      }
    }
    let cb = onDone
    if presentingViewController != nil || navigationController != nil || parent != nil {
      dismiss(animated: true) { cb(out) }
    } else {
      cb(out)
    }
  }
}

/// 码下标注卡：白色圆角卡 + 左上彩色状态角标 + 物料名 + 到期时间
private final class CodeLabelView: UIView {
  private let badgeBg = UIView()
  private let badgeLabel = UILabel()
  private let line1 = UILabel()
  private let line2 = UILabel()

  override init(frame: CGRect) {
    super.init(frame: frame)
    backgroundColor = UIColor(white: 1, alpha: 0.95)
    layer.cornerRadius = 10
    layer.borderWidth = 1.5
    layer.borderColor = UIColor.clear.cgColor

    badgeBg.layer.cornerRadius = 8
    badgeLabel.textColor = .white
    badgeLabel.font = .boldSystemFont(ofSize: 9.5)
    addSubview(badgeBg)
    badgeBg.addSubview(badgeLabel)

    line1.textColor = UIColor(white: 0.08, alpha: 1)
    line1.font = .boldSystemFont(ofSize: 10.5)
    addSubview(line1)

    line2.textColor = UIColor(white: 0.42, alpha: 1)
    line2.font = .systemFont(ofSize: 9.5)
    addSubview(line2)
  }

  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  func update(badge: String, color: UIColor, line1 t1: String, line2 t2: String) {
    badgeLabel.text = badge
    badgeBg.backgroundColor = color
    layer.borderColor = color.cgColor
    line1.text = t1
    line2.text = t2
    setNeedsLayout()
  }

  override func sizeThatFits(_ size: CGSize) -> CGSize {
    let badgeSize = badgeLabel.sizeThatFits(CGSize(width: size.width, height: 20))
    let w1 = line1.sizeThatFits(size)
    let w2 = line2.sizeThatFits(size)
    let pad: CGFloat = 8
    let badgeH: CGFloat = 16
    let lineH: CGFloat = 13
    let w = max(badgeSize.width + 12, max(w1.width, w2.width)) + pad * 2
    let h = pad + badgeH + 3 + lineH + 1 + lineH + pad
    return CGSize(width: ceil(w), height: ceil(h))
  }

  override func layoutSubviews() {
    super.layoutSubviews()
    let pad: CGFloat = 8
    let badgeH: CGFloat = 16
    let lineH: CGFloat = 13
    let badgeW = badgeLabel.sizeThatFits(CGSize(width: bounds.width, height: 20)).width + 12
    badgeBg.frame = CGRect(x: pad, y: pad, width: badgeW, height: badgeH)
    badgeLabel.frame = badgeBg.bounds.insetBy(dx: 6, dy: 2)
    line1.frame = CGRect(x: pad, y: pad + badgeH + 3, width: bounds.width - pad * 2, height: lineH)
    line2.frame = CGRect(x: pad, y: pad + badgeH + 3 + lineH + 1, width: bounds.width - pad * 2, height: lineH)
  }
}
