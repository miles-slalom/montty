// ABOUTME: The dashboard window: a web view that shows the snapshot of every tab and hands a click
// ABOUTME: on a row back to the app. It holds no decisions; the snapshot comes from the use cases.

import Cocoa
import WebKit

final class DashboardWindowController: NSObject, NSWindowDelegate, WKNavigationDelegate, WKScriptMessageHandler {
    let window: NSWindow
    private let webView: WKWebView
    private unowned let appDelegate: AppDelegate
    private var pageLoaded = false
    private var lastPushed: DashboardSnapshot?
    private var refreshPending = false
    private var safetyTimer: Timer?

    private static let handlerName = "montty"

    init(appDelegate: AppDelegate, frame: WindowFrame?) {
        self.appDelegate = appDelegate

        let configuration = WKWebViewConfiguration()
        // Nothing the page does is worth keeping, and nothing from an earlier run should reach it.
        configuration.websiteDataStore = .nonPersistent()
        webView = WKWebView(frame: .zero, configuration: configuration)
        webView.underPageBackgroundColor = .windowBackgroundColor

        window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 920, height: 720),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered, defer: false
        )
        super.init()

        window.title = "Dashboard"
        window.isReleasedWhenClosed = false
        window.minSize = NSSize(width: 560, height: 360)
        window.contentView = webView
        window.delegate = self
        place(frame)

        webView.navigationDelegate = self
        configuration.userContentController.add(self, name: Self.handlerName)
        loadPage()
    }

    /// At the frame it stood at, clamped to a display that is attached, or else centered.
    private func place(_ saved: WindowFrame?) {
        guard let saved, !saved.isEmpty else {
            window.center()
            return
        }
        let visible = NSScreen.screens.map(\.visibleFrame)
        window.setFrame(saved.clamped(toVisible: visible).rect, display: false)
    }

    private func loadPage() {
        guard let url = Bundle.main.url(forResource: "index", withExtension: "html", subdirectory: "dashboard"),
              let html = try? String(contentsOf: url, encoding: .utf8) else {
            webView.loadHTMLString(
                "<p style=\"font:13px system-ui\">The dashboard page is missing from this build.</p>", baseURL: nil
            )
            return
        }
        webView.loadHTMLString(html, baseURL: nil)
    }

    // MARK: - Keeping the page current

    /// Pushes the current snapshot, unless the page already shows it. Reading the snapshot inside
    /// the tracking block is what makes any tab, window or panel change call back.
    func refresh(force: Bool = false) {
        guard pageLoaded else { return }
        var snapshot: DashboardSnapshot?
        withObservationTracking {
            snapshot = appDelegate.dashboardSnapshot()
        } onChange: { [weak self] in
            DispatchQueue.main.async { self?.scheduleRefresh() }
        }
        guard let snapshot else { return }
        if !force, let last = lastPushed, last.sameContent(as: snapshot) { return }
        lastPushed = snapshot
        guard let data = try? snapshot.encoded(), let json = String(data: data, encoding: .utf8) else { return }
        // JSON is a JavaScript expression, so it is passed as the argument as it is.
        webView.evaluateJavaScript("montty.update(\(json))")
    }

    /// Changes arrive in bursts (a title, then a directory, then a status), so wait a moment and
    /// push once.
    private func scheduleRefresh() {
        guard !refreshPending else { return }
        refreshPending = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { [weak self] in
            self?.refreshPending = false
            self?.refresh()
        }
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        pageLoaded = true
        refresh(force: true)
        // A branch changing is not an observed change, so look now and then regardless.
        safetyTimer = Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { [weak self] _ in
            self?.refresh()
        }
    }

    // MARK: - Keeping the page where it is

    /// The page loads once and never navigates: a link, a form or a script that tries to take the
    /// window somewhere else is refused. The only other documents are the panel's own frame.
    func webView(
        _ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction,
        decisionHandler: @escaping (WKNavigationActionPolicy) -> Void
    ) {
        let location = navigationAction.request.url?.absoluteString
        let isOwnDocument = location == nil || location == "about:blank" || location == "about:srcdoc"
        decisionHandler(isOwnDocument && navigationAction.navigationType == .other ? .allow : .cancel)
    }

    // MARK: - From the page

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        guard message.frameInfo.isMainFrame,
              let body = message.body as? [String: Any],
              body["type"] as? String == "focus",
              let tabID = (body["tab_id"] as? String).flatMap(UUID.init(uuidString:)) else { return }
        appDelegate.focusTab(id: tabID)
    }

    // MARK: - The window

    func windowWillClose(_ notification: Notification) {
        safetyTimer?.invalidate()
        webView.configuration.userContentController.removeScriptMessageHandler(forName: Self.handlerName)
        appDelegate.dashboardWindowDidClose(frame: WindowFrame(window.frame))
    }

    // MARK: - For the debug server

    #if DEBUG
    /// The page rendered by the web view itself, which unlike a capture of the window does not depend on the
    /// window being on screen and in front.
    func snapshotPNG(completion: @escaping (Data?) -> Void) {
        webView.takeSnapshot(with: nil) { image, _ in
            let png = image
                .flatMap { $0.tiffRepresentation }
                .flatMap { NSBitmapImageRep(data: $0) }
                .flatMap { $0.representation(using: .png, properties: [:]) }
            completion(png)
        }
    }

    /// Runs `script` in the page and reports what it returned, for checking what the page holds.
    func evaluate(_ script: String, completion: @escaping (Any?) -> Void) {
        webView.evaluateJavaScript(script) { result, error in
            completion(error == nil ? result : "error: \(error?.localizedDescription ?? "")")
        }
    }

    /// Clicks row `index` in the page itself, so the click travels the page's own handler, the
    /// message bridge and the app, as a user's would.
    func clickRow(_ index: Int, completion: @escaping (Bool) -> Void) {
        let script = """
            (function () {
              var row = document.querySelectorAll('#tabs tbody tr')[\(index)];
              if (!row) return false;
              row.click();
              return true;
            })()
            """
        webView.evaluateJavaScript(script) { result, _ in completion(result as? Bool == true) }
    }
    #endif
}
