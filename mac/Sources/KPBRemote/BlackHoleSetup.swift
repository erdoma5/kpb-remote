import Foundation

enum BlackHoleSetup {
    // Official vendor package, pinned to the same digest used by Homebrew's 0.7.1 cask.
    // The elevated process downloads and verifies its own copy in a root-owned directory.
    static let installAndReload = #"""
        set -eu
        if [ ! -f /Library/Audio/Plug-Ins/HAL/BlackHole2ch.driver/Contents/MacOS/BlackHole ]; then
            work=$(/usr/bin/mktemp -d /private/tmp/kpb-blackhole.XXXXXXXX)
            trap '/bin/rm -rf -- "$work"' EXIT
            cd "$work"
            /usr/bin/curl -q -fsSL --proto '=https' --proto-redir '=https' --connect-timeout 12 --max-time 90 \
                https://existential.audio/downloads/BlackHole2ch-0.7.1.pkg -o BlackHole2ch.pkg
            /usr/bin/printf '%s\n' '57b540f27a3e29c37e310e01bee0fdfab76733087e47f997ef9dccf851400dcf  BlackHole2ch.pkg' \
                | /usr/bin/shasum -a 256 -c -
            /usr/sbin/installer -pkg "$work/BlackHole2ch.pkg" -target /
        fi
        if /usr/bin/pgrep -qx coreaudiod >/dev/null; then
            /usr/bin/killall -TERM coreaudiod
        fi
        """#

    /// Invoked only from the setup button. macOS presents its own administrator prompt.
    static func run() throws {
        let process = Process()
        let errors = Pipe()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        process.arguments = ["-e", "on run argv", "-e", "do shell script (item 1 of argv) with administrator privileges",
                             "-e", "end run", installAndReload]
        process.standardOutput = FileHandle.nullDevice
        process.standardError = errors
        try process.run()
        let error = String(decoding: errors.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        process.waitUntilExit()
        if process.terminationStatus != 0 {
            throw SetupError.failed(error.trimmingCharacters(in: .whitespacesAndNewlines))
        }
    }

    private enum SetupError: LocalizedError {
        case failed(String)

        var errorDescription: String? {
            switch self {
            case .failed(let message) where message.contains("(-128)"): return "已取消 BlackHole 设置"
            case .failed(let message): return "BlackHole 设置失败。\(message)"
            }
        }
    }
}
