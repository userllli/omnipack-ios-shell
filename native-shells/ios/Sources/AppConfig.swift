import Foundation

struct AppConfig: Codable {
    let platform: String?
    let orientation: String
    let iosFullscreen: Bool
    let nativeNetHijack: Bool
    let mode: String
    let hotUpdateUrl: String
    let manifestFile: String

    static func load() -> AppConfig {
        guard let url = Bundle.main.url(forResource: "app_config", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let decoded = try? JSONDecoder().decode(AppConfig.self, from: data) else {
            return AppConfig(
                platform: "ios",
                orientation: "portrait",
                iosFullscreen: false,
                nativeNetHijack: false,
                mode: "standard",
                hotUpdateUrl: "",
                manifestFile: "ios-manifest.json"
            )
        }
        return decoded
    }
}
