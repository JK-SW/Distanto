import AppKit
import DistantoKit
import OSLog

extension SessionPlatform {
    /// The session on macOS: the unified log, an activity that keeps the Mac awake and the PIN
    /// dialog's distributed notifications.
    @MainActor static var mac: SessionPlatform {
        SessionPlatform(
            preventSleep: {
                let activity = ProcessInfo.processInfo.beginActivity(
                    options: .idleSystemSleepDisabled, reason: SessionOptions.preventSleepReason.translated())
                return { ProcessInfo.processInfo.endActivity(activity) }
            },
            observePINDialogs: { observer in
                let center = DistributedNotificationCenter.default()
                for event in PINDialogEvent.allCases {
                    center.addObserver(forName: event.notification, object: nil, queue: .main) { notification in
                        let sender = notification.object as? String
                        Task { @MainActor in observer(event, sender) }
                    }
                }
            },
            closePINDialog: { PINPrompt.close(session: $0) },
            logger: .unified(category: "session"))
    }
}

extension AppLogger {
    /// Writes to the unified log (`log show --predicate 'subsystem == "io.github.jk-sw.distanto"'`);
    /// the private values are left out or hashed before (`LogLine`).
    static func unified(category: String) -> AppLogger {
        let logger = Logger(subsystem: "io.github.jk-sw.distanto", category: category)
        return AppLogger { level, message in
            let text = message.rendered()
            switch level {
            case .info: logger.info("\(text, privacy: .public)")
            case .error: logger.error("\(text, privacy: .public)")
            }
        }
    }
}

extension SessionController {
    /// The running client (an agent app without a Dock icon), to bring its window forward.
    var clientApplication: NSRunningApplication? {
        clientProcessID.flatMap { NSRunningApplication(processIdentifier: $0) }
    }
}
