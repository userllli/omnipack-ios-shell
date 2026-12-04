import Foundation
import WebKit

final class LocalSchemeHandler: NSObject, WKURLSchemeHandler {
    private let config: AppConfig
    private let ultraRoot: URL

    private static let hijackScript = """
    <script>(function(){
    if(window.__omniNetInstalled)return;window.__omniNetInstalled=true;
    var cbs={};var seq=0;
    window.__omniNetResolve=function(id,ok,payload){
      var cb=cbs[id];if(!cb)return;delete cbs[id];
      if(ok)cb.resolve(payload);else cb.reject(new Error(payload||'Native network error'));
    };
    function isExternal(u){try{var p=new URL(u,location.href);return p.protocol==='http:'||p.protocol==='https:';}catch(e){return false;}}
    function nativeReq(url,opts){
      return new Promise(function(resolve,reject){
        var id='r'+(++seq);cbs[id]={resolve:resolve,reject:reject};
        var hdrs={};
        if(opts&&opts.headers){
          if(opts.headers instanceof Headers){opts.headers.forEach(function(v,k){hdrs[k]=v;});}
          else if(typeof opts.headers==='object'){hdrs=opts.headers;}
        }
        var body=(opts&&opts.body!=null)?String(opts.body):null;
        window.webkit.messageHandlers.omniNativeNet.postMessage({
          id:id,url:new URL(url,location.href).href,method:(opts&&opts.method)||'GET',headers:hdrs,body:body
        });
      });
    }
    var origFetch=window.fetch;
    window.fetch=function(input,init){
      var url=typeof input==='string'?input:(input&&input.url)||'';
      if(!isExternal(url))return origFetch.apply(this,arguments);
      return nativeReq(url,init||{}).then(function(res){
        var bin=atob(res.bodyBase64||'');var arr=new Uint8Array(bin.length);
        for(var i=0;i<bin.length;i++)arr[i]=bin.charCodeAt(i);
        return new Response(arr,{status:res.status||200,statusText:res.statusText||'',headers:res.headers||{}});
      });
    };
    })();</script>
    """

    init(config: AppConfig, ultraRoot: URL) {
        self.config = config
        self.ultraRoot = ultraRoot
        super.init()
    }

    func webView(_ webView: WKWebView, start urlSchemeTask: WKURLSchemeTask) {
        guard let url = urlSchemeTask.request.url else {
            urlSchemeTask.didFailWithError(NSError(domain: "OmniPack", code: 400))
            return
        }
        var rel = url.path
        while rel.hasPrefix("/") { rel.removeFirst() }
        if rel.isEmpty { rel = "index.html" }
        if rel.contains("..") {
            sendText(urlSchemeTask, url: url, code: 403, text: "Forbidden")
            return
        }

        var data = loadFile(relPath: rel)
        if data == nil && !rel.contains(".") {
            data = loadFile(relPath: "index.html")
            rel = "index.html"
        }
        guard var fileData = data else {
            sendText(urlSchemeTask, url: url, code: 404, text: "Not Found")
            return
        }

        let mime = guessMime(rel)
        if config.nativeNetHijack && mime == "text/html",
           var html = String(data: fileData, encoding: .utf8) {
            if let range = html.range(of: "<head>", options: .caseInsensitive) {
                html.insert(contentsOf: Self.hijackScript, at: range.upperBound)
            } else {
                html = Self.hijackScript + html
            }
            if let patched = html.data(using: .utf8) {
                fileData = patched
            }
        }

        let isTextMime = mime.hasPrefix("text/") || mime == "application/javascript" || mime == "application/json" || mime == "image/svg+xml"
        let contentType = isTextMime ? "\(mime); charset=utf-8" : mime
        let response = HTTPURLResponse(
            url: url,
            statusCode: 200,
            httpVersion: "HTTP/1.1",
            headerFields: [
                "Content-Type": contentType,
                "Content-Length": "\(fileData.count)",
                "Access-Control-Allow-Origin": "*"
            ]
        )!
        urlSchemeTask.didReceive(response)
        urlSchemeTask.didReceive(fileData)
        urlSchemeTask.didFinish()
    }

    func webView(_ webView: WKWebView, stop urlSchemeTask: WKURLSchemeTask) {}

    private func loadFile(relPath: String) -> Data? {
        if config.mode.lowercased() == "ultra" {
            let candidate = ultraRoot.appendingPathComponent(relPath).standardizedFileURL
            if candidate.path.hasPrefix(ultraRoot.standardizedFileURL.path),
               let data = try? Data(contentsOf: candidate) {
                return data
            }
        }
        if let bundleWww = Bundle.main.resourceURL?.appendingPathComponent("www") {
            let candidate = bundleWww.appendingPathComponent(relPath).standardizedFileURL
            if candidate.path.hasPrefix(bundleWww.standardizedFileURL.path),
               let data = try? Data(contentsOf: candidate) {
                return data
            }
        }
        return nil
    }

    private func sendText(_ task: WKURLSchemeTask, url: URL, code: Int, text: String) {
        let data = Data(text.utf8)
        let resp = HTTPURLResponse(url: url, statusCode: code, httpVersion: "HTTP/1.1", headerFields: ["Content-Type": "text/plain"])!
        task.didReceive(resp)
        task.didReceive(data)
        task.didFinish()
    }

    private func guessMime(_ path: String) -> String {
        let lower = path.lowercased()
        if lower.hasSuffix(".html") || lower.hasSuffix(".htm") { return "text/html" }
        if lower.hasSuffix(".js") || lower.hasSuffix(".mjs") { return "application/javascript" }
        if lower.hasSuffix(".css") { return "text/css" }
        if lower.hasSuffix(".json") { return "application/json" }
        if lower.hasSuffix(".png") { return "image/png" }
        if lower.hasSuffix(".jpg") || lower.hasSuffix(".jpeg") { return "image/jpeg" }
        if lower.hasSuffix(".gif") { return "image/gif" }
        if lower.hasSuffix(".svg") { return "image/svg+xml" }
        if lower.hasSuffix(".webp") { return "image/webp" }
        if lower.hasSuffix(".woff2") { return "font/woff2" }
        if lower.hasSuffix(".woff") { return "font/woff" }
        if lower.hasSuffix(".ttf") { return "font/ttf" }
        if lower.hasSuffix(".mp3") { return "audio/mpeg" }
        if lower.hasSuffix(".mp4") { return "video/mp4" }
        if lower.hasSuffix(".wasm") { return "application/wasm" }
        return "application/octet-stream"
    }
}
