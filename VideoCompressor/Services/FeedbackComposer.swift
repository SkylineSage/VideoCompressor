import Foundation
import UIKit

/// Builds a pre-filled feedback email. Diagnostics are coarse device and app facts only;
/// they never include video names, paths, thumbnails, or content.
enum FeedbackComposer {
    static func mailURL(includeEstimateData: Bool, calibration: CalibrationStore) -> URL? {
        var body = String(localized: "Please describe the problem or idea above this line.")
        body += "\n\n----\n" + diagnostics(includeEstimateData: includeEstimateData, calibration: calibration)

        var components = URLComponents()
        components.scheme = "mailto"
        components.path = AppLinks.supportEmail
        components.queryItems = [
            URLQueryItem(name: "subject", value: "Video Compressor Feedback"),
            URLQueryItem(name: "body", value: "\n\n" + body),
        ]
        return components.url
    }

    static func diagnostics(includeEstimateData: Bool, calibration: CalibrationStore) -> String {
        var lines = [
            "App: \(AppInfo.versionString)",
            "Device: \(AppInfo.deviceIdentifier)",
            "iOS: \(UIDevice.current.systemVersion)",
            "Language: \(Bundle.main.preferredLocalizations.first ?? "?")",
        ]
        if includeEstimateData {
            let report = calibration.report().split(separator: "\n").suffix(11)
            lines.append("Estimate data:")
            lines.append(contentsOf: report.map(String.init))
        }
        return lines.joined(separator: "\n")
    }
}

enum AppInfo {
    static var versionString: String {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "?"
        let build = info?["CFBundleVersion"] as? String ?? "?"
        return "\(version) (\(build))"
    }

    /// Hardware identifier such as "iPhone13,2".
    static var deviceIdentifier: String {
        var system = utsname()
        uname(&system)
        return withUnsafeBytes(of: &system.machine) { buffer in
            String(decoding: buffer.prefix { $0 != 0 }, as: UTF8.self)
        }
    }
}
