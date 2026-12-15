import Foundation

@MainActor
protocol MediaProvider: AnyObject {
    var identifier: String { get }
    var onMediaChanged: ((MediaInfo?) -> Void)? { get set }

    func startMonitoring()
    func stopMonitoring()
}
