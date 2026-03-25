import SwiftUI

/// Closures published by `TimeMachineView` so menu commands can trigger view-local actions
/// (opening the find bar, navigating matches) without the commands struct needing to reach
/// into view-private state directly.
public struct TimeMachineViewActions {
    public var openSearch: () -> Void = {}
    public var openGoToLine: () -> Void = {}
    public var findNext: () -> Void = {}
    public var findPrevious: () -> Void = {}
}

extension FocusedValues {
    /// The active `TimeMachineViewModel`, published by `TimeMachineView` while it holds focus.
    @Entry public var timeMachineViewModel: TimeMachineViewModel? = nil
    /// View-local actions published by `TimeMachineView` while it holds focus.
    @Entry public var timeMachineViewActions: TimeMachineViewActions? = nil
    /// The shared CLI installer state, published by the window content so menu commands can read it.
    @Entry public var cliInstallerState: CLIInstallerState? = nil
}
