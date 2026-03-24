import SwiftUI
import TimeMachineCore

/// Identity-based selection anchor: tracks a line across slider changes.
public struct SelectionAnchor: Equatable {
    public let commitHash: String
    public let originalLineNumber: Int
}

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

    // Selection state
    public var selectionAnchor: SelectionAnchor?
    public var selectedDisplayLine: Int?
    public var selectedGroupId: Int?
    public var selectionMissing: Bool = false
    public var shouldScrollToSelection: Bool = false

    /// The commit shown in the detail panel (with full message body).
    public var detailCommit: Commit?
    private var detailTask: Task<Void, Never>?

    // Selection lifetime on slider
    public var selectionLifetime: ClosedRange<Int>?
    private var lifetimeTask: Task<Void, Never>?
    private var selectedGroupLines: (commitHash: String, originalLineNumbers: Set<Int>)?

    // Preload progress
    public var preloadTotal: Int = 0
    public var preloadCompleted: Int = 0
    public var isPreloading: Bool = false

    /// The SHA that should be shown in the detail panel.
    private var detailCommitHash: String? {
        if let anchor = selectionAnchor, blame != nil {
            return anchor.commitHash
        }
        return currentCommit?.id
    }

    let provider: TimeMachineDataProvider
    let filePath: String
    let repoRoot: String
    let relativePath: String
    private let cache = BlameCache()

    private var blameTask: Task<Void, Never>?
    private var debounceTask: Task<Void, Never>?
    private var preloadTask: Task<Void, Never>?
    private var commitDetailCache: [String: Commit] = [:]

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
            let maxIdx = hist.sliderMaxIndex
            let entry = hist.entry(atSliderIndex: maxIdx)

            // Fetch initial blame before touching any published state so the
            // slider, blame view, and detail panel all appear in one layout pass.
            let initialBlame = try await provider.blame(
                for: entry.filePath,
                at: entry.commit.id,
                in: repoRoot
            )
            await cache.set(initialBlame, commitHash: entry.commit.id, filePath: entry.filePath)

            // Assign everything synchronously — SwiftUI batches into one render.
            history = hist
            currentIndex = Double(maxIdx)
            currentCommit = entry.commit
            fileName = (entry.filePath as NSString).lastPathComponent
            blame = initialBlame

            loadDetailCommit()
            startPreloading(history: hist)
        } catch {
            self.error = error.localizedDescription
        }
        isLoading = false
    }

    /// Steps the slider by the given delta (e.g. -1 for left, +1 for right).
    public func stepSlider(by delta: Int) {
        guard let history else { return }
        let newIndex = min(max(0, Int(currentIndex) + delta), history.sliderMaxIndex)
        guard newIndex != Int(currentIndex) else { return }
        currentIndex = Double(newIndex)
        sliderChanged(to: newIndex)
    }

    /// Jump slider to the oldest commit.
    public func jumpSliderToStart() {
        guard history != nil, Int(currentIndex) != 0 else { return }
        currentIndex = 0
        sliderChanged(to: 0)
    }

    /// Jump slider to the newest commit.
    public func jumpSliderToEnd() {
        guard let history else { return }
        let maxIdx = history.sliderMaxIndex
        guard Int(currentIndex) != maxIdx else { return }
        currentIndex = Double(maxIdx)
        sliderChanged(to: maxIdx)
    }

    /// Called when the slider moves. Debounces rapid changes to avoid
    /// spawning a git process for every intermediate slider position.
    public func sliderChanged(to index: Int) {
        guard let history else { return }
        let entry = history.entry(atSliderIndex: index)
        currentCommit = entry.commit
        fileName = (entry.filePath as NSString).lastPathComponent
        loadDetailCommit()

        selectionMissing = false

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

        // Check cache first
        if let cached = await cache.get(commitHash: entry.commit.id, filePath: entry.filePath) {
            resolveSelection(in: cached)
            blame = cached
            staleBlame = nil
            isBlameLoading = false
            loadDetailCommit()
            return
        }

        // Preserve old blame as a faded visual placeholder; clear the real one
        selectedDisplayLine = nil
        selectedGroupId = nil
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
                await cache.set(result, commitHash: entry.commit.id, filePath: entry.filePath)
                self.resolveSelection(in: result)
                self.blame = result
                self.staleBlame = nil
                self.loadDetailCommit()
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

    // MARK: - Preloading

    /// Eagerly preloads blame for all commits in the background.
    private func startPreloading(history: FileHistory) {
        preloadTask?.cancel()

        let total = history.entries.count
        preloadTotal = total
        preloadCompleted = 0
        isPreloading = true

        preloadTask = Task {
            // Preload from newest to oldest (user is most likely to scrub near current position)
            for sliderIndex in stride(from: history.sliderMaxIndex, through: 0, by: -1) {
                guard !Task.isCancelled else { break }
                let entry = history.entry(atSliderIndex: sliderIndex)

                // Skip if already cached
                if await cache.get(commitHash: entry.commit.id, filePath: entry.filePath) != nil {
                    self.preloadCompleted += 1
                    continue
                }

                // Load and cache blame + commit details, silently ignore errors
                if let result = try? await provider.blame(
                    for: entry.filePath,
                    at: entry.commit.id,
                    in: repoRoot
                ) {
                    guard !Task.isCancelled else { break }
                    await cache.set(result, commitHash: entry.commit.id, filePath: entry.filePath)
                }
                guard !Task.isCancelled else { break }
                let sha = entry.commit.id
                if self.commitDetailCache[sha] == nil,
                   let detail = try? await provider.commitDetail(for: sha, in: repoRoot) {
                    guard !Task.isCancelled else { break }
                    self.commitDetailCache[sha] = detail
                }
                guard !Task.isCancelled else { break }
                self.preloadCompleted += 1
            }
            self.isPreloading = false
            // Now that all blames are cached, compute lifetime if there's a selection
            if self.selectedGroupLines != nil {
                self.computeSelectionLifetime()
            }
        }
    }

    /// Clears the current group/line selection.
    public func clearSelection() {
        selectionAnchor = nil
        selectedDisplayLine = nil
        selectedGroupId = nil
        selectionMissing = false
        selectedGroupLines = nil
        selectionLifetime = nil
        lifetimeTask?.cancel()
        loadDetailCommit()
    }

    /// Steps the group selection by the given delta (-1 for up, +1 for down).
    /// Does nothing if no group is currently selected.
    public func stepGroup(by delta: Int) {
        guard let blame, let currentGroupId = selectedGroupId else { return }
        let groups = blame.groups
        guard let currentIndex = groups.firstIndex(where: { $0.id == currentGroupId }) else { return }
        let newIndex = currentIndex + delta
        guard newIndex >= 0 && newIndex < groups.count else { return }
        selectGroup(groups[newIndex])
    }

    /// Selects a group by its first line and scrolls into view.
    private func selectGroup(_ group: BlameGroup) {
        let firstLine = group.lines[0]
        selectionAnchor = SelectionAnchor(
            commitHash: firstLine.commitHash,
            originalLineNumber: firstLine.originalLineNumber
        )
        selectedDisplayLine = firstLine.id
        selectedGroupId = group.id
        selectionMissing = false
        shouldScrollToSelection = true
        selectedGroupLines = (
            commitHash: group.commitHash,
            originalLineNumbers: Set(group.lines.map(\.originalLineNumber))
        )
        computeSelectionLifetime()
        loadDetailCommit()
    }

    /// Called when a blame line is tapped. Sets the selection anchor.
    public func selectLine(_ line: BlameLine) {
        let anchor = SelectionAnchor(
            commitHash: line.commitHash,
            originalLineNumber: line.originalLineNumber
        )
        let tappedGroupId = findGroupId(forLine: line)
        if selectedGroupId != nil && tappedGroupId == selectedGroupId {
            // Tapping any line in the selected group deselects
            selectionAnchor = nil
            selectedDisplayLine = nil
            selectedGroupId = nil
            selectionMissing = false
            selectedGroupLines = nil
            selectionLifetime = nil
            lifetimeTask?.cancel()
        } else {
            selectionAnchor = anchor
            selectedDisplayLine = line.id
            let groupId = findGroupId(forLine: line)
            selectedGroupId = groupId
            selectionMissing = false
            // Capture group lines for lifetime computation
            if let groupId, let group = blame?.groups.first(where: { $0.id == groupId }) {
                selectedGroupLines = (
                    commitHash: group.commitHash,
                    originalLineNumbers: Set(group.lines.map(\.originalLineNumber))
                )
                computeSelectionLifetime()
            }
        }
        loadDetailCommit()
    }

    /// Find the group ID containing the given line.
    private func findGroupId(forLine line: BlameLine) -> Int? {
        blame?.groups.first(where: { group in
            group.lines.contains(where: { $0.id == line.id })
        })?.id
    }

    /// After loading new blame, resolve the selection anchor to a display line.
    private func resolveSelection(in result: BlameResult) {
        guard let anchor = selectionAnchor else {
            selectedDisplayLine = nil
            selectedGroupId = nil
            selectionMissing = false
            return
        }
        if let match = result.lines.first(where: {
            $0.commitHash == anchor.commitHash && $0.originalLineNumber == anchor.originalLineNumber
        }) {
            selectedDisplayLine = match.id
            selectedGroupId = result.groups.first(where: { group in
                group.lines.contains(where: { $0.id == match.id })
            })?.id
            selectionMissing = false
            shouldScrollToSelection = true
        } else {
            // Line doesn't exist at this commit — clear selection entirely
            selectionAnchor = nil
            selectedDisplayLine = nil
            selectedGroupId = nil
            selectedGroupLines = nil
            selectionLifetime = nil
            lifetimeTask?.cancel()
            selectionMissing = true
        }
    }

    // MARK: - Selection Lifetime

    /// Computes the slider index range where the selected group's lines exist.
    /// Only runs if preloading is complete (all blames cached).
    private func computeSelectionLifetime() {
        lifetimeTask?.cancel()
        guard let groupLines = selectedGroupLines, let history, !isPreloading else {
            selectionLifetime = nil
            return
        }
        lifetimeTask = Task {
            let range = await cache.lifetimeRange(
                ofLinesFrom: groupLines.commitHash,
                originalLineNumbers: groupLines.originalLineNumbers,
                history: history
            )
            guard !Task.isCancelled else { return }
            self.selectionLifetime = range
        }
    }

    /// Fetch full commit detail (including body) for the detail panel.
    private func loadDetailCommit() {
        guard let sha = detailCommitHash else {
            detailCommit = nil
            return
        }
        // Skip if already showing this commit
        if detailCommit?.id == sha { return }

        // Serve from cache immediately if available
        if let cached = commitDetailCache[sha] {
            detailCommit = cached
                return
        }

        // Show the summary-only commit immediately (author, date, summary — no body yet)
        // so the UI updates without waiting for the git subprocess.
        let summaryCommit = blame?.commits[sha] ?? currentCommit
        if detailCommit?.id != summaryCommit?.id {
            detailCommit = summaryCommit
        }
        detailTask?.cancel()
        detailTask = Task {
            guard let commit = try? await provider.commitDetail(for: sha, in: repoRoot) else { return }
            guard !Task.isCancelled, self.detailCommitHash == sha else { return }
            self.commitDetailCache[sha] = commit
            self.detailCommit = commit
        }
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
