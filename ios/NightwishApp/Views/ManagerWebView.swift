import SwiftUI
import WebKit

/// The full web interface inside the app. Temporary: removed once all pages are native (phase 5).
struct ManagerWebView: View {
    @EnvironmentObject var model: AppModel
    @State private var reloadToken = UUID()

    var body: some View {
        Group {
            if let api = model.api {
                WebView(url: api.baseURL, cookies: api.cookies).id(reloadToken)
            } else {
                Text(L("Not signed in", "Nicht angemeldet"))
            }
        }
        .toolbar { Button { reloadToken = UUID() } label: { Image(systemName: "arrow.clockwise") } }
    }
}

struct WebView: UIViewRepresentable {
    let url: URL
    let cookies: [HTTPCookie]

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default()
        let view = WKWebView(frame: .zero, configuration: config)
        view.allowsBackForwardNavigationGestures = true
        view.isOpaque = false
        view.backgroundColor = UIColor(Brand.background)
        // hand the app's session cookie to the web view, then load the manager
        let store = config.websiteDataStore.httpCookieStore
        let group = DispatchGroup()
        for c in cookies { group.enter(); store.setCookie(c) { group.leave() } }
        group.notify(queue: .main) { view.load(URLRequest(url: url)) }
        return view
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {}
}
