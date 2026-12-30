import UIKit
import WebKit

/// Hosts the mulfet.tech PWA inside a WKWebView. The site keeps its full UI; when the user hits
/// "play", JS calls window.webkit.messageHandlers.mulfet.postMessage({...}) and the extractor
/// takes over silently.
final class MainViewController: UIViewController, WKScriptMessageHandler, WKNavigationDelegate, WKUIDelegate {

    private var webView: WKWebView!

    override func viewDidLoad() {
        super.viewDidLoad()
        navigationController?.setNavigationBarHidden(true, animated: false)
        view.backgroundColor = UIColor(red: 0.035, green: 0.035, blue: 0.043, alpha: 1)

        let config = WKWebViewConfiguration()
        config.allowsInlineMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = []
        let controller = WKUserContentController()
        controller.add(self, name: "mulfet")
        controller.addUserScript(bridgeScript())
        config.userContentController = controller

        webView = WKWebView(frame: view.bounds, configuration: config)
        webView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        webView.navigationDelegate = self
        webView.uiDelegate = self
        webView.scrollView.contentInsetAdjustmentBehavior = .never
        view.addSubview(webView)

        if let url = URL(string: "https://mulfet.tech/") {
            webView.load(URLRequest(url: url))
        }
    }

    /// Injects window.MulfetNative so the same site code that targets Android works on iOS.
    private func bridgeScript() -> WKUserScript {
        let js = """
        (function () {
          window.MulfetNative = {
            isIOS: true,
            play: function (payload) {
              var data = typeof payload === 'string' ? JSON.parse(payload) : payload;
              window.webkit.messageHandlers.mulfet.postMessage(data);
            }
          };
        })();
        """
        return WKUserScript(source: js, injectionTime: .atDocumentStart, forMainFrameOnly: false)
    }

    // MARK: - Site → Native

    func userContentController(_ userContentController: WKUserContentController,
                               didReceive message: WKScriptMessage) {
        guard message.name == "mulfet", let body = message.body as? [String: Any] else { return }
        let request = PlayRequest(
            tmdbId: body["tmdbId"] as? String ?? "",
            type: body["type"] as? String ?? "movie",
            season: body["season"] as? Int ?? 1,
            episode: body["episode"] as? Int ?? 1,
            title: body["title"] as? String ?? "mulfet Tv"
        )
        if request.tmdbId.isEmpty { return }
        let launch = LaunchViewController(request: request)
        launch.modalPresentationStyle = .fullScreen
        present(launch, animated: true)
    }

    // External links → open in Safari, never leave the app's webview.
    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        if let url = navigationAction.request.url,
           url.host != "mulfet.tech",
           navigationAction.navigationType == .linkActivated {
            UIApplication.shared.open(url)
            decisionHandler(.cancel); return
        }
        decisionHandler(.allow)
    }

    // Deny popups (window.open).
    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                 for navigationAction: WKNavigationAction,
                 windowFeatures: WKWindowFeatures) -> WKWebView? {
        return nil
    }
}

struct PlayRequest {
    let tmdbId: String
    let type: String
    let season: Int
    let episode: Int
    let title: String

    var resumeKey: String {
        type == "tv" ? "tv-\(tmdbId)-s\(season)e\(episode)" : "movie-\(tmdbId)"
    }
}
