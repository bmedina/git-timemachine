import SwiftUI
import TimeMachineCore

@Observable
@MainActor
public final class TimeMachineViewModel {
    public var blame: BlameResult?
    public var isLoading: Bool = false
    public var error: String?
    public var fileName: String = ""

    let provider: TimeMachineDataProvider
    let filePath: String
    let repoRoot: String
    let relativePath: String

    public init(provider: TimeMachineDataProvider, filePath: String, repoRoot: String) {
        self.provider = provider
        self.filePath = filePath
        self.repoRoot = repoRoot
        self.fileName = (filePath as NSString).lastPathComponent

        let absFile = (filePath as NSString).standardizingPath
        let absRepo = (repoRoot as NSString).standardizingPath
        if absFile.hasPrefix(absRepo + "/") {
            self.relativePath = String(absFile.dropFirst(absRepo.count + 1))
        } else {
            self.relativePath = filePath
        }
    }

    public func loadBlame() async {
        isLoading = true
        error = nil
        do {
            blame = try await provider.blame(for: relativePath, at: "HEAD", in: repoRoot)
        } catch {
            self.error = error.localizedDescription
        }
        isLoading = false
    }
}
