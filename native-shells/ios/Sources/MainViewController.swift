import UIKit
import WebKit

final class MainViewController: UIViewController, WKNavigationDelegate {
    private let config: AppConfig
    private let ultraDir: URL
    private let ultraWwwDir: URL
    private var webView: WKWebView!
    private var splashView: UIImageView!
    private var statusLabel: UILabel!
    private var netBridge: NativeNetBridge?

    init(config: AppConfig) {
        self.config = config
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        self.ultraDir = appSupport.appendingPathComponent("OmniPackUltra")
        self.ultraWwwDir = self.ultraDir.appendingPathComponent("www")
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override var prefersStatusBarHidden: Bool {
        return config.iosFullscreen
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .white

        let wkConfig = WKWebViewConfiguration()
        wkConfig.allowsInlineMediaPlayback = true
        let schemeHandler = LocalSchemeHandler(config: config, ultraRoot: ultraWwwDir)
        wkConfig.setURLSchemeHandler(schemeHandler, forURLScheme: "omnipack")

        if config.nativeNetHijack {
            let bridge = NativeNetBridge()
            wkConfig.userContentController.add(bridge, name: "omniNativeNet")
            self.netBridge = bridge
        }

        webView = WKWebView(frame: .zero, configuration: wkConfig)
        webView.translatesAutoresizingMaskIntoConstraints = false
        webView.navigationDelegate = self
        if config.iosFullscreen {
            webView.scrollView.contentInsetAdjustmentBehavior = .never
        }
        netBridge?.webView = webView
        view.addSubview(webView)

        if config.iosFullscreen {
            NSLayoutConstraint.activate([
                webView.topAnchor.constraint(equalTo: view.topAnchor),
                webView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
                webView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
                webView.trailingAnchor.constraint(equalTo: view.trailingAnchor)
            ])
        } else {
            let safe = view.safeAreaLayoutGuide
            NSLayoutConstraint.activate([
                webView.topAnchor.constraint(equalTo: safe.topAnchor),
                webView.bottomAnchor.constraint(equalTo: safe.bottomAnchor),
                webView.leadingAnchor.constraint(equalTo: safe.leadingAnchor),
                webView.trailingAnchor.constraint(equalTo: safe.trailingAnchor)
            ])
        }

        splashView = UIImageView(frame: .zero)
        splashView.translatesAutoresizingMaskIntoConstraints = false
        splashView.backgroundColor = .white
        splashView.contentMode = .scaleAspectFit
        splashView.image = UIImage(named: "splash.png")
        view.addSubview(splashView)
        NSLayoutConstraint.activate([
            splashView.topAnchor.constraint(equalTo: view.topAnchor),
            splashView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            splashView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            splashView.trailingAnchor.constraint(equalTo: view.trailingAnchor)
        ])

        statusLabel = UILabel()
        statusLabel.translatesAutoresizingMaskIntoConstraints = false
        statusLabel.textAlignment = .center
        statusLabel.font = .systemFont(ofSize: 13, weight: .medium)
        statusLabel.textColor = .darkGray
        statusLabel.isHidden = true
        view.addSubview(statusLabel)
        NSLayoutConstraint.activate([
            statusLabel.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            statusLabel.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -36)
        ])

        if config.mode.lowercased() == "ultra" && !config.hotUpdateUrl.isEmpty {
            statusLabel.isHidden = false
            UltraUpdater(
                baseURL: config.hotUpdateUrl,
                manifestFile: config.manifestFile,
                ultraDir: ultraDir,
                wwwDir: ultraWwwDir
            ).sync(onProgress: { [weak self] msg in
                DispatchQueue.main.async { self?.statusLabel.text = msg }
            }, completion: { [weak self] in
                self?.statusLabel.isHidden = true
                self?.loadEntry()
            })
        } else {
            loadEntry()
        }

        DispatchQueue.main.asyncAfter(deadline: .now() + 4.0) { [weak self] in
            self?.dismissSplash()
        }
    }

    private func loadEntry() {
        if let url = URL(string: "omnipack://local/index.html") {
            webView.load(URLRequest(url: url))
        }
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        dismissSplash()
    }

    private func dismissSplash() {
        guard !splashView.isHidden else { return }
        UIView.animate(withDuration: 0.25, animations: {
            self.splashView.alpha = 0
        }, completion: { _ in
            self.splashView.isHidden = true
        })
    }
}
