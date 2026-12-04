import Foundation
import WebKit

final class NativeNetBridge: NSObject, WKScriptMessageHandler {
    weak var webView: WKWebView?

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        guard let dict = message.body as? [String: Any],
              let id = dict["id"] as? String,
              let urlStr = dict["url"] as? String,
              let url = URL(string: urlStr) else {
            return
        }
        let method = (dict["method"] as? String)?.uppercased() ?? "GET"
        var request = URLRequest(url: url, timeoutInterval: 30)
        request.httpMethod = method
        if let headers = dict["headers"] as? [String: String] {
            for (k, v) in headers {
                request.setValue(v, forHTTPHeaderField: k)
            }
        }
        if let body = dict["body"] as? String, method != "GET", method != "HEAD" {
            request.httpBody = body.data(using: .utf8)
        }

        URLSession.shared.dataTask(with: request) { [weak self] data, response, error in
            if let error = error {
                self?.resolve(id: id, ok: false, payload: error.localizedDescription)
                return
            }
            let httpResp = response as? HTTPURLResponse
            let status = httpResp?.statusCode ?? 200
            var respHeaders: [String: String] = [:]
            httpResp?.allHeaderFields.forEach { k, v in
                respHeaders[String(describing: k)] = String(describing: v)
            }
            let payload: [String: Any] = [
                "status": status,
                "statusText": HTTPURLResponse.localizedString(forStatusCode: status),
                "headers": respHeaders,
                "bodyBase64": (data ?? Data()).base64EncodedString()
            ]
            if let jsonData = try? JSONSerialization.data(withJSONObject: payload),
               let jsonStr = String(data: jsonData, encoding: .utf8) {
                self?.resolveRaw(id: id, ok: true, jsonExpr: jsonStr)
            } else {
                self?.resolve(id: id, ok: false, payload: "Serialization error")
            }
        }.resume()
    }

    private func resolve(id: String, ok: Bool, payload: String) {
        if let encoded = try? JSONSerialization.data(withJSONObject: [payload]),
           let arr = String(data: encoded, encoding: .utf8) {
            let inner = String(arr.dropFirst().dropLast())
            resolveRaw(id: id, ok: ok, jsonExpr: inner)
        }
    }

    private func resolveRaw(id: String, ok: Bool, jsonExpr: String) {
        let escapedId = id.replacingOccurrences(of: "\"", with: "\\\"")
        let js = "window.__omniNetResolve(\"\(escapedId)\",\(ok ? "true" : "false"),\(jsonExpr));"
        DispatchQueue.main.async {
            self.webView?.evaluateJavaScript(js, completionHandler: nil)
        }
    }
}
