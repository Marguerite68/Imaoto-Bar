import Foundation

enum MediaIssue: Equatable {
    case permission, timeout, invalidResponse, failed

    var message: String {
        switch self {
        case .permission: L10n.text(.automationDenied)
        case .timeout: L10n.text(.readTimeout)
        case .invalidResponse: L10n.text(.invalidMedia)
        case .failed: L10n.text(.readFailed)
        }
    }
}

@MainActor
protocol MediaProvider: AnyObject {
    var identifier: String { get }
    var onIssuesChanged: (([MediaSource: MediaIssue]) -> Void)? { get set }
    var onMediaChanged: ((MediaInfo?) -> Void)? { get set }

    func startMonitoring()
    func stopMonitoring()
    func refreshAfterFavoriteChange()
}

extension MediaProvider {
    func refreshAfterFavoriteChange() {}
}
