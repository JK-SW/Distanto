#if DEBUG
    import CoreGraphics
    import Foundation

    /// Debug builds, smoke test: the remote desktop window for the script's screenshot
    /// (`screencapture -l <window>`); window numbers and owners need no screen recording permission.
    enum SmokeWindow {
        /// The largest normal window of the client process.
        static func id(ofProcess pid: Int32) -> UInt32? {
            let windows =
                CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
                as? [[String: Any]] ?? []
            return
                windows
                .filter {
                    ($0[kCGWindowOwnerPID as String] as? Int32) == pid && ($0[kCGWindowLayer as String] as? Int) == 0
                }
                .max { area($0) < area($1) }
                .flatMap { $0[kCGWindowNumber as String] as? UInt32 }
        }

        private static func area(_ window: [String: Any]) -> Double {
            let bounds = window[kCGWindowBounds as String] as? [String: Double] ?? [:]
            return (bounds["Width"] ?? 0) * (bounds["Height"] ?? 0)
        }
    }
#endif
