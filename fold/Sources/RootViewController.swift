import GameController
import UIKit

/// The game above the fold and its controls below it, when the phone stands half open like a small laptop. In every
/// other position (closed, flat, or held like a book) the game has the whole screen and its own touch controls.
final class RootViewController: UIViewController {
  private let game = GameView()
  private let deck = DeckView()
  private let seamProbe = LayoutProbe()
  private var deckShown = false

  override var prefersStatusBarHidden: Bool { true }
  override var prefersHomeIndicatorAutoHidden: Bool { true }
  override var preferredScreenEdgesDeferringSystemGestures: UIRectEdge { .all }

  override func viewDidLoad() {
    super.viewDidLoad()
    view.backgroundColor = .deckBackground
    seamProbe.isUserInteractionEnabled = false
    seamProbe.onLayout = { [weak self] in self?.arrange() }
    deck.isHidden = true
    view.addSubview(game)
    view.addSubview(deck)
    view.addSubview(seamProbe)

    deck.onChange = { [weak self] state in self?.game.send(state) }
    deck.onTakeOver = { [weak self] in self?.applyDeck() }
    game.onDriving = { [weak self] in self?.deck.driving = $0 }
    for name in [Notification.Name.GCControllerDidConnect, .GCControllerDidDisconnect] {
      NotificationCenter.default.addObserver(self, selector: #selector(controllersChanged), name: name, object: nil)
    }
    controllersChanged()
    game.start()
  }

  override func viewDidLayoutSubviews() {
    super.viewDidLayoutSubviews()
    seamProbe.frame = view.bounds
    seamProbe.setNeedsLayout()
  }

  @objc private func controllersChanged() {
    let pads = GCController.controllers().filter { $0.extendedGamepad != nil }
    #if DEBUG
    NSLog("[FoldDeck] controllers: %@", pads.map { "\($0.vendorName ?? "?") / \($0.productCategory)" }.joined(separator: ", "))
    #endif
    deck.controllerConnected = !pads.isEmpty
    applyDeck()
  }

  /// The deck drives while it shows, unless a real controller does
  private func applyDeck() { game.setDeckActive(deckShown && !deck.controllerConnected) }

  func releaseControls() { deck.releaseAll() }

  private func arrange() {
    // Reserved regions are active only while the fold divides the screen, and are in the probe's coordinates
    let seam = seamProbe.reservedRegions(kind: .division)
      .first { $0.isActive && $0.frame.intersects(seamProbe.bounds) }?.frame
    let split = FoldLayout.split(bounds: view.bounds, seam: seam)
    game.frame = split.game
    if let below = split.deck {
      deck.frame = below
      deck.contentInsets = UIEdgeInsets(top: 0, left: view.safeAreaInsets.left,
                                        bottom: view.safeAreaInsets.bottom, right: view.safeAreaInsets.right)
    }
    let show = split.deck != nil
    guard show != deckShown else { return }
    deckShown = show
    deck.isHidden = !show
    deck.releaseAll()
    applyDeck()
  }
}

/// Reserved region updates arrive in a view's layout pass
private final class LayoutProbe: UIView {
  var onLayout: (() -> Void)?
  override func layoutSubviews() {
    super.layoutSubviews()
    onLayout?()
  }
}

enum FoldLayout {
  /// The game above a fold that runs across the screen, the deck below it. No deck without a fold, with one that runs
  /// top to bottom, or where either part would be too short to use.
  static func split(bounds: CGRect, seam: CGRect?) -> (game: CGRect, deck: CGRect?) {
    guard let seam, seam.width > seam.height,
      seam.minY - bounds.minY >= 200, bounds.maxY - seam.maxY >= 200
    else { return (bounds, nil) }
    let game = CGRect(x: bounds.minX, y: bounds.minY, width: bounds.width, height: seam.minY - bounds.minY)
    let deck = CGRect(x: bounds.minX, y: seam.maxY, width: bounds.width, height: bounds.maxY - seam.maxY)
    return (game, deck)
  }
}
