// Port of src/Diag.cs: a log of one run, alive.log in the data folder.
import Foundation

/// The program is portable and depends on someone else's machine; every caught error is
/// written here so that "it does not scan anything" comes with something to go on. One file,
/// truncated at each start — what is needed is exactly the run that broke. Log text is English.
public enum Diag {
    private static let gate = NSLock()
    private static var logPath: String?
    private static var log: FileHandle?

    public static var currentLogPath: String? { gate.lock(); defer { gate.unlock() }; return logPath }
    public static func defaultLogPath(dir: String = AppHome.path) -> String { AppHome.file("alive.log", in: dir) }

    /// Truncates the log and writes the environment snapshot.
    public static func start(dir: String = AppHome.path) {
        gate.lock()
        try? log?.close()
        log = nil
        logPath = nil
        let path = defaultLogPath(dir: dir)
        if (try? AppHome.ensure(dir)) != nil, let handle = openLog(path) {
            log = handle
            logPath = path
        }
        gate.unlock()
        append(snapshot())
    }

    // Inspect the opened descriptor before truncating it. Keep it for this run, so
    // later writes cannot be redirected by swapping the directory entry.
    private static func openLog(_ path: String) -> FileHandle? {
        let fd = open(path, O_WRONLY | O_CREAT | O_APPEND | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC, 0o600)
        guard fd >= 0 else { return nil }
        var st = stat()
        guard fstat(fd, &st) == 0, st.st_mode & S_IFMT == S_IFREG, st.st_nlink == 1,
              ftruncate(fd, 0) == 0 else {
            close(fd)
            return nil
        }
        return FileHandle(fileDescriptor: fd, closeOnDealloc: true)
    }

    public static func stop() {
        gate.lock(); defer { gate.unlock() }
        try? log?.close()
        log = nil
        logPath = nil
    }

    public static func info(_ text: String) { append(stamp() + "  " + text) }
    public static func warn(_ text: String) { append(stamp() + "  WARN " + text) }

    /// `fail("scan root", error)`.
    public static func fail(_ context: String, _ error: Error?) {
        let detail = error.map { String(describing: $0) } ?? "unknown error"
        append(stamp() + "  " + context + " FAILED: " + detail)
    }

    private static let clockFormatter = formatter("HH:mm:ss")
    private static func stamp() -> String { clockFormatter.string(from: Date()) }

    private static func formatter(_ pattern: String) -> DateFormatter {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = pattern
        return f
    }

    /// The home folder is written as `~`: a log gets attached to bug reports, and the user name
    /// inside every path is nobody's business but the owner's.
    private static let homePattern = pathPattern(NSHomeDirectory())

    private static func pathPattern(_ home: String) -> NSRegularExpression? {
        guard home.count > 1 else { return nil }
        let base = home.hasSuffix("/") ? String(home.dropLast()) : home
        // Whole path components only: "/Users/jane" must not eat into "/Users/janedoe".
        let pattern = NSRegularExpression.escapedPattern(for: base) + "(?![^/\\s\"'),:;\\]])"
        return try? NSRegularExpression(pattern: pattern)
    }

    static func redacted(_ text: String, home: String? = nil) -> String {
        let pattern = home.map(pathPattern) ?? homePattern
        guard let re = pattern else { return text }
        return re.stringByReplacingMatches(in: text, range: NSRange(text.startIndex..., in: text),
                                           withTemplate: "~")
    }

    private static func append(_ text: String) {
        gate.lock(); defer { gate.unlock() }
        guard let log else { return }
        try? log.write(contentsOf: Data((redacted(text) + "\n").utf8))
    }

    /// Everything worth knowing about someone else's machine, in one piece.
    public static func snapshot(env: LiveEnvironment? = nil) -> String {
        let pi = ProcessInfo.processInfo
        let e = env ?? LiveEnvironment.detect()
        let lines = [
            "Alive for Mac   " + formatter("yyyy-MM-dd HH:mm:ss").string(from: Date()),
            "macOS      " + pi.operatingSystemVersionString,
            "cpus       \(pi.activeProcessorCount)",
            "Live       " + (e.installDir.isEmpty ? "not found" : e.installDir),
            "prefs      " + (e.newestPrefsFolder ?? "not found"),
            "library    " + e.userLibrary,
        ]
        return lines.joined(separator: "\n")
    }
}
