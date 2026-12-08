import UIKit
import WebKit

private let whatsappFit = Bundle.main.url(forResource: "mobile", withExtension: "js").flatMap { try? String(contentsOf: $0, encoding: .utf8) } ?? ""
private let desktopAgent = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Safari/605.1.15"
private let phoneAgent = "Mozilla/5.0 (iPhone; CPU iPhone OS 18_5 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.5 Mobile/15E148 Safari/604.1"

// A page announces a new message through the browser's notification call. iOS gives a page inside an app no such call,
// so this stands in for it and hands each announcement to the app, which raises a real iOS alert.
private let alertBridge = """
(() => {
  const send = (title, options) => window.webkit?.messageHandlers?.sb?.postMessage({ notify: { title: String(title || ''), body: String(options?.body || '') } });
  class Note {
    constructor(title, options) { send(title, options); setTimeout(() => this.onshow?.(new Event('show')), 0); }
    close() {}
    addEventListener() {}
    removeEventListener() {}
    static requestPermission(done) { done?.('granted'); return Promise.resolve('granted'); }
  }
  Note.permission = 'granted';
  window.Notification = Note;
  const ask = navigator.permissions?.query?.bind(navigator.permissions);
  if (ask) navigator.permissions.query = what => what?.name === 'notifications'
    ? Promise.resolve({ state: 'granted', onchange: null, addEventListener() {}, removeEventListener() {} }) : ask(what);
})();
"""

// Puts text into the page's message box, wherever the service keeps it. Returns false when there is no box.
private let insertScript = """
const active = document.activeElement;
const typing = active && (active.isContentEditable || /TEXTAREA|INPUT/.test(active.tagName)) ? active : null;
const box = document.querySelector('footer [contenteditable="true"]') || typing
  || document.querySelector('[contenteditable="true"][role="textbox"]') || document.querySelector('textarea');
if (!box) return false;
box.focus();
if (box.isContentEditable) return document.execCommand('insertText', false, text);
const setter = Object.getOwnPropertyDescriptor(Object.getPrototypeOf(box), 'value').set;
setter.call(box, box.value + text);
box.dispatchEvent(new Event('input', { bubbles: true }));
return true;
"""

/// One channel: a service's own web page in its own sealed profile.
@MainActor
final class ChannelWebView: WKWebView, WKNavigationDelegate, WKUIDelegate, WKDownloadDelegate, WKScriptMessageHandler {
    let channel: Channel
    private weak var store: Store?
    private let home: URL
    private var titleWatch: NSKeyValueObservation?
    private var retry: Task<Void, Never>?
    private var downloads: [ObjectIdentifier: URL] = [:]
    /// When the page last finished loading or linking. Unread counts that rise right after that are old news, not new messages.
    var settled = Date()
    private var count = 0
    /// True while a keep-awake loop is running in this page, so a second one is never started beside it.
    private var awake = false
    /// True once the channel has been removed. Nothing may keep its page running after that.
    private var gone = false

    /// Files a channel hands over are kept here until they have been shared.
    private static let downloadFolder = FileManager.default.temporaryDirectory.appendingPathComponent("downloads")
    /// Deletes every file left over from earlier downloads.
    static func clearDownloads() { try? FileManager.default.removeItem(at: downloadFolder) }

    init(channel: Channel, store: Store, rules: WKContentRuleList?) {
        self.channel = channel
        self.store = store
        home = channel.home
        let whatsapp = channel.service == .whatsapp, desktop = channel.service.desktop
        let config = WKWebViewConfiguration()
        config.websiteDataStore = channel.burner ? .nonPersistent() : WKWebsiteDataStore(forIdentifier: channel.id)
        config.allowsInlineMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = []
        config.preferences.isElementFullscreenEnabled = true
        config.defaultWebpagePreferences.preferredContentMode = desktop ? .desktop : .mobile
        let relay = WeakRelay()
        config.userContentController.add(relay, name: "sb")
        config.userContentController.addUserScript(WKUserScript(source: alertBridge, injectionTime: .atDocumentStart, forMainFrameOnly: true))
        if whatsapp {
            // WhatsApp follows the page's language for its date order and spelling, so it is given the phone's own.
            let own = (try? JSONSerialization.data(withJSONObject: Locale.preferredLanguages)).flatMap { String(data: $0, encoding: .utf8) } ?? "[]"
            let language = "(() => { const l = \(own); if (!l.length) return; for (const [k, v] of [['language', l[0]], ['languages', l]]) Object.defineProperty(Navigator.prototype, k, { get: () => v, configurable: true }); })();"
            config.userContentController.addUserScript(WKUserScript(source: language, injectionTime: .atDocumentStart, forMainFrameOnly: true))
            config.userContentController.addUserScript(WKUserScript(source: whatsappFit, injectionTime: .atDocumentEnd, forMainFrameOnly: true))
        } else {
            if let rules { config.userContentController.add(rules) }
            // Other pages built for a computer screen report how wide they run, so the app can scale them to fit.
            let wide = "(() => { let w = 0; setInterval(() => { const s = document.documentElement.scrollWidth; if (s > innerWidth + 8 && s > w) window.webkit.messageHandlers.sb.postMessage({ wide: w = s }); }, 1000); })();"
            if desktop { config.userContentController.addUserScript(WKUserScript(source: wide, injectionTime: .atDocumentEnd, forMainFrameOnly: true)) }
        }
        super.init(frame: .zero, configuration: config)
        relay.target = self
        customUserAgent = desktop ? desktopAgent : phoneAgent
        allowsBackForwardNavigationGestures = !whatsapp
        // Holding a message opens WhatsApp's own menu, so the iOS link preview stays out of the way.
        if whatsapp { scrollView.bounces = false; allowsLinkPreview = false; removeKeyboardBar() }
        scrollView.alwaysBounceHorizontal = false
        navigationDelegate = self
        uiDelegate = self
        isOpaque = false
        backgroundColor = UIColor(red: 0.02, green: 0.03, blue: 0.05, alpha: 1)
        titleWatch = observe(\.title) { [weak self] web, _ in
            let title = web.title ?? ""
            Task { @MainActor in self?.titleChanged(title) }
        }
        reloadHome()
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    func reloadHome() {
        retry?.cancel()
        store?.state[channel.id] = .loading
        load(URLRequest(url: home))
    }

    func teardown() {
        gone = true
        retry?.cancel()
        titleWatch = nil
        configuration.userContentController.removeScriptMessageHandler(forName: "sb")
        stopLoading()
        navigationDelegate = nil
        uiDelegate = nil
        removeFromSuperview()
    }

    /// Linked: the page stays locked to the screen, with no stray scroll or zoom. Pairing page: scaled down so its whole width shows.
    func fit(linked: Bool, wide: Double) {
        scrollView.isScrollEnabled = !linked
        scrollView.pinchGestureRecognizer?.isEnabled = !linked
        let width = bounds.width > 0 ? bounds.width : UIScreen.main.bounds.width
        pageZoom = linked || wide <= width ? 1 : width / wide
        if linked { scrollView.setZoomScale(1, animated: false); scrollView.setContentOffset(.zero, animated: false) }
    }

    // MARK: tools the app runs inside the page

    func run(_ js: String, _ arguments: [String: Any] = [:]) async -> Any? {
        try? await callAsyncJavaScript(js, arguments: arguments, contentWorld: .page)
    }

    func cloak(_ on: Bool) { evaluateJavaScript("window.__sbCloak && window.__sbCloak(\(on))") }

    func insert(_ text: String) async -> Bool {
        (try? await callAsyncJavaScript(insertScript, arguments: ["text": text], contentWorld: .page)) as? Bool ?? false
    }

    /// The selected text. With orLast, falls back to the last message received in the open chat.
    func selection(orLast: Bool = false) async -> String {
        let last = orLast ? " || (window.__sbLastIn ? window.__sbLastIn() : '')" : ""
        let text = try? await evaluateJavaScript("String(window.getSelection())" + last) as? String
        return (text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    func report() async -> String {
        let text = try? await evaluateJavaScript("window.__sbReport ? window.__sbReport() : 'This page has no report.'") as? String
        return text ?? "The page did not answer."
    }

    func openChat(_ name: String) async {
        _ = try? await callAsyncJavaScript("return window.__sbOpen ? window.__sbOpen(name) : false", arguments: ["name": name], contentWorld: .page)
    }

    func closeChat() { evaluateJavaScript("window.__sbBack && window.__sbBack()") }

    /// WhatsApp only: opens a chat with any number, saved or not.
    func newChat(phone: String, text: String) {
        var parts = URLComponents(string: "https://web.whatsapp.com/send")!
        parts.queryItems = [URLQueryItem(name: "phone", value: phone.filter(\.isNumber)), URLQueryItem(name: "text", value: text)]
        if let url = parts.url { load(URLRequest(url: url)) }
    }

    // Most services put the unread count in the page title, like "(3) WhatsApp".
    private func titleChanged(_ title: String) {
        let now = title.firstIndex(of: "(").flatMap { Int(title[title.index(after: $0)...].prefix { $0.isNumber }) } ?? 0
        let rose = now > count && Date().timeIntervalSince(settled) > 20
        count = now
        store?.counted(channel.id, now, rose: rose)
    }

    /// Keeps this page running while the app is in the background: iOS lets a page run for as long as a call into it stays open.
    func stayAwake(while wanted: @escaping @MainActor () -> Bool) {
        // One loop for each page. Leaving and coming back within one wait would otherwise stack a new loop on the old one.
        guard !awake, !gone else { return }
        awake = true
        Task {
            // A removed channel stops here, so its page is let go and its profile can be erased.
            while !gone, wanted() {
                let began = Date()
                _ = try? await callAsyncJavaScript("await new Promise(done => setTimeout(done, 20000))", arguments: [:], contentWorld: .defaultClient)
                if Date().timeIntervalSince(began) < 2 { try? await Task.sleep(for: .seconds(5)) }
            }
            awake = false
        }
    }

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        if let body = message.body as? [String: Any] { store?.received(channel.id, body) }
    }

    private func inside(_ url: URL?) -> Bool {
        if channel.service == .web { return true }
        guard let host = url?.host?.lowercased() else { return false }
        return channel.service.info.hosts.contains { host == $0 || host.hasSuffix("." + $0) }
    }

    private func failed(_ error: Error) {
        let e = error as NSError
        if e.code == NSURLErrorCancelled || (e.domain == "WebKitErrorDomain" && e.code == 102) { return }
        store?.state[channel.id] = .failed
        retry?.cancel()
        retry = Task { [weak self] in
            try? await Task.sleep(for: .seconds(15))
            if !Task.isCancelled { self?.reloadHome() }
        }
    }

    // MARK: navigation

    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction) async -> WKNavigationActionPolicy {
        if action.shouldPerformDownload { return .download }
        guard let url = action.request.url, let scheme = url.scheme?.lowercased() else { return .allow }
        guard scheme == "http" || scheme == "https" else {
            // A tapped phone number or mail address opens in its own app.
            if action.navigationType == .linkActivated, ["tel", "mailto", "sms", "facetime", "maps"].contains(scheme) { _ = await UIApplication.shared.open(url) }
            return ["about", "blob", "data"].contains(scheme) ? .allow : .cancel
        }
        // A tapped link that leaves the service goes through the link check, not into this page.
        if action.navigationType == .linkActivated, action.targetFrame?.isMainFrame ?? true, !inside(url) {
            store?.external(url)
            return .cancel
        }
        return .allow
    }

    func webView(_ webView: WKWebView, decidePolicyFor response: WKNavigationResponse) async -> WKNavigationResponsePolicy {
        response.canShowMIMEType ? .allow : .download
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) { store?.state[channel.id] = .ready; settled = Date() }
    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) { failed(error) }
    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) { failed(error) }
    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) { reloadHome() }

    // MARK: downloads go to the share sheet

    func webView(_ webView: WKWebView, navigationAction: WKNavigationAction, didBecome download: WKDownload) { download.delegate = self }
    func webView(_ webView: WKWebView, navigationResponse: WKNavigationResponse, didBecome download: WKDownload) { download.delegate = self }

    func download(_ download: WKDownload, decideDestinationUsing response: URLResponse, suggestedFilename: String) async -> URL? {
        let dir = ChannelWebView.downloadFolder.appendingPathComponent(UUID().uuidString)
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
        // A failed download leaves a partial file behind. Remove it with its folder.
        if let url = downloads.removeValue(forKey: ObjectIdentifier(download)) { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
    }

    // MARK: page prompts

    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                 for action: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        guard let url = action.request.url, ["http", "https"].contains(url.scheme ?? "") else { return nil }
        if inside(url) { load(action.request) } else { store?.external(url) }
        return nil
    }

    // The service's own pages may use the microphone and camera without asking each time. iOS still asks once for the app.
    func webView(_ webView: WKWebView, requestMediaCapturePermissionFor origin: WKSecurityOrigin, initiatedByFrame frame: WKFrameInfo,
                 type: WKMediaCaptureType, decisionHandler: @escaping (WKPermissionDecision) -> Void) {
        decisionHandler(channel.service == .web ? .prompt : inside(URL(string: "https://" + origin.host)) ? .grant : .deny)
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

/// Stands in for the web page's keyboard bar (two arrows and a tick), which only costs room in a chat.
private final class NoKeyboardBar: NSObject {
    @objc var inputAccessoryView: UIView? { nil }
}

extension WKWebView {
    /// Swaps the page's input view for a copy of its class that has no bar above the keyboard. Does nothing if iOS changes the view's name.
    func removeKeyboardBar() {
        guard let content = scrollView.subviews.first(where: { String(describing: type(of: $0)).hasPrefix("WKContent") }),
              let base: AnyClass = object_getClass(content) else { return }
        let name = "\(base)_NoKeyboardBar"
        var made: AnyClass? = NSClassFromString(name)
        if made == nil, let pair: AnyClass = objc_allocateClassPair(base, name, 0),
           let method = class_getInstanceMethod(NoKeyboardBar.self, #selector(getter: NoKeyboardBar.inputAccessoryView)) {
            class_addMethod(pair, #selector(getter: UIResponder.inputAccessoryView), method_getImplementation(method), method_getTypeEncoding(method))
            objc_registerClassPair(pair)
            made = pair
        }
        if let made { object_setClass(content, made) }
    }
}

/// Holds the web view weakly, since the page's message handler is kept strongly by WebKit.
private final class WeakRelay: NSObject, WKScriptMessageHandler {
    weak var target: WKScriptMessageHandler?
    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        target?.userContentController(controller, didReceive: message)
    }
}
