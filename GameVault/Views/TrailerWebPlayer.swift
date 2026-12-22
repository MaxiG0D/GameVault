import SwiftUI
import WebKit

/// YouTube's own player in a web view. YouTube allows nothing drawn on top of it, so every control of ours sits outside.
@MainActor
final class TrailerWebPlayer: NSObject {
    enum Event: Equatable {
        case ready
        case playing
        /// The owner only allows the video on YouTube, or it is gone.
        case unavailable(videoID: String)
        case offline
    }

    /// Keeps the web view from holding on to the player.
    private final class Relay: NSObject, WKScriptMessageHandler {
        weak var player: TrailerWebPlayer?

        func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
            guard let body = message.body as? String else { return }
            player?.receive(body)
        }
    }

    let webView: WKWebView
    var onEvent: (Event) -> Void = { _ in }

    private let relay = Relay()
    private var timeout: Task<Void, Never>?

    override init() {
        let configuration = WKWebViewConfiguration()
        configuration.mediaTypesRequiringUserActionForPlayback = []
        configuration.preferences.isElementFullscreenEnabled = true
        #if os(iOS)
        configuration.allowsInlineMediaPlayback = true
        #endif
        configuration.userContentController.add(relay, name: "trailer")
        webView = WKWebView(frame: .zero, configuration: configuration)
        super.init()
        relay.player = self
        webView.navigationDelegate = self
        webView.uiDelegate = self
        webView.underPageBackgroundColor = .black
        #if os(iOS)
        webView.isOpaque = false
        webView.backgroundColor = .black
        webView.scrollView.isScrollEnabled = false
        webView.scrollView.contentInsetAdjustmentBehavior = .never
        #endif
    }

    func load(_ trailer: GameTrailer) {
        // YouTube refuses to play for an app that doesn't say who it is, and asks for the bundle id as the web address.
        let origin = "https://\((Bundle.main.bundleIdentifier ?? "com.maxgariepy.gamevault").lowercased())"
        webView.loadHTMLString(Self.page(videoID: trailer.id, origin: origin), baseURL: URL(string: origin))
        timeout?.cancel()
        timeout = Task { [weak self] in
            try? await Task.sleep(for: .seconds(15))
            guard !Task.isCancelled else { return }
            self?.onEvent(.offline)
        }
    }

    func play() { webView.evaluateJavaScript("player.playVideo()") }

    func change(to trailer: GameTrailer) {
        webView.evaluateJavaScript("current='\(trailer.id)';player.loadVideoById(current)")
    }

    /// Silences the video at once, then drops the page so nothing keeps running.
    func stop() {
        timeout?.cancel()
        onEvent = { _ in }
        webView.pauseAllMediaPlayback()
        webView.stopLoading()
        webView.configuration.userContentController.removeAllScriptMessageHandlers()
        webView.loadHTMLString("<body style='background:#000'>", baseURL: nil)
    }

    private func receive(_ message: String) {
        let parts = message.split(separator: " ").map(String.init)
        switch parts.first {
        case "ready":
            timeout?.cancel()
            onEvent(.ready)
        case "playing":
            onEvent(.playing)
        case "error":
            timeout?.cancel()
            // 100 is removed or private, 101 and 150 are blocked outside YouTube.
            if parts.count == 3, ["100", "101", "150"].contains(parts[1]) {
                onEvent(.unavailable(videoID: parts[2]))
            } else {
                onEvent(.offline)
            }
        case "offline":
            timeout?.cancel()
            onEvent(.offline)
        default:
            break
        }
    }

    private static func page(videoID: String, origin: String) -> String {
        """
        <!doctype html>
        <meta name="viewport" content="width=device-width,initial-scale=1,viewport-fit=cover">
        <meta name="referrer" content="strict-origin-when-cross-origin">
        <style>html,body{margin:0;height:100%;background:#000;overflow:hidden}iframe{display:block;width:100%;height:100%;border:0}</style>
        <div id="p"></div>
        <script>
        let player, current='\(videoID)';
        const say=m=>webkit.messageHandlers.trailer.postMessage(m);
        function onYouTubeIframeAPIReady(){player=new YT.Player('p',{width:'100%',height:'100%',videoId:current,
        playerVars:{playsinline:1,rel:0,origin:'\(origin)'},events:{
        onReady:()=>say('ready'),
        onError:e=>say('error '+e.data+' '+current),
        onStateChange:e=>{if(e.data===1)say('playing')}}})}
        </script>
        <script src="https://www.youtube.com/iframe_api" onerror="say('offline')"></script>
        """
    }
}

extension TrailerWebPlayer: WKNavigationDelegate, WKUIDelegate {
    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction) async -> WKNavigationActionPolicy {
        // Links in the player open in the browser or the YouTube app, never in place of the video.
        guard action.navigationType == .linkActivated, let url = action.request.url else { return .allow }
        open(url)
        return .cancel
    }

    func webView(
        _ webView: WKWebView,
        createWebViewWith configuration: WKWebViewConfiguration,
        for action: WKNavigationAction,
        windowFeatures: WKWindowFeatures
    ) -> WKWebView? {
        if let url = action.request.url { open(url) }
        return nil
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        onEvent(.offline)
    }

    private func open(_ url: URL) {
        guard url.scheme == "https" else { return }
        #if os(macOS)
        NSWorkspace.shared.open(url)
        #else
        UIApplication.shared.open(url)
        #endif
    }
}

#if os(macOS)
struct TrailerWebView: NSViewRepresentable {
    let player: TrailerWebPlayer

    func makeNSView(context: Context) -> WKWebView { player.webView }
    func updateNSView(_ view: WKWebView, context: Context) {}
}
#else
struct TrailerWebView: UIViewRepresentable {
    let player: TrailerWebPlayer

    func makeUIView(context: Context) -> WKWebView { player.webView }
    func updateUIView(_ view: WKWebView, context: Context) {}
}
#endif
