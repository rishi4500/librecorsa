import UIKit
import WebKit

/// librecorsa.org itself in a web view. The app carries, copies and serves none of the site's files.
final class GameView: UIView, WKNavigationDelegate, WKUIDelegate, WKScriptMessageHandler, WKDownloadDelegate {
  private static let host = "librecorsa.org"
  private static let start = URL(string: "https://librecorsa.org/play")!

  var onDriving: ((Bool) -> Void)?
  private let web: WKWebView
  private var deckActive = false
  private var pending: DeckState?
  private var sending = false
  private var downloads: [ObjectIdentifier: URL] = [:]
  private let failure = UIButton(configuration: .filled())

  init() {
    let config = WKWebViewConfiguration()
    config.limitsNavigationsToAppBoundDomains = true
    config.allowsInlineMediaPlayback = true
    config.mediaTypesRequiringUserActionForPlayback = []
    config.applicationNameForUserAgent = "FoldDeck/1.0"
    if let url = Bundle.main.url(forResource: "deck-pad", withExtension: "js"),
      let source = try? String(contentsOf: url, encoding: .utf8) {
      config.userContentController.addUserScript(
        WKUserScript(source: source, injectionTime: .atDocumentStart, forMainFrameOnly: true))
    }
    web = WKWebView(frame: .zero, configuration: config)
    super.init(frame: .zero)
    config.userContentController.add(WeakHandler(self), name: "foldDeck")
    web.navigationDelegate = self
    web.uiDelegate = self
    web.isOpaque = false
    web.backgroundColor = .deckBackground
    web.scrollView.backgroundColor = .deckBackground
    web.scrollView.bounces = false
    web.scrollView.contentInsetAdjustmentBehavior = .never
    #if DEBUG
    web.isInspectable = true
    #endif
    addSubview(web)

    failure.configuration?.title = "Can't reach librecorsa.org. Try again"
    failure.isHidden = true
    failure.addAction(UIAction { [weak self] _ in self?.start() }, for: .touchUpInside)
    addSubview(failure)
  }

  required init?(coder: NSCoder) { fatalError("not used") }

  override func layoutSubviews() {
    super.layoutSubviews()
    web.frame = bounds
    failure.sizeToFit()
    failure.center = CGPoint(x: bounds.midX, y: bounds.midY)
  }

  func start() {
    failure.isHidden = true
    web.load(URLRequest(url: Self.start))
  }

  // MARK: The deck

  func setDeckActive(_ on: Bool) {
    // (also sent again to a page that just loaded, so no early return when unchanged)
    deckActive = on
    pending = nil
    web.evaluateJavaScript("window.__foldDeck?.setActive(\(on))", completionHandler: nil)
  }

  /// One call in flight at a time: a touch moving faster than the page answers sends its newest place, not a queue
  func send(_ state: DeckState) {
    guard deckActive else { return }
    pending = state
    flush()
  }

  private func flush() {
    guard !sending, let state = pending else { return }
    pending = nil
    sending = true
    web.evaluateJavaScript("window.__foldDeck?.set(\(state.steer),\(state.buttons))") { [weak self] _, _ in
      self?.sending = false
      self?.flush()
    }
  }

  func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
    guard message.frameInfo.isMainFrame, message.frameInfo.securityOrigin.host == Self.host,
      let body = message.body as? [String: Any]
    else { return }
    if body["ready"] != nil {
      // A page loaded afresh knows nothing of the deck yet
      onDriving?(false)
      setDeckActive(deckActive)
    }
    if let driving = body["driving"] as? Bool { onDriving?(driving) }
  }

  // MARK: Navigation: the game stays here, every other site opens in the browser

  func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
               decisionHandler: @escaping @MainActor (WKNavigationActionPolicy) -> Void) {
    guard let url = action.request.url else { return decisionHandler(.cancel) }
    if action.shouldPerformDownload { return decisionHandler(.download) }
    let ours = url.host == Self.host || ["about", "blob", "data"].contains(url.scheme ?? "")
    if ours || action.targetFrame?.isMainFrame == false { return decisionHandler(.allow) }
    UIApplication.shared.open(url)
    decisionHandler(.cancel)
  }

  func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
               for action: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
    if let url = action.request.url, ["http", "https", "mailto"].contains(url.scheme ?? "") {
      UIApplication.shared.open(url)
    }
    return nil
  }

  func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
    let code = (error as NSError).code
    // Cancelled, or handed to a download or the browser: not a failure to reach the site
    if code != NSURLErrorCancelled, code != 102 { failure.isHidden = false }
  }

  /// The system ended the page (memory pressure): start the game again
  func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
    sending = false
    pending = nil
    onDriving?(false)
    start()
  }

  // MARK: Permissions

  func webView(_ webView: WKWebView, requestDeviceOrientationAndMotionPermissionFor origin: WKSecurityOrigin,
               initiatedByFrame frame: WKFrameInfo,
               decisionHandler: @escaping @MainActor (WKPermissionDecision) -> Void) {
    decisionHandler(origin.host == Self.host ? .grant : .deny)
  }

  func webView(_ webView: WKWebView, requestMediaCapturePermissionFor origin: WKSecurityOrigin,
               initiatedByFrame frame: WKFrameInfo, type: WKMediaCaptureType,
               decisionHandler: @escaping @MainActor (WKPermissionDecision) -> Void) {
    decisionHandler(.deny)
  }

  // MARK: alert() and confirm()

  func webView(_ webView: WKWebView, runJavaScriptAlertPanelWithMessage message: String,
               initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping @MainActor () -> Void) {
    let alert = UIAlertController(title: nil, message: message, preferredStyle: .alert)
    alert.addAction(UIAlertAction(title: "OK", style: .default) { _ in completionHandler() })
    guard let top = presenter else { return completionHandler() }
    top.present(alert, animated: true)
  }

  func webView(_ webView: WKWebView, runJavaScriptConfirmPanelWithMessage message: String,
               initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping @MainActor (Bool) -> Void) {
    let alert = UIAlertController(title: nil, message: message, preferredStyle: .alert)
    alert.addAction(UIAlertAction(title: "Cancel", style: .cancel) { _ in completionHandler(false) })
    alert.addAction(UIAlertAction(title: "OK", style: .default) { _ in completionHandler(true) })
    guard let top = presenter else { return completionHandler(false) }
    top.present(alert, animated: true)
  }

  private var presenter: UIViewController? {
    var top = window?.rootViewController
    while let next = top?.presentedViewController { top = next }
    return top
  }

  // MARK: Downloads (an exported setup, livery or replay), offered through the share sheet

  func webView(_ webView: WKWebView, navigationAction: WKNavigationAction, didBecome download: WKDownload) {
    download.delegate = self
  }

  func download(_ download: WKDownload, decideDestinationUsing response: URLResponse, suggestedFilename: String,
                completionHandler: @escaping @MainActor (URL?) -> Void) {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    let file = dir.appendingPathComponent((suggestedFilename as NSString).lastPathComponent)
    downloads[ObjectIdentifier(download)] = file
    completionHandler(file)
  }

  func downloadDidFinish(_ download: WKDownload) {
    guard let file = downloads.removeValue(forKey: ObjectIdentifier(download)) else { return }
    let sheet = UIActivityViewController(activityItems: [file], applicationActivities: nil)
    sheet.popoverPresentationController?.sourceView = self
    sheet.popoverPresentationController?.sourceRect = CGRect(x: bounds.midX, y: bounds.midY, width: 0, height: 0)
    presenter?.present(sheet, animated: true)
  }

  func download(_ download: WKDownload, didFailWithError error: Error, resumeData: Data?) {
    downloads[ObjectIdentifier(download)] = nil
  }
}

/// The content controller keeps its handlers alive; this one lets the view go
private final class WeakHandler: NSObject, WKScriptMessageHandler {
  private weak var target: WKScriptMessageHandler?
  init(_ target: WKScriptMessageHandler) { self.target = target }
  func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
    target?.userContentController(controller, didReceive: message)
  }
}
