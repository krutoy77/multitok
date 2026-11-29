import WebKit

/// JavaScript, який WebView вбудовує в tiktok.com раніше за скрипти самого сайту.
enum PageScripts {
    @MainActor
    static func scripts(for mode: SiteMode) -> [WKUserScript] {
        var result: [WKUserScript] = []
        if mode != .mobile {
            result.append(WKUserScript(source: pretendDesktop,
                                       injectionTime: .atDocumentStart,
                                       forMainFrameOnly: false))
        }
        if mode == .desktopFit {
            result.append(WKUserScript(source: fitToScreen,
                                       injectionTime: .atDocumentStart,
                                       forMainFrameOnly: true))
        }
        return result
    }

    /// User-Agent уже каже «Mac», але WebView на iPhone видає себе ще двома полями:
    /// navigator.platform = "iPhone" і maxTouchPoints > 0. Підміняємо їх на значення
    /// звичайного Mac, щоб сайт не вирішив, що це телефон, і не почав вимагати застосунок.
    static let pretendDesktop = #"""
    (function () {
      function fake(name, value) {
        try {
          Object.defineProperty(Navigator.prototype, name, {
            get: function () { return value; },
            configurable: true
          });
        } catch (e) {}
      }
      fake('platform', 'MacIntel');
      fake('maxTouchPoints', 0);
    })();
    """#

    /// Комп'ютерна версія розрахована на широке вікно. Ставимо viewport
    /// «width=device-width», щоб сайт розклався під ширину телефона, а не на 980 px.
    static let fitToScreen = #"""
    (function () {
      if (!document.documentElement) return;
      var WANT = 'width=device-width, initial-scale=1';
      function fix() {
        var head = document.head;
        if (!head) return;
        var meta = head.querySelector('meta[name="viewport"]');
        if (!meta) {
          meta = document.createElement('meta');
          meta.setAttribute('name', 'viewport');
          head.insertBefore(meta, head.firstChild);
        }
        if (meta.getAttribute('content') !== WANT) {
          meta.setAttribute('content', WANT);
        }
      }
      // На старті документа <head> ще немає — стежимо, поки сторінка розбирається.
      var early = new MutationObserver(fix);
      early.observe(document.documentElement, { childList: true, subtree: true });
      document.addEventListener('DOMContentLoaded', function () {
        early.disconnect();
        fix();
        // Далі стежимо лише за <head>: сайт може переписати viewport сам.
        if (document.head) {
          new MutationObserver(fix).observe(document.head, {
            childList: true, subtree: true,
            attributes: true, attributeFilter: ['content']
          });
        }
      });
    })();
    """#
}
