import UIKit

extension UIColor {
  static let deckBackground = UIColor(red: 0x08 / 255, green: 0x09 / 255, blue: 0x0D / 255, alpha: 1)
  static let deckPanel = UIColor(red: 0.105, green: 0.115, blue: 0.15, alpha: 1)
  static let deckText = UIColor(white: 0.93, alpha: 1)
  static let deckThrottle = UIColor(red: 0.35, green: 0.85, blue: 0.45, alpha: 1)
  static let deckBrake = UIColor(red: 0.95, green: 0.3, blue: 0.3, alpha: 1)
  static let deckSteer = UIColor(red: 0.35, green: 0.7, blue: 1, alpha: 1)
}

/// Standard-mapping gamepad buttons. While driving, each does what the game's default controller layout gives it
/// (GT_STYLE_BUTTONS, src/lib/input/bindings.ts).
enum PadButton: Int {
  case a = 0, b, x, y, lb, rb, lt, rt, view, menu, ls, rs, up, down, left, right
  static let count = 17
}

struct DeckState: Equatable {
  var steer = 0.0
  var buttons = [Double](repeating: 0, count: PadButton.count)
}

/// The controls below the fold: steering under the left thumb, pedals under the right, gears above each. In the menus
/// the same space is a direction pad with Select and Back.
final class DeckView: UIView {
  var onChange: ((DeckState) -> Void)?
  var contentInsets: UIEdgeInsets = .zero { didSet { setNeedsLayout() } }
  var driving = false { didSet { if driving != oldValue { refreshMode() } } }
  var controllerConnected = false { didSet { refreshMode() } }

  private var state = DeckState()
  private let steer = SteerPad()
  private let brake = PedalPad(title: "Brake", color: .deckBrake)
  private let throttle = PedalPad(title: "Throttle", color: .deckThrottle)
  private var topRow: [DeckButton] = []
  private var middle: [DeckButton] = []
  private var gearDown: DeckButton!
  private var gearUp: DeckButton!
  private var arrows: [PadButton: DeckButton] = [:]
  private var select: DeckButton!
  private var back: DeckButton!
  /// The game's menus turn their pages and tabs with these, and name them so
  private var pages: [DeckButton] = []
  /// The player wants the deck although a controller is connected
  var onTakeOver: (() -> Void)?
  private let note = UIButton(configuration: .gray())

  private var driveControls: [UIView] { [steer, brake, throttle, gearDown, gearUp] + topRow + middle }
  private var menuControls: [UIView] { Array(arrows.values) + [select, back] + pages }

  init() {
    super.init(frame: .zero)
    backgroundColor = .deckBackground
    isMultipleTouchEnabled = true

    topRow = [
      button("Pause", "pause.fill", .menu),
      button("Camera", "video.fill", .rb),
      button("Lights", "headlight.high.beam.fill", .ls),
      button("HUD", "gauge.with.dots.needle.67percent", .lb),
      // Restart throws the lap away, so it takes a hold
      button("Hold to restart", "arrow.counterclockwise", .view, hold: 0.6),
    ]
    middle = [button("Aero", nil, .y), button("Boost", nil, .rs)]
    gearDown = button("Gear down", "minus", .x, haptic: true)
    gearUp = button("Gear up", "plus", .a, haptic: true)
    for (key, name, symbol) in [(PadButton.up, "Up", "chevron.up"), (.down, "Down", "chevron.down"),
                                (.left, "Left", "chevron.left"), (.right, "Right", "chevron.right")] {
      arrows[key] = button(name, symbol, key)
    }
    select = button("Select", nil, .a)
    back = button("Back", nil, .b)
    pages = [button("LB", nil, .lb), button("RB", nil, .rb)]

    steer.onChange = { [weak self] v in self?.update { $0.steer = v } }
    brake.onChange = { [weak self] v in self?.update { $0.buttons[PadButton.lt.rawValue] = v } }
    throttle.onChange = { [weak self] v in self?.update { $0.buttons[PadButton.rt.rawValue] = v } }

    note.configuration?.title = "Using your controller"
    note.configuration?.subtitle = "Tap to use the on-screen controls"
    note.configuration?.titleAlignment = .center
    note.configuration?.baseForegroundColor = .deckText
    note.addAction(UIAction { [weak self] _ in
      self?.controllerConnected = false
      self?.onTakeOver?()
    }, for: .touchUpInside)
    (driveControls + menuControls + [note]).forEach(addSubview)
    refreshMode()
  }

  required init?(coder: NSCoder) { fatalError("not used") }

  private func button(_ title: String, _ symbol: String?, _ key: PadButton, hold: TimeInterval = 0,
                      haptic: Bool = false) -> DeckButton {
    let b = DeckButton(title: title, symbol: symbol, hold: hold, haptic: haptic)
    b.onPress = { [weak self] down in self?.update { $0.buttons[key.rawValue] = down ? 1 : 0 } }
    return b
  }

  private func update(_ change: (inout DeckState) -> Void) {
    let before = state
    change(&state)
    if state != before { onChange?(state) }
  }

  /// Every control let go: a fold, a pause or a call must not leave the throttle down
  func releaseAll() {
    for case let control as Releasable in driveControls + menuControls { control.letGo() }
    state = DeckState()
    onChange?(state)
  }

  private func refreshMode() {
    releaseAll()
    driveControls.forEach { $0.isHidden = !driving || controllerConnected }
    menuControls.forEach { $0.isHidden = driving || controllerConnected }
    note.isHidden = !controllerConnected
  }

  override func layoutSubviews() {
    super.layoutSubviews()
    let area = bounds.inset(by: contentInsets).insetBy(dx: 14, dy: 10)
    guard area.width > 0, area.height > 0 else { return }
    note.frame = CGRect(x: area.midX - 170, y: area.midY - 50, width: 340, height: 100)
    let gap: CGFloat = 10

    // Driving
    let rowH: CGFloat = 46
    let w = (area.width - gap * CGFloat(topRow.count - 1)) / CGFloat(topRow.count)
    for (i, b) in topRow.enumerated() {
      b.frame = CGRect(x: area.minX + CGFloat(i) * (w + gap), y: area.minY, width: w, height: rowH)
    }
    let gearH = min(76, area.height * 0.2)
    let gearY = area.minY + rowH + gap
    let side = area.width * 0.32
    gearDown.frame = CGRect(x: area.minX, y: gearY, width: side, height: gearH)
    gearUp.frame = CGRect(x: area.maxX - side, y: gearY, width: side, height: gearH)
    let midW = (area.width - side * 2 - gap * 3) / 2
    for (i, b) in middle.enumerated() {
      b.frame = CGRect(x: gearDown.frame.maxX + gap + CGFloat(i) * (midW + gap), y: gearY, width: midW, height: gearH)
    }
    let padY = gearY + gearH + gap
    let padH = area.maxY - padY
    let steerW = area.width * 0.54
    steer.frame = CGRect(x: area.minX, y: padY, width: steerW, height: padH)
    let pedalW = (area.width - steerW - gap * 2) / 2
    brake.frame = CGRect(x: steer.frame.maxX + gap, y: padY, width: pedalW, height: padH)
    throttle.frame = CGRect(x: brake.frame.maxX + gap, y: padY, width: pedalW, height: padH)

    // Menus
    let cell = min(area.height / 3, area.width * 0.16)
    let c = CGPoint(x: area.minX + cell * 1.5 + 8, y: area.midY)
    for (key, dx, dy) in [(PadButton.up, 0.0, -1.0), (.down, 0, 1), (.left, -1, 0), (.right, 1, 0)] {
      arrows[key]?.frame = CGRect(x: c.x + (dx - 0.5) * cell, y: c.y + (dy - 0.5) * cell, width: cell, height: cell)
        .insetBy(dx: 4, dy: 4)
    }
    let bigW = area.width * 0.36
    let bigH = min(110, (area.height - gap * 2) / 3)
    let bigY = area.midY - (bigH * 3 + gap * 2) / 2
    let halfW = (bigW - gap) / 2
    for (i, b) in pages.enumerated() {
      b.frame = CGRect(x: area.maxX - bigW + CGFloat(i) * (halfW + gap), y: bigY, width: halfW, height: bigH)
    }
    select.frame = CGRect(x: area.maxX - bigW, y: bigY + bigH + gap, width: bigW, height: bigH)
    back.frame = CGRect(x: area.maxX - bigW, y: bigY + (bigH + gap) * 2, width: bigW, height: bigH)
  }
}

@MainActor private protocol Releasable { func letGo() }

// MARK: - Controls

private class DeckControl: UIView {
  fileprivate var finger: UITouch?

  init(label: String) {
    super.init(frame: .zero)
    backgroundColor = .deckPanel
    layer.cornerRadius = 16
    layer.cornerCurve = .continuous
    clipsToBounds = true
    isAccessibilityElement = true
    accessibilityLabel = label
  }

  required init?(coder: NSCoder) { fatalError("not used") }

  func began(at p: CGPoint) {}
  func moved(to p: CGPoint) {}
  func ended() {}

  override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
    guard finger == nil, let t = touches.first else { return }
    finger = t
    began(at: t.location(in: self))
  }

  override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
    guard let finger, touches.contains(finger) else { return }
    moved(to: finger.location(in: self))
  }

  override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
    guard let finger, touches.contains(finger) else { return }
    self.finger = nil
    ended()
  }

  override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) { touchesEnded(touches, with: event) }
}

/// Steering from wherever the thumb lands: slide to turn, let go to straighten
private final class SteerPad: DeckControl, Releasable {
  var onChange: ((Double) -> Void)?
  private let knob = UIView()
  private let track = UIView()
  private var origin: CGFloat = 0
  private var value = 0.0

  init() {
    super.init(label: "Steering")
    accessibilityTraits = .adjustable
    track.backgroundColor = UIColor(white: 1, alpha: 0.1)
    track.layer.cornerRadius = 3
    knob.backgroundColor = .deckSteer
    [track, knob].forEach { $0.isUserInteractionEnabled = false; addSubview($0) }
  }

  required init?(coder: NSCoder) { fatalError("not used") }

  /// Thumb travel from straight to full lock
  private var travel: CGFloat { max(60, bounds.width * 0.32) }

  override func began(at p: CGPoint) { origin = p.x; set(0) }
  override func moved(to p: CGPoint) { set(Double(min(1, max(-1, (p.x - origin) / travel)))) }
  override func ended() { set(0) }
  func letGo() { finger = nil; set(0) }

  private func set(_ v: Double) {
    value = v
    accessibilityValue = "\(Int(v * 100))%"
    setNeedsLayout()
    onChange?(v)
  }

  override func layoutSubviews() {
    super.layoutSubviews()
    let size: CGFloat = 64
    track.frame = CGRect(x: 24, y: bounds.midY - 3, width: max(0, bounds.width - 48), height: 6)
    knob.bounds = CGRect(x: 0, y: 0, width: size, height: size)
    knob.layer.cornerRadius = size / 2
    knob.center = CGPoint(x: bounds.midX + CGFloat(value) * (bounds.width / 2 - size / 2 - 10), y: bounds.midY)
  }
}

/// A pedal by height: the top third is fully down, sliding towards the bottom eases it off
private final class PedalPad: DeckControl, Releasable {
  var onChange: ((Double) -> Void)?
  private let fill = UIView()
  private let label = UILabel()
  private var value = 0.0

  init(title: String, color: UIColor) {
    super.init(label: title)
    fill.backgroundColor = color.withAlphaComponent(0.75)
    label.text = title
    label.textColor = .deckText
    label.font = .systemFont(ofSize: 15, weight: .semibold)
    label.textAlignment = .center
    [fill, label].forEach { $0.isUserInteractionEnabled = false; addSubview($0) }
  }

  required init?(coder: NSCoder) { fatalError("not used") }

  override func began(at p: CGPoint) { moved(to: p) }
  override func moved(to p: CGPoint) {
    let up = 1 - p.y / max(1, bounds.height)
    set(Double(min(1, max(0.05, (up - 0.05) / 0.6))))
  }
  override func ended() { set(0) }
  func letGo() { finger = nil; set(0) }

  private func set(_ v: Double) {
    value = v
    accessibilityValue = "\(Int(v * 100))%"
    setNeedsLayout()
    onChange?(v)
  }

  override func layoutSubviews() {
    super.layoutSubviews()
    let h = bounds.height * CGFloat(value)
    fill.frame = CGRect(x: 0, y: bounds.height - h, width: bounds.width, height: h)
    label.frame = CGRect(x: 4, y: bounds.height - 34, width: bounds.width - 8, height: 24)
  }
}

private final class DeckButton: DeckControl, Releasable {
  var onPress: ((Bool) -> Void)?
  private let stack = UIStackView()
  private let hold: TimeInterval
  private let impact: UIImpactFeedbackGenerator?
  private var timer: Timer?

  init(title: String, symbol: String?, hold: TimeInterval, haptic: Bool) {
    self.hold = hold
    impact = haptic ? UIImpactFeedbackGenerator(style: .rigid) : nil
    super.init(label: title)
    accessibilityTraits = .button
    if let symbol {
      let image = UIImageView(image: UIImage(systemName: symbol))
      image.tintColor = .deckText
      image.contentMode = .scaleAspectFit
      image.preferredSymbolConfiguration = .init(pointSize: haptic ? 24 : 17, weight: .semibold)
      stack.addArrangedSubview(image)
    }
    if symbol == nil || hold > 0 {
      let label = UILabel()
      label.text = hold > 0 ? "Hold" : title
      label.textColor = .deckText
      label.font = .systemFont(ofSize: 16, weight: .semibold)
      stack.addArrangedSubview(label)
    }
    stack.spacing = 6
    stack.alignment = .center
    stack.isUserInteractionEnabled = false
    addSubview(stack)
  }

  required init?(coder: NSCoder) { fatalError("not used") }

  override func began(at p: CGPoint) {
    alpha = 0.55
    guard hold > 0 else {
      impact?.impactOccurred()
      onPress?(true)
      return
    }
    timer = Timer.scheduledTimer(withTimeInterval: hold, repeats: false) { [weak self] _ in self?.onPress?(true) }
  }

  override func ended() { letGo() }

  func letGo() {
    finger = nil
    timer?.invalidate()
    timer = nil
    alpha = 1
    onPress?(false)
  }

  override func layoutSubviews() {
    super.layoutSubviews()
    let size = stack.systemLayoutSizeFitting(UIView.layoutFittingCompressedSize)
    stack.frame = CGRect(x: bounds.midX - size.width / 2, y: bounds.midY - size.height / 2,
                         width: size.width, height: size.height)
  }
}
