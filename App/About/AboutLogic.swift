import Foundation

/// The app's version and build as the bundle states them.
struct AppVersion: Equatable, Sendable {
    let version: String
    let build: String

    init(version: String, build: String) {
        self.version = version
        self.build = build
    }

    init(bundle: Bundle = .main) {
        version = bundle.infoDictionary?["CFBundleShortVersionString"] as? String ?? ""
        build = bundle.infoDictionary?["CFBundleVersion"] as? String ?? ""
    }

    /// "Version 1.3 (2026121401)".
    var text: String { String(localized: "Version \(version) (\(build))") }
}

/// The feedback email: the support address, a fixed subject and a body that starts blank and ends with the
/// app version, build and iOS version, so replies can match a report to a build.
enum FeedbackMail {
    static let address = "support@redmesastudios.com"
    static let subject = "Every Earthquake feedback"

    static func body(app: AppVersion, systemVersion: String) -> String {
        ["", "", "", "Every Earthquake \(app.version) (\(app.build))", "iOS \(systemVersion)"].joined(separator: "\r\n")
    }

    /// `mailto:` with the subject and body percent-encoded (RFC 6068).
    static func url(app: AppVersion, systemVersion: String) -> URL {
        let query = "subject=\(encode(subject))&body=\(encode(body(app: app, systemVersion: systemVersion)))"
        return URL(string: "mailto:\(address)?\(query)")!
    }

    /// Encodes everything but unreserved characters, so "&", "=", "+" and line breaks survive every mail app.
    static func encode(_ text: String) -> String {
        text.addingPercentEncoding(withAllowedCharacters: unreserved) ?? ""
    }

    private static let unreserved = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
}

/// The fixed links and credits About shows.
enum AboutLinks {
    static let support = URL(string: "https://redmesastudios.com/#contact")!
    static let privacy = URL(string: "https://redmesastudios.com/legal/privacy-policy.html")!
}
