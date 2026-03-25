import SwiftUI
import TimeMachineCore

// MARK: - SearchMatch

/// A single text-search match within a blame line.
public struct SearchMatch {
    /// 1-based line ID (matches BlameLine.id).
    public let lineId: Int
    /// Character range within BlameLine.content where the match occurs.
    public let range: Range<String.Index>
}

// MARK: - TimeMachineViewModel

@Observable
@MainActor
public final class TimeMachineViewModel {
    public var history: FileHistory?
    public var currentIndex: Double = 0
    public var blame: BlameResult?
    public var staleBlame: BlameResult?
    public var currentCommit: Commit?
    /// Non-nil while a loading operation is in progress; the string is shown in the UI.
    public var loadingMessage: String? = nil
    public var isBlameLoading: Bool = false

    public var isLoading: Bool { loadingMessage != nil && !isBlameLoading }
    public var error: String?
    public var fileName: String = ""

    // Selection state — the currently selected group from the active blame.
    public var selectedGroup: BlameGroup?
    public var selectedDisplayLine: Int?
    public var shouldScrollToSelection: Bool = false

    /// The commit for the current slider position (always shown at top).
    public var currentDetailCommit: Commit?
    /// The commit for the selected blame group (shown at bottom, only when selection exists).
    public var selectedDetailCommit: Commit?
    private var currentDetailTask: Task<Void, Never>?
    private var selectedDetailTask: Task<Void, Never>?

    /// GitHub repository base URL, if the remote is hosted on github.com.
    /// Used to make commit hashes clickable links in the UI.
    public var githubRepoURL: URL?

    // Selection lifetime on slider — one range per contiguous run of commits where the group exists
    public var selectionLifetime: [ClosedRange<Int>] = []
    private var lifetimeTask: Task<Void, Never>?

    // Preload progress
    public var preloadTotal: Int = 0
    public var preloadCompleted: Int = 0
    public var isPreloading: Bool = false

    // Search state
    /// Active search term — drives highlighting and match scanning. Empty when the find bar is closed.
    public var searchQuery: String = ""
    /// Preserved search term from the last find-bar session. Restored into searchQuery on next open.
    public var lastSearchQuery: String = ""
    public var searchMatches: [SearchMatch] = []
    public var currentSearchMatchIndex: Int = -1
    /// Incremented whenever the current match changes so observers can scroll to it.
    public var searchScrollTrigger: Int = 0

    private var searchDebounceTask: Task<Void, Never>?

    /// The SHA for the current slider commit detail.
    private var currentDetailHash: String? {
        currentCommit?.id
    }

    /// The SHA for the selected group's commit detail.
    private var selectedDetailHash: String? {
        guard let group = selectedGroup, blame != nil else { return nil }
        return group.commitHash
    }

    let provider: TimeMachineDataProvider
    var filePath: String
    private(set) var repoRoot: String = ""
    private(set) var relativePath: String = ""
    private var cache = BlameCache()

    private var blameTask: Task<Void, Never>?
    private var debounceTask: Task<Void, Never>?
    private var preloadTask: Task<Void, Never>?
    private var commitDetailCache: [String: Commit] = [:]

    public init(provider: TimeMachineDataProvider, filePath: String) {
        self.provider = provider
        self.filePath = filePath
        self.fileName = (filePath as NSString).lastPathComponent
    }

    /// Validates the file, checks git version, resolves repo root, then loads history.
    public func validateAndLoad() async {
        guard !filePath.isEmpty else { return }
        loadingMessage = "Checking git…"
        error = nil

        guard FileManager.default.fileExists(atPath: filePath) else {
            error = GitTimeMachineError.fileNotFound(path: filePath).localizedDescription
            loadingMessage = nil
            return
        }

        do {
            try await provider.validateGitVersion()

            let dirPath = (filePath as NSString).deletingLastPathComponent
            repoRoot = try await provider.repositoryRoot(for: dirPath)

            let absFile = (filePath as NSString).standardizingPath
            let absRepo = (repoRoot as NSString).standardizingPath
            if absFile.hasPrefix(absRepo + "/") {
                relativePath = String(absFile.dropFirst(absRepo.count + 1))
            } else {
                relativePath = filePath
            }
        } catch {
            self.error = error.localizedDescription
            loadingMessage = nil
            return
        }

        await loadHistory()
    }

    public func loadHistory() async {
        loadingMessage = "Running git log…"
        error = nil

        if let remoteURLString = await provider.remoteOriginURL(in: repoRoot) {
            githubRepoURL = GitHubURL.repoWebURL(from: remoteURLString)
        }

        do {
            let hist = try await provider.fileHistory(for: relativePath, in: repoRoot)
            let maxIdx = hist.sliderMaxIndex
            let entry = hist.entry(atSliderIndex: maxIdx)

            // Fetch initial blame before touching any published state so the
            // slider, blame view, and detail panel all appear in one layout pass.
            loadingMessage = "Running git blame…"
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
            rerunSearchIfNeeded()

            loadDetailCommit()
            startPreloading(history: hist)
        } catch {
            self.error = error.localizedDescription
        }
        loadingMessage = nil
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

    /// Jumps the slider to the commit with the given full SHA. No-ops if not found or already there.
    public func jumpToCommit(_ hash: String) {
        guard let history else { return }
        guard let entryIndex = history.entries.firstIndex(where: { $0.commit.id == hash }) else { return }
        let sliderIndex = history.entries.count - 1 - entryIndex
        guard sliderIndex != Int(currentIndex) else { return }
        currentIndex = Double(sliderIndex)
        sliderChanged(to: sliderIndex)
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
            rerunSearchIfNeeded()
            staleBlame = nil
            isBlameLoading = false
            loadDetailCommit()
            return
        }

        // Preserve the last successfully loaded blame as a faded placeholder so
        // the view never collapses to a bare spinner. If blame is already nil
        // (e.g. the previous load was also cancelled mid-flight), keep whatever
        // staleBlame already holds rather than clearing it.
        selectedDisplayLine = nil
        if blame != nil { staleBlame = blame }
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
                self.rerunSearchIfNeeded()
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

    /// Eagerly preloads blame for all commits in the background, running up to
    /// `preloadConcurrency` git-blame processes at once.
    private let preloadConcurrency = ProcessInfo.processInfo.activeProcessorCount

    private func startPreloading(history: FileHistory) {
        preloadTask?.cancel()

        let total = history.entries.count
        preloadTotal = total
        preloadCompleted = 0
        isPreloading = true

        preloadTask = Task {
            // Iterate newest → oldest so the commits the user is most likely to
            // scrub to become available first.
            var iterator = stride(from: history.sliderMaxIndex, through: 0, by: -1).makeIterator()

            await withTaskGroup(of: Void.self) { group in
                // Seed the initial batch of concurrent tasks.
                for _ in 0..<min(preloadConcurrency, total) {
                    guard let idx = iterator.next() else { break }
                    let entry = history.entry(atSliderIndex: idx)
                    group.addTask { await self.preloadBlame(entry: entry) }
                }

                // As each task finishes, update progress, refresh lifetime bands
                // periodically, then spawn the next pending commit.
                for await _ in group {
                    guard !Task.isCancelled else { break }
                    preloadCompleted += 1
                    if selectedGroup != nil && preloadCompleted % 50 == 0 {
                        computeSelectionLifetime()
                    }
                    guard let idx = iterator.next() else { continue }
                    let entry = history.entry(atSliderIndex: idx)
                    group.addTask { await self.preloadBlame(entry: entry) }
                }
            }

            isPreloading = false
            if selectedGroup != nil {
                computeSelectionLifetime()
            }
        }
    }

    private func preloadBlame(entry: FileHistoryEntry) async {
        guard await cache.get(commitHash: entry.commit.id, filePath: entry.filePath) == nil else { return }
        if let result = try? await provider.blame(for: entry.filePath, at: entry.commit.id, in: repoRoot) {
            await cache.set(result, commitHash: entry.commit.id, filePath: entry.filePath)
        }
    }

    /// Clears the current group/line selection.
    public func clearSelection() {
        selectedGroup = nil
        selectedDisplayLine = nil
        selectionLifetime = []
        lifetimeTask?.cancel()
        loadDetailCommit()
    }

    /// Steps the group selection by the given delta (-1 for up, +1 for down).
    /// Does nothing if no group is currently selected.
    public func stepGroup(by delta: Int) {
        guard let blame, let currentGroup = selectedGroup else { return }
        let groups = blame.groups
        guard let currentIndex = groups.firstIndex(where: { $0.id == currentGroup.id }) else { return }
        let newIndex = currentIndex + delta
        guard newIndex >= 0 && newIndex < groups.count else { return }
        selectGroup(groups[newIndex])
    }

    /// Selects a group. Scrolling is not triggered — scroll only happens on commit switch.
    private func selectGroup(_ group: BlameGroup) {
        selectedGroup = group
        selectedDisplayLine = group.lines[0].id
        computeSelectionLifetime()
        loadDetailCommit()
    }

    /// Called when a blame line is right-clicked. Selects the line's group without toggling
    /// (so right-clicking an already-selected line keeps it selected).
    public func selectLineForContextMenu(_ line: BlameLine) {
        guard let group = blame?.groups.first(where: { $0.lines.contains(where: { $0.id == line.id }) }) else { return }
        guard selectedGroup?.id != group.id else { return }
        selectGroup(group)
        loadDetailCommit()
    }

    /// Called when a blame line is tapped. Sets the selection anchor.
    public func selectLine(_ line: BlameLine) {
        guard let group = blame?.groups.first(where: { $0.lines.contains(where: { $0.id == line.id }) }) else { return }
        if selectedGroup?.id == group.id {
            // Tapping any line in the selected group deselects
            selectedGroup = nil
            selectedDisplayLine = nil
            selectionLifetime = []
            lifetimeTask?.cancel()
        } else {
            selectGroup(group)
        }
        loadDetailCommit()
    }

    /// After loading new blame, resolve the selection to the matching group.
    ///
    /// Matching rule: find a group with the same commitHash where all of the stored
    /// group's originalLineNumbers are a subset of that group's lines. This handles:
    /// - Forward in time: exact match required; if lines were inserted in the middle
    ///   the original group is split and no single group passes the subset test → cleared.
    /// - Back in time: the group may be larger (later edits not yet present), so the
    ///   stored lines are a proper subset → matched, and selectedGroup is updated to
    ///   the larger group so lifetime is recomputed from the current shape.
    private func resolveSelection(in result: BlameResult) {
        guard let current = selectedGroup else {
            selectedDisplayLine = nil
            return
        }

        if let match = result.findGroup(matching: current) {
            let shapeChanged = match.lines.count != current.lines.count
            selectedGroup = match
            // Anchor to the line in the matched group that corresponds to the first line
            // of the old selection. For an exact match this is match.lines[0]; for a superset
            // (going back in time) the group is larger, so we find the right line by
            // originalLineNumber to keep the viewport position stable.
            let anchorOriginalLine = current.lines[0].originalLineNumber
            let anchorLine = match.lines.first(where: { $0.originalLineNumber == anchorOriginalLine })
                ?? match.lines[0]
            selectedDisplayLine = anchorLine.id
            shouldScrollToSelection = true
            if shapeChanged {
                computeSelectionLifetime()
            }
        } else {
            // Suppress the implicit slide-out animation — the group disappeared because
            // the slider moved, not because the user deselected, so no transition wanted.
            withAnimation(nil) {
                selectedGroup = nil
            }
            selectedDisplayLine = nil
            selectionLifetime = []
            lifetimeTask?.cancel()
        }
    }

    // MARK: - Selection Lifetime

    /// Computes the slider index range where the selected group's lines exist,
    /// based on whatever blames are currently cached. Updates progressively as
    /// preloading fills the cache.
    private func computeSelectionLifetime() {
        lifetimeTask?.cancel()
        guard let group = selectedGroup, let history else {
            selectionLifetime = []
            return
        }
        lifetimeTask = Task {
            let ranges = await cache.lifetimeRanges(for: group, history: history)
            guard !Task.isCancelled else { return }
            self.selectionLifetime = ranges
        }
    }

    /// Fetch full commit details for both panels.
    private func loadDetailCommit() {
        loadCurrentDetailCommit()
        loadSelectedDetailCommit()
    }

    private func loadCurrentDetailCommit() {
        guard let sha = currentDetailHash else {
            currentDetailCommit = nil
            return
        }
        if currentDetailCommit?.id == sha { return }

        if let cached = commitDetailCache[sha] {
            currentDetailCommit = cached
            return
        }

        let summaryCommit = blame?.commits[sha] ?? currentCommit
        if currentDetailCommit?.id != summaryCommit?.id {
            currentDetailCommit = summaryCommit
        }
        currentDetailTask?.cancel()
        currentDetailTask = Task {
            guard let commit = try? await provider.commitDetail(for: sha, in: repoRoot) else { return }
            guard !Task.isCancelled, self.currentDetailHash == sha else { return }
            self.commitDetailCache[sha] = commit
            self.currentDetailCommit = commit
        }
    }

    private func loadSelectedDetailCommit() {
        guard let sha = selectedDetailHash else {
            selectedDetailCommit = nil
            return
        }
        if selectedDetailCommit?.id == sha { return }

        if let cached = commitDetailCache[sha] {
            selectedDetailCommit = cached
            return
        }

        let summaryCommit = blame?.commits[sha]
        if selectedDetailCommit?.id != summaryCommit?.id {
            selectedDetailCommit = summaryCommit
        }
        selectedDetailTask?.cancel()
        selectedDetailTask = Task {
            guard let commit = try? await provider.commitDetail(for: sha, in: repoRoot) else { return }
            guard !Task.isCancelled, self.selectedDetailHash == sha else { return }
            self.commitDetailCache[sha] = commit
            self.selectedDetailCommit = commit
        }
    }

    // MARK: - Search

    /// Saves the active query to lastSearchQuery, then clears the active search state.
    /// Called on dismiss so highlights disappear but the term is available for the next open.
    public func clearSearchHighlights() {
        lastSearchQuery = searchQuery
        updateSearchQuery("")
    }

    /// Updates the search query and kicks off a debounced search across the current blame.
    public func updateSearchQuery(_ query: String) {
        guard query != searchQuery else { return }
        searchQuery = query
        searchDebounceTask?.cancel()
        if query.isEmpty {
            searchMatches = []
            currentSearchMatchIndex = -1
            return
        }
        searchDebounceTask = Task {
            try? await Task.sleep(for: .milliseconds(100))
            guard !Task.isCancelled else { return }
            runSearch()
        }
    }

    /// Advance to the next search match (wraps around).
    public func nextSearchMatch() {
        guard !searchMatches.isEmpty else { return }
        currentSearchMatchIndex = (currentSearchMatchIndex + 1) % searchMatches.count
        searchScrollTrigger += 1
    }

    /// Go to the previous search match (wraps around).
    public func previousSearchMatch() {
        guard !searchMatches.isEmpty else { return }
        currentSearchMatchIndex = (currentSearchMatchIndex - 1 + searchMatches.count) % searchMatches.count
        searchScrollTrigger += 1
    }

    /// Restores the last search query and repopulates matches without scrolling.
    /// Called when the search bar re-opens.
    public func rerunSearchSilently() {
        guard !lastSearchQuery.isEmpty else { return }
        searchDebounceTask?.cancel()
        searchQuery = lastSearchQuery
        runSearch(scroll: false)
    }

    /// Runs the search synchronously against the current blame. Called after debounce
    /// and whenever blame changes with an active query.
    private func runSearch(scroll: Bool = true) {
        guard let blame, !searchQuery.isEmpty else {
            searchMatches = []
            currentSearchMatchIndex = -1
            return
        }
        var matches: [SearchMatch] = []
        for line in blame.lines {
            var searchStart = line.content.startIndex
            while searchStart < line.content.endIndex,
                  let range = line.content.range(of: searchQuery, options: .caseInsensitive,
                                                 range: searchStart..<line.content.endIndex) {
                matches.append(SearchMatch(lineId: line.id, range: range))
                // Advance past this match; guard against empty match causing infinite loop.
                let next = range.upperBound > range.lowerBound ? range.upperBound
                    : line.content.index(after: range.lowerBound)
                searchStart = next
            }
        }
        searchMatches = matches
        currentSearchMatchIndex = matches.isEmpty ? -1 : 0
        if !matches.isEmpty && scroll { searchScrollTrigger += 1 }
    }

    /// Re-runs search against new blame if a query is active.
    private func rerunSearchIfNeeded() {
        guard !searchQuery.isEmpty else { return }
        runSearch()
    }

    /// Switches to a new file. Cancels all in-flight work, resets all state, and
    /// starts loading the new file. Called by the `.onOpenURL` handler when a
    /// `git-timemachine://open?file=...` URL is delivered to the running app.
    public func switchFile(to newFilePath: String) {
        blameTask?.cancel()
        debounceTask?.cancel()
        preloadTask?.cancel()
        lifetimeTask?.cancel()
        currentDetailTask?.cancel()
        selectedDetailTask?.cancel()
        searchDebounceTask?.cancel()

        history = nil
        currentIndex = 0
        blame = nil
        staleBlame = nil
        currentCommit = nil
        loadingMessage = nil
        isBlameLoading = false
        error = nil
        selectedGroup = nil
        selectedDisplayLine = nil
        shouldScrollToSelection = false
        currentDetailCommit = nil
        selectedDetailCommit = nil
        githubRepoURL = nil
        selectionLifetime = []
        preloadTotal = 0
        preloadCompleted = 0
        isPreloading = false
        searchQuery = ""
        lastSearchQuery = ""
        searchMatches = []
        currentSearchMatchIndex = -1
        searchScrollTrigger = 0
        commitDetailCache = [:]
        repoRoot = ""
        relativePath = ""
        cache = BlameCache()

        filePath = newFilePath
        fileName = (newFilePath as NSString).lastPathComponent

        Task { await validateAndLoad() }
    }

    /// True when there is a prior commit to diff against.
    public var canDiffAgainstPreviousVersion: Bool {
        history != nil && Int(currentIndex) > 0
    }

    /// Launches `git difftool` comparing the current commit against the previous one.
    /// Fire-and-forget: opens the configured external diff tool and returns immediately.
    public func diffAgainstPreviousVersion() {
        guard canDiffAgainstPreviousVersion, let history else { return }
        let idx = Int(currentIndex)
        let current = history.entry(atSliderIndex: idx)
        let prev = history.entry(atSliderIndex: idx - 1)

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
        process.arguments = [
            "git", "-C", repoRoot, "difftool", "--no-prompt",
            "\(prev.commit.id):\(prev.filePath)",
            "\(current.commit.id):\(current.filePath)"
        ]
        try? process.run()
    }

}
