import Foundation
import WebKit

enum UA {
    static let mobile = "Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1"
    static let desktop = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Safari/605.1.15"
}

/// Тримає «живими» кілька останніх відкритих акаунтів, щоб при перемиканні
/// не губилося місце в стрічці. Старіші вивантажуються, щоб економити пам'ять.
@MainActor
final class WebViewPool {
    static let shared = WebViewPool()

    private var views: [UUID: WKWebView] = [:]
    private var order: [UUID] = []
    private let maxAlive = 3
    private let blocker: NavigationBlocker

    private init() {
        blocker = NavigationBlocker()
    }

    func webView(for account: Account) -> WKWebView {
        if let existing = views[account.id] {
            touch(account.id)
            return existing
        }

        let config = WKWebViewConfiguration()
        // Головне: окреме сховище для кожного акаунта.
        config.websiteDataStore = WKWebsiteDataStore(forIdentifier: account.id)
        config.allowsInlineMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = []
        // .desktop = сторінка шириною 980 px, зменшена під екран. Для «під екран» лишаємо
        // .mobile: тоді WebView слухається viewport, який ставить PageScripts.fitToScreen.
        config.defaultWebpagePreferences.preferredContentMode = account.mode == .desktopFull ? .desktop : .mobile
        for script in PageScripts.scripts(for: account.mode) {
            config.userContentController.addUserScript(script)
        }

        let webView = WKWebView(frame: .zero, configuration: config)
        webView.customUserAgent = account.mode == .mobile ? UA.mobile : UA.desktop
        webView.navigationDelegate = blocker
        webView.uiDelegate = blocker
        webView.scrollView.contentInsetAdjustmentBehavior = .never
        webView.load(URLRequest(url: URL(string: "https://www.tiktok.com/")!))

        views[account.id] = webView
        touch(account.id)
        trim()
        return webView
    }

    func drop(_ id: UUID) {
        if let v = views[id] {
            v.stopLoading()
            v.removeFromSuperview()
        }
        views[id] = nil
        order.removeAll { $0 == id }
    }

    private func touch(_ id: UUID) {
        order.removeAll { $0 == id }
        order.append(id)
    }

    private func trim() {
        while order.count > maxAlive {
            drop(order[0])
        }
    }
}

/// Не дає сайту відкривати застосунок TikTok і відкриває «нові вікна» в тому ж екрані.
@MainActor
final class NavigationBlocker: NSObject, WKNavigationDelegate, WKUIDelegate {
    private let allowedSchemes: Set<String> = ["http", "https", "about", "blob", "data"]
    /// Сторінки, куди TikTok відправляє «скачати застосунок».
    private let blockedHosts: Set<String> = ["apps.apple.com", "itunes.apple.com"]

    func webView(_ webView: WKWebView,
                 decidePolicyFor navigationAction: WKNavigationAction) async -> WKNavigationActionPolicy {
        guard let url = navigationAction.request.url,
              let scheme = url.scheme?.lowercased() else {
            return .cancel
        }
        // snssdk1233://, tiktok://, intent://, itms-apps:// і т.д. — спроби відкрити застосунок.
        if !allowedSchemes.contains(scheme) {
            return .cancel
        }
        // App Store і посилання-«трампліни» AppsFlyer (*.onelink.me), що ведуть туди ж.
        if let host = url.host?.lowercased(),
           blockedHosts.contains(host) || host.hasSuffix("onelink.me") {
            return .cancel
        }
        // allow + 2 = «дозволити, але не відкривати universal link в іншому застосунку».
        return WKNavigationActionPolicy(rawValue: WKNavigationActionPolicy.allow.rawValue + 2) ?? .allow
    }

    func webView(_ webView: WKWebView,
                 createWebViewWith configuration: WKWebViewConfiguration,
                 for navigationAction: WKNavigationAction,
                 windowFeatures: WKWindowFeatures) -> WKWebView? {
        if navigationAction.targetFrame == nil {
            webView.load(navigationAction.request)
        }
        return nil
    }
}
