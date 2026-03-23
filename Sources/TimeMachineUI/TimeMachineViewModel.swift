import SwiftUI
import TimeMachineCore

@Observable
@MainActor
public final class TimeMachineViewModel {
    public var history: FileHistory?
    public var currentIndex: Double = 0
    public var blame: BlameResult?
    public var staleBlame: BlameResult?
    public var currentCommit: Commit?
    public var isLoading: Bool = false
    public var isBlameLoading: Bool = false
    public var error: String?
    public var fileName: String = ""

    let provider: TimeMachineDataProvider
    let filePath: String
    let repoRoot: String
    let relativePath: String

    private var blameTask: Task<Void, Never>?
    private var debounceTask: Task<Void, Never>?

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

    public func loadHistory() async {
        isLoading = true
        error = nil
        do {
            let hist = try await provider.fileHistory(for: relativePath, in: repoRoot)
            history = hist
            // Start at newest commit
            let maxIdx = hist.sliderMaxIndex
            currentIndex = Double(maxIdx)
            await loadBlame(forIndex: maxIdx)
        } catch {
            self.error = error.localizedDescription
        }
        isLoading = false
    }

    /// Called when the slider moves. Debounces rapid changes to avoid
    /// spawning a git process for every intermediate slider position.
    public func sliderChanged(to index: Int) {
        guard let history else { return }
        let entry = history.entry(atSliderIndex: index)
        currentCommit = entry.commit
        fileName = (entry.filePath as NSString).lastPathComponent

        // Cancel any pending debounce and in-flight blame load
        debounceTask?.cancel()
        blameTask?.cancel()

        debounceTask = Task {
            try? await Task.sleep(for: .milliseconds(150))
            guard !Task.isCancelled else { return }
            await loadBlame(forIndex: index)
        }
    }

    private func loadBlame(forIndex index: Int) async {
        guard let history else { return }
        let entry = history.entry(atSliderIndex: index)

        // Preserve old blame as a faded visual placeholder; clear the real one
        staleBlame = blame
        blame = nil
        isBlameLoading = true
        error = nil

        blameTask?.cancel()

        blameTask = Task {
            do {
                let result = try await provider.blame(
                    for: entry.filePath,
                    at: entry.commit.id,
                    in: repoRoot
                )
                guard !Task.isCancelled else { return }
                self.blame = result
                self.staleBlame = nil
            } catch {
                guard !Task.isCancelled else { return }
                self.blame = nil
                self.staleBlame = nil
                self.error = error.localizedDescription
            }
            self.isBlameLoading = false
        }
        await blameTask?.value
    }

    /// Formatted date for the current commit, for display in the slider.
    public var currentCommitDate: String {
        guard let date = currentCommit?.authorDate else { return "" }
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .none
        return formatter.string(from: date)
    }
}
