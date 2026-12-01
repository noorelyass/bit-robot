import os

/// os.Logger categories. Watch live with:
///   log stream --predicate 'subsystem == "com.noorelyass.robot"' --level debug
/// Never log secrets (tokens, API keys) or task contents at .public privacy.
enum Log {
    private static let subsystem = "com.noorelyass.robot"
    static let app = Logger(subsystem: subsystem, category: "app")
    static let ui = Logger(subsystem: subsystem, category: "ui")
    static let timer = Logger(subsystem: subsystem, category: "timer")
    static let sync = Logger(subsystem: subsystem, category: "sync")
    static let ai = Logger(subsystem: subsystem, category: "ai")
}
