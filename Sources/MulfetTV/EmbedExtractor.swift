import Foundation
import WebKit

/// Loads an embed page in a hidden WKWebView, blocks ads/popups, auto-clicks play, and watches
/// network requests for a direct video URL (.m3u8 / .mp4). The first match is handed back and
/// the WebView is destroyed.
///
///   let extractor = EmbedExtractor()
///   extractor.extract(embedUrl: url, onFound: openPlayer, onFailed: tryNext)
///
/// On iOS the real network interception uses a custom URLSchemeHandler, so the embed URL is
/// rewritten from "https://…" to "mulfet-sniff-https://…" before loading. Every subresource then
/// routes through our handler, where we can log its URL (and refuse ad hosts) before forwarding
/// it to URLSession unchanged. This is the Apple-sanctioned equivalent of Android's
/// shouldInterceptRequest.
final class EmbedExtractor: NSObject {

    struct Stream {
        let url: URL
        let referer: String
        let userAgent: String
        let subtitles: [Subtitle]
    }

    struct Subtitle {
        let url: URL
        let language: String
        let label: String
    }

    private static let blockedHosts: Set<String> = [
        "doubleclick.net", "googlesyndication.com", "googletagservices.com",
        "google-analytics.com", "googletagmanager.com",
        "popads.net", "popcash.net", "poptm.com", "propellerads.com", "propellerpush.com",
        "adsterra.com", "exosrv.com", "exoclick.com", "juicyads.com", "hilltopads.net",
        "mgid.com", "taboola.com", "outbrain.com", "revcontent.com",
        "monetag.com", "clickadu.com", "trafficstars.com", "zedo.com",
        "histats.com", "quantserve.com", "scorecardresearch.com",
        "onclickalgo.com", "yllix.com", "disablerightclick.com",
    ]

    private static let videoExts: Set<String> = ["m3u8", "mp4", "mpd", "ts"]
    private static let subtitleExts: Set<String> = ["vtt", "srt"]
    private static let userAgent =
        "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 " +
        "(KHTML, like Gecko) Chrome/125.0 Safari/537.36"

    private var webView: WKWebView?
    private var onFound: ((Stream) -> Void)?
    private var onFailed: (() -> Void)?
    private var subtitles: [Subtitle] = []
    private var completed = false
    private var startURL: URL?

    func extract(embedUrl: String,
                 referer: String? = nil,
                 onFound: @escaping (Stream) -> Void,
                 onFailed: @escaping () -> Void) {
        self.onFound = onFound
        self.onFailed = onFailed
        self.completed = false

        guard let url = URL(string: embedUrl) else { onFailed(); return }
        self.startURL = url

        let config = WKWebViewConfiguration()
        config.allowsInlineMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = []

        let controller = WKUserContentController()
        controller.add(Weak(self), name: "mulfetSniff")
        controller.addUserScript(WKUserScript(source: Self.adKillerJS,
                                              injectionTime: .atDocumentStart,
                                              forMainFrameOnly: false))
        controller.addUserScript(WKUserScript(source: Self.autoPlayJS,
                                              injectionTime: .atDocumentEnd,
                                              forMainFrameOnly: false))
        config.userContentController = controller

        // Custom scheme routes every subresource through SniffSchemeHandler.
        config.setURLSchemeHandler(SniffSchemeHandler(owner: self), forURLScheme: "mulfet-sniff-https")
        config.setURLSchemeHandler(SniffSchemeHandler(owner: self), forURLScheme: "mulfet-sniff-http")

        // 1×1 off-screen view — the user never sees it.
        let wv = WKWebView(frame: CGRect(x: -2, y: -2, width: 1, height: 1), configuration: config)
        wv.customUserAgent = Self.userAgent
        wv.isHidden = true
        wv.navigationDelegate = NavDelegate(owner: self)
        wv.uiDelegate = UIDelegate.shared
        self.webView = wv

        if let host = UIApplication.shared.keyWindow {
            host.addSubview(wv)
        }

        let sniffedURL = Self.toSniffScheme(url)
        var req = URLRequest(url: sniffedURL)
        if let referer = referer { req.setValue(referer, forHTTPHeaderField: "Referer") }
        wv.load(req)

        DispatchQueue.main.asyncAfter(deadline: .now() + 15) { [weak self] in
            self?.timeout()
        }
    }

    func destroy() {
        DispatchQueue.main.async {
            self.webView?.stopLoading()
            self.webView?.loadHTMLString("", baseURL: nil)
            self.webView?.removeFromSuperview()
            self.webView?.configuration.userContentController.removeAllUserScripts()
            self.webView = nil
        }
    }

    // MARK: - Helpers

    static func toSniffScheme(_ url: URL) -> URL {
        var comps = URLComponents(url: url, resolvingAgainstBaseURL: false)!
        comps.scheme = url.scheme == "http" ? "mulfet-sniff-http" : "mulfet-sniff-https"
        return comps.url!
    }

    static func fromSniffScheme(_ url: URL) -> URL {
        var comps = URLComponents(url: url, resolvingAgainstBaseURL: false)!
        comps.scheme = url.scheme == "mulfet-sniff-http" ? "http" : "https"
        return comps.url!
    }

    fileprivate func inspect(_ realURL: URL, referer: String?) -> Bool {
        let host = realURL.host?.lowercased() ?? ""
        if Self.blockedHosts.contains(where: { host == $0 || host.hasSuffix(".\($0)") }) {
            return true   // drop
        }

        let ext = realURL.pathExtension.lowercased()
        if Self.subtitleExts.contains(ext) {
            subtitles.append(Subtitle(url: realURL, language: guessLang(realURL), label: ext.uppercased()))
        }
        if Self.videoExts.contains(ext), !completed {
            completed = true
            let ref = referer ?? startURL?.absoluteString ?? ""
            let stream = Stream(url: realURL, referer: ref, userAgent: Self.userAgent, subtitles: subtitles)
            DispatchQueue.main.async { [weak self] in
                self?.onFound?(stream)
                self?.destroy()
            }
        }
        return false
    }

    fileprivate func timeout() {
        guard !completed else { return }
        completed = true
        let fail = onFailed
        destroy()
        DispatchQueue.main.async { fail?() }
    }

    private func guessLang(_ url: URL) -> String {
        let s = url.absoluteString.lowercased()
        if s.contains("arabic") || s.contains("/ar") || s.contains("-ar") { return "ar" }
        if s.contains("english") || s.contains("/en") || s.contains("-en") { return "en" }
        return "und"
    }

    @objc fileprivate func onSubtitleReported(url: String, lang: String, label: String) {
        guard let u = URL(string: url) else { return }
        subtitles.append(Subtitle(url: u, language: lang, label: label))
    }
}

// MARK: - Nav delegate (bridge class → keep WebView ARC alive)

private final class NavDelegate: NSObject, WKNavigationDelegate {
    weak var owner: EmbedExtractor?
    init(owner: EmbedExtractor) { self.owner = owner }

    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        // Keep the main frame on the embed host, block top-level jumps (popup/redirect ads).
        if navigationAction.targetFrame?.isMainFrame == true,
           let dest = navigationAction.request.url,
           let start = owner?.webView?.url,
           dest.host != start.host,
           EmbedExtractor.fromSniffScheme(dest).host != EmbedExtractor.fromSniffScheme(start).host {
            decisionHandler(.cancel); return
        }
        decisionHandler(.allow)
    }
}

private final class UIDelegate: NSObject, WKUIDelegate {
    static let shared = UIDelegate()
    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                 for navigationAction: WKNavigationAction,
                 windowFeatures: WKWindowFeatures) -> WKWebView? {
        return nil   // deny window.open
    }
}

// MARK: - Script bridge to pick up <track> subtitle elements the page attaches

private final class Weak: NSObject, WKScriptMessageHandler {
    weak var owner: EmbedExtractor?
    init(_ owner: EmbedExtractor) { self.owner = owner }
    func userContentController(_ userContentController: WKUserContentController,
                               didReceive message: WKScriptMessage) {
        guard let dict = message.body as? [String: String],
              let u = dict["url"], let lang = dict["lang"] else { return }
        owner?.onSubtitleReported(url: u, lang: lang, label: dict["label"] ?? lang.uppercased())
    }
}

// MARK: - Custom URL scheme handler: the real network interception point

private final class SniffSchemeHandler: NSObject, WKURLSchemeHandler {
    weak var owner: EmbedExtractor?
    private var tasks: [ObjectIdentifier: URLSessionDataTask] = [:]
    private let session = URLSession(configuration: .ephemeral)

    init(owner: EmbedExtractor) { self.owner = owner }

    func webView(_ webView: WKWebView, start urlSchemeTask: WKURLSchemeTask) {
        let sniffedURL = urlSchemeTask.request.url!
        let realURL = EmbedExtractor.fromSniffScheme(sniffedURL)
        let referer = urlSchemeTask.request.value(forHTTPHeaderField: "Referer")

        // Give the extractor a chance to log / block the request before we forward it.
        if owner?.inspect(realURL, referer: referer) == true {
            urlSchemeTask.didReceive(HTTPURLResponse(url: realURL, statusCode: 204, httpVersion: "HTTP/1.1",
                                                     headerFields: nil)!)
            urlSchemeTask.didFinish()
            return
        }

        var upstream = URLRequest(url: realURL)
        upstream.httpMethod = urlSchemeTask.request.httpMethod
        upstream.httpBody = urlSchemeTask.request.httpBody
        for (k, v) in urlSchemeTask.request.allHTTPHeaderFields ?? [:] {
            upstream.setValue(v, forHTTPHeaderField: k)
        }
        upstream.setValue(EmbedExtractor.userAgentString, forHTTPHeaderField: "User-Agent")

        let task = session.dataTask(with: upstream) { [weak self] data, response, _ in
            guard let self = self else { return }
            // Rewrite the response URL back to the sniff scheme so the WKWebView stays consistent.
            if let http = response as? HTTPURLResponse {
                let fakeURL = EmbedExtractor.toSniffScheme(http.url ?? realURL)
                let fake = HTTPURLResponse(url: fakeURL, statusCode: http.statusCode,
                                           httpVersion: "HTTP/1.1",
                                           headerFields: http.allHeaderFields as? [String: String]) ?? http
                urlSchemeTask.didReceive(fake)
            } else if let r = response {
                urlSchemeTask.didReceive(r)
            }
            if let data = data { urlSchemeTask.didReceive(data) }
            urlSchemeTask.didFinish()
            self.tasks.removeValue(forKey: ObjectIdentifier(urlSchemeTask))
        }
        tasks[ObjectIdentifier(urlSchemeTask)] = task
        task.resume()
    }

    func webView(_ webView: WKWebView, stop urlSchemeTask: WKURLSchemeTask) {
        tasks.removeValue(forKey: ObjectIdentifier(urlSchemeTask))?.cancel()
    }
}

// MARK: - Injected JavaScript (same intent as Android: kill ads + autoplay)

extension EmbedExtractor {
    static var userAgentString: String { userAgent }

    static let adKillerJS = """
    (function () {
      try {
        var noop = function () { return null; };
        try { Object.defineProperty(window, 'open', { value: noop, writable: false, configurable: false }); } catch (e) {}
        window.onbeforeunload = null;
        window.addEventListener('beforeunload', function (e) { e.stopImmediatePropagation(); }, true);

        var prune = function () {
          document.querySelectorAll('div, iframe, a').forEach(function (el) {
            var s = getComputedStyle(el);
            var r = el.getBoundingClientRect();
            if ((s.position === 'fixed' || s.position === 'absolute') &&
                parseInt(s.zIndex || '0', 10) > 500 &&
                r.width * r.height > 50000 &&
                !el.querySelector('video')) {
              try { el.remove(); } catch (e) {}
            }
          });
          document.querySelectorAll('[id*="ad-" i], [class*="ad-" i], [id*="popup" i], [class*="popup" i], [id*="overlay" i]').forEach(function (el) {
            if (!el.querySelector('video')) { try { el.remove(); } catch (e) {} }
          });
        };
        prune(); setInterval(prune, 500);

        var seen = new Set();
        var scanTracks = function () {
          document.querySelectorAll('track').forEach(function (t) {
            var u = t.src; if (!u || seen.has(u)) return;
            seen.add(u);
            try { window.webkit.messageHandlers.mulfetSniff.postMessage({ url: u, lang: t.srclang || 'und', label: t.label || t.srclang || 'Sub' }); } catch (e) {}
          });
        };
        scanTracks(); setInterval(scanTracks, 1000);
      } catch (e) {}
    })();
    """

    static let autoPlayJS = """
    (function () {
      var tries = 20, i = 0;
      var t = setInterval(function () {
        i++;
        var candidates = Array.prototype.slice.call(document.querySelectorAll('button, .play, .btn-play, [class*="play" i], [aria-label*="play" i]'));
        var vid = document.querySelector('video'); if (vid) candidates.push(vid);
        candidates.forEach(function (el) {
          var r = el.getBoundingClientRect();
          if (r.width > 20 && r.height > 20) { try { el.click(); } catch (e) {} try { el.play && el.play(); } catch (e) {} }
        });
        document.querySelectorAll('video').forEach(function (v) { try { v.muted = true; v.play(); } catch (e) {} });
        if (i >= tries) clearInterval(t);
      }, 500);
    })();
    """
}

// MARK: - keyWindow helper for iOS 13+

private extension UIApplication {
    var keyWindow: UIWindow? {
        connectedScenes
            .compactMap { ($0 as? UIWindowScene)?.windows.first(where: { $0.isKeyWindow }) }
            .first
    }
}
