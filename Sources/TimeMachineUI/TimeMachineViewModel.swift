import SwiftUI
import TimeMachineCore

@Observable
@MainActor
public final class TimeMachineViewModel {
    public var fileContent: String = ""
    public var isLoading: Bool = false
    public var error: String?
    public var fileName: String = ""

    private let provider: TimeMachineDataProvider
    private let filePath: String
    private let repoRoot: String

    public init(provider: TimeMachineDataProvider, filePath: String, repoRoot: String) {
        self.provider = provider
        self.filePath = filePath
        self.repoRoot = repoRoot
        self.fileName = (filePath as NSString).lastPathComponent
    }

    public func loadContent() async {
        isLoading = true
        error = nil
        do {
            // Compute relative path from repo root
            let absFile = (filePath as NSString).standardizingPath
            let absRepo = (repoRoot as NSString).standardizingPath
            let relative: String
            if absFile.hasPrefix(absRepo + "/") {
                relative = String(absFile.dropFirst(absRepo.count + 1))
            } else {
                relative = filePath
            }
            fileContent = try await provider.fileContent(at: relative, commit: "HEAD", in: repoRoot)
        } catch {
            self.error = error.localizedDescription
        }
        isLoading = false
    }
}
