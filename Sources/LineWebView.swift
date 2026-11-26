import UIKit
import WebKit

private let home = URL(string: "https://web.whatsapp.com/")!
private let mobileFit = Bundle.main.url(forResource: "mobile", withExtension: "js").flatMap { try? String(contentsOf: $0, encoding: .utf8) } ?? ""
private let desktopAgent = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Safari/605.1.15"

/// One line: the official WhatsApp Web page in its own persistent profile.
@MainActor
final class LineWebView: WKWebView, WKNavigationDelegate, WKUIDelegate, WKDownloadDelegate, WKScriptMessageHandler {
    let lineID: UUID
    private weak var store: Store?
    private var titleWatch: NSKeyValueObservation?
    private var retry: Task<Void, Never>?
    private var downloads: [ObjectIdentifier: URL] = [:]

    init(id: UUID, store: Store) {
        lineID = id
        self.store = store
        let config = WKWebViewConfiguration()
        config.websiteDataStore = WKWebsiteDataStore(forIdentifier: id)
        config.allowsInlineMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = []
        config.defaultWebpagePreferences.preferredContentMode = .desktop
        let relay = WeakRelay()
        config.userContentController.add(relay, name: "sb")
        config.userContentController.addUserScript(WKUserScript(source: mobileFit, injectionTime: .atDocumentEnd, forMainFrameOnly: true))
        super.init(frame: .zero, configuration: config)
        customUserAgent = desktopAgent
        relay.target = self
        pageZoom = store.textSize
        scrollView.alwaysBounceHorizontal = false
        scrollView.contentInsetAdjustmentBehavior = .never
        navigationDelegate = self
        uiDelegate = self
        isOpaque = false
        backgroundColor = UIColor(red: 0.063, green: 0.075, blue: 0.086, alpha: 1)
        titleWatch = observe(\.title) { [weak self] web, _ in
            let title = web.title
            Task { @MainActor in self?.titleChanged(title) }
        }
        reloadHome()
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    func reloadHome() {
        retry?.cancel()
        store?.state[lineID] = .loading
        load(URLRequest(url: home))
    }

    func teardown() {
        retry?.cancel()
        titleWatch = nil
        configuration.userContentController.removeScriptMessageHandler(forName: "sb")
        stopLoading()
        navigationDelegate = nil
        uiDelegate = nil
        removeFromSuperview()
    }

    // WhatsApp Web puts the unread chat count in the page title, e.g. "(3) WhatsApp".
    private func titleChanged(_ title: String?) {
        guard let title, title.hasPrefix("(") else { store?.unread[lineID] = 0; return }
        store?.unread[lineID] = Int(title.dropFirst().prefix { $0.isNumber }) ?? 0
    }

    private func failed(_ error: Error) {
        let e = error as NSError
        if e.code == NSURLErrorCancelled || (e.domain == "WebKitErrorDomain" && e.code == 102) { return }
        store?.state[lineID] = .failed
        retry?.cancel()
        retry = Task { [weak self] in
            try? await Task.sleep(for: .seconds(15))
            if !Task.isCancelled { self?.reloadHome() }
        }
    }

    // MARK: navigation

    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction) async -> WKNavigationActionPolicy {
        if action.shouldPerformDownload { return .download }
        if action.navigationType == .linkActivated, action.targetFrame?.isMainFrame ?? true,
           let url = action.request.url, ["http", "https"].contains(url.scheme ?? ""), url.host != home.host {
            await UIApplication.shared.open(url)
            return .cancel
        }
        return .allow
    }

    func webView(_ webView: WKWebView, decidePolicyFor response: WKNavigationResponse) async -> WKNavigationResponsePolicy {
        response.canShowMIMEType ? .allow : .download
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        store?.state[lineID] = .ready
        pageZoom = store?.textSize ?? 1
    }

    // The page script reports whether a chat or the chat list is showing.
    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        guard let body = message.body as? [String: Any], let chat = body["chat"] as? Bool else { return }
        store?.chatOpen[lineID] = chat
    }
    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) { failed(error) }
    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) { failed(error) }
    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) { reloadHome() }

    // MARK: downloads go to the share sheet

    func webView(_ webView: WKWebView, navigationAction: WKNavigationAction, didBecome download: WKDownload) { download.delegate = self }
    func webView(_ webView: WKWebView, navigationResponse: WKNavigationResponse, didBecome download: WKDownload) { download.delegate = self }

    func download(_ download: WKDownload, decideDestinationUsing response: URLResponse, suggestedFilename: String) async -> URL? {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let url = dir.appendingPathComponent(suggestedFilename)
        downloads[ObjectIdentifier(download)] = url
        return url
    }

    func downloadDidFinish(_ download: WKDownload) {
        guard let url = downloads.removeValue(forKey: ObjectIdentifier(download)), let top = topController() else { return }
        let sheet = UIActivityViewController(activityItems: [url], applicationActivities: nil)
        sheet.popoverPresentationController?.sourceView = self
        top.present(sheet, animated: true)
    }

    func download(_ download: WKDownload, didFailWithError error: Error, resumeData: Data?) {
        downloads[ObjectIdentifier(download)] = nil
    }

    // MARK: page UI

    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                 for action: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        if let url = action.request.url, ["http", "https"].contains(url.scheme ?? "") { UIApplication.shared.open(url) }
        return nil
    }

    func webView(_ webView: WKWebView, requestMediaCapturePermissionFor origin: WKSecurityOrigin,
                 initiatedByFrame frame: WKFrameInfo, type: WKMediaCaptureType) async -> WKPermissionDecision {
        origin.host == home.host ? .grant : .deny
    }

    func webView(_ webView: WKWebView, runJavaScriptAlertPanelWithMessage message: String, initiatedByFrame frame: WKFrameInfo) async {
        _ = await ask(message, cancel: false)
    }

    func webView(_ webView: WKWebView, runJavaScriptConfirmPanelWithMessage message: String, initiatedByFrame frame: WKFrameInfo) async -> Bool {
        await ask(message, cancel: true)
    }

    private func ask(_ message: String, cancel: Bool) async -> Bool {
        await withCheckedContinuation { done in
            let alert = UIAlertController(title: nil, message: message, preferredStyle: .alert)
            if cancel { alert.addAction(UIAlertAction(title: "Cancel", style: .cancel) { _ in done.resume(returning: false) }) }
            alert.addAction(UIAlertAction(title: "OK", style: .default) { _ in done.resume(returning: true) })
            guard let top = topController() else { return done.resume(returning: false) }
            top.present(alert, animated: true)
        }
    }

    private func topController() -> UIViewController? {
        let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
        var top = scene?.keyWindow?.rootViewController
        while let next = top?.presentedViewController { top = next }
        return top
    }
}

/// Holds the web view weakly, since the page's message handler is kept strongly by WebKit.
private final class WeakRelay: NSObject, WKScriptMessageHandler {
    weak var target: WKScriptMessageHandler?
    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        target?.userContentController(controller, didReceive: message)
    }
}
