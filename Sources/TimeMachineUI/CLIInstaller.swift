import AppKit
import Foundation
import SwiftUI

// MARK: - CLIInstallStatus

public enum CLIInstallStatus: Equatable {
    case notInstalled
    case installed
    case installedStale
    case foreignBinary
}

// MARK: - CLIInstallError

public enum CLIInstallError: LocalizedError {
    case appleScriptFailed(String)

    public var errorDescription: String? {
        if case .appleScriptFailed(let msg) = self { return msg }
        return nil
    }
}

// MARK: - CLIInstaller

/// Manages the installed shell script at `/usr/local/bin/git-timemachine`.
///
/// The script opens `git-timemachine://open?file=<encoded-path>` so macOS
/// Launch Services finds the app wherever it lives. Installation requires admin
/// privileges and is performed via AppleScript `do shell script ... with
/// administrator privileges`.
public struct CLIInstaller {
    public static let installPath = "/usr/local/bin/git-timemachine"
    static let marker = "# Installed by Git Time Machine.app"

    /// The exact script content that should be at `installPath`.
    static var expectedScript: String {
        """
        #!/bin/bash
        # Installed by Git Time Machine.app — do not edit
        set -euo pipefail

        if [ $# -eq 0 ]; then
          echo "usage: git-timemachine <file>" >&2; exit 1
        fi

        if [ "$1" = "--help" ] || [ "$1" = "-h" ]; then
          echo "Usage: git-timemachine <file>"
          echo ""
          echo "Opens <file> in Git Time Machine — a timelapse view for git"
          echo "Shows the file's blame-annotated content at any point in"
          echo "its history, with a slider to travel through time."
          exit 0
        fi

        filepath="$(cd "$(dirname "$1")" && pwd)/$(basename "$1")"
        [ -f "$filepath" ] || { echo "error: '$filepath' does not exist" >&2; exit 1; }
        encoded=$(python3 -c "import urllib.parse, sys; print(urllib.parse.quote(sys.argv[1]))" "$filepath")
        open "git-timemachine://open?file=$encoded"
        """
    }

    /// Returns the current install status by inspecting `installPath`.
    public static func status() -> CLIInstallStatus {
        guard FileManager.default.fileExists(atPath: installPath) else {
            return .notInstalled
        }
        guard let content = try? String(contentsOfFile: installPath, encoding: .utf8) else {
            return .foreignBinary
        }
        guard content.contains(marker) else {
            return .foreignBinary
        }
        let trimmed = content.trimmingCharacters(in: .whitespacesAndNewlines)
        let expected = expectedScript.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed == expected ? .installed : .installedStale
    }

    /// Writes the script to `installPath` with executable permissions.
    ///
    /// Uses AppleScript `do shell script ... with administrator privileges` to
    /// request authorization, since `/usr/local/bin` is root-owned.
    public static func install() async throws {
        let script = expectedScript
        let tempPath = NSTemporaryDirectory() + "git-timemachine-cli"
        try script.write(toFile: tempPath, atomically: true, encoding: .utf8)

        let appleScriptSource =
            "do shell script \"install -m 755 \(tempPath) \(installPath)\" with administrator privileges"

        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
            DispatchQueue.global().async {
                var errDict: NSDictionary?
                guard let appleScript = NSAppleScript(source: appleScriptSource) else {
                    cont.resume(throwing: CLIInstallError.appleScriptFailed("Failed to create AppleScript"))
                    return
                }
                appleScript.executeAndReturnError(&errDict)
                if let errDict {
                    let msg = errDict["NSAppleScriptErrorMessage"] as? String ?? errDict.description
                    cont.resume(throwing: CLIInstallError.appleScriptFailed(msg))
                } else {
                    cont.resume(returning: ())
                }
            }
        }
    }
}

// MARK: - CLIInstallerState

/// Observable state for the CLI install feature.
///
/// Held by `GitTimeMachineApp` and published via `FocusedValues.cliInstallerState`
/// so `TimeMachineCommands` can drive the menu item label and action.
@Observable
public final class CLIInstallerState {
    public var status: CLIInstallStatus
    public var isInstalling: Bool = false
    public var installError: String?
    public var showInstallSuccess: Bool = false
    public var showForeignBinaryAlert: Bool = false

    public init() {
        status = CLIInstaller.status()
    }

    /// Re-reads `installPath` and updates `status`.
    public func refresh() {
        status = CLIInstaller.status()
    }

    /// Installs (or reinstalls) the CLI script, then refreshes `status`.
    @MainActor
    public func install() async {
        isInstalling = true
        defer {
            isInstalling = false
            refresh()
        }
        do {
            try await CLIInstaller.install()
            showInstallSuccess = true
        } catch {
            installError = error.localizedDescription
        }
    }
}
