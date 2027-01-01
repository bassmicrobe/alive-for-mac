// Mac-only: streaming gzip line reader/writer over system zlib. Upstream streams through
// GZipStream + StreamReader (AlsPatch.LineReader); one set can unpack to 177 MB of XML, so the
// patchers never hold the document in memory — only the current line and node.
import CZlib
import Foundation

/// Reads a (gzip or plain) file line by line; each line keeps its ending, so a copy can be
/// written byte for byte. A file that does not start with the gzip magic is read as plain XML,
/// like `Gzip.readMaybeGzip`.
final class GzipLineReader {
    private let handle: FileHandle
    private var stream = z_stream()
    private var inflating = false
    private var finished = false
    private var raw: Bool
    private var pending: [UInt8] = []
    private var pos = 0
    private var scan = 0
    private let chunk = 256 * 1024
    private var input = Data()
    private var inputOffset = 0
    private lazy var output = [UInt8](repeating: 0, count: chunk)
    private let maxLine: Int
    private let maxTotal: Int
    private var total = 0

    /// `maxLine` bounds one returned line, including its ending if present.
    /// `maxTotal` bounds the inflated bytes, including those read ahead.
    /// Both throw `GzipError.tooLarge`.
    init(path: String, maxLine: Int = 512 * 1024 * 1024, maxTotal: Int = Gzip.maxInflatedBytes) throws {
        self.maxLine = maxLine
        self.maxTotal = maxTotal
        guard let h = FileHandle(forReadingAtPath: path) else {
            throw CocoaError(.fileReadNoSuchFile, userInfo: [NSFilePathErrorKey: path])
        }
        handle = h
        let head = try h.read(upToCount: 2) ?? Data()
        try h.seek(toOffset: 0)
        raw = !(head.count == 2 && head[head.startIndex] == 0x1F && head[head.startIndex + 1] == 0x8B)
        if !raw {
            let rc = inflateInit2_(&stream, 15 + 16, ZLIB_VERSION, Int32(MemoryLayout<z_stream>.size))
            guard rc == Z_OK else { throw GzipError.initFailed(code: rc) }
            inflating = true
        }
    }

    deinit {
        if inflating { inflateEnd(&stream) }
        try? handle.close()
    }

    /// The next line with its `\n` (the last one may have none); nil at the end.
    func next() throws -> [UInt8]? {
        while true {
            if let nl = newline(from: scan) {
                guard nl + 1 - pos <= maxLine else { throw GzipError.tooLarge }
                let line = Array(pending[pos...nl])
                pos = nl + 1
                scan = pos
                return line
            }
            guard pending.count - pos <= maxLine else { throw GzipError.tooLarge }
            scan = pending.count
            if finished {
                guard pos < pending.count else { return nil }
                let rest = Array(pending[pos...])
                pending = []
                pos = 0
                scan = 0
                return rest
            }
            if pos > 0 {                       // compact once per chunk, not once per line
                pending.removeSubrange(0..<pos)
                scan -= pos
                pos = 0
            }
            try fill()
        }
    }

    private func newline(from: Int) -> Int? {
        guard from < pending.count else { return nil }
        return pending.withUnsafeBufferPointer { buf -> Int? in
            guard let hit = memchr(buf.baseAddress! + from, 0x0A, buf.count - from) else { return nil }
            return buf.baseAddress!.distance(to: hit.assumingMemoryBound(to: UInt8.self))
        }
    }

    /// Limit each refill by *output*: a single compressed block may hold many MB of short
    /// lines. Keep the unread input between calls, but never the borrowed zlib pointers.
    private func fill() throws {
        if raw {
            guard let data = try handle.read(upToCount: chunk), !data.isEmpty else {
                finished = true
                return
            }
            total += data.count
            guard total <= maxTotal else { throw GzipError.tooLarge }
            pending.append(contentsOf: data)
            return
        }
        if inputOffset == input.count {
            // Even at EOF, let zlib drain an exactly full output buffer. Without a complete
            // trailer it will eventually make no progress (Z_BUF_ERROR), a truncated file.
            input = try handle.read(upToCount: chunk) ?? Data()
            inputOffset = 0
        }
        let status = input.withUnsafeBytes { (src: UnsafeRawBufferPointer) in
            output.withUnsafeMutableBufferPointer { dst -> Int32 in
                let start = src.bindMemory(to: Bytef.self).baseAddress?.advanced(by: inputOffset)
                stream.next_in = UnsafeMutablePointer(mutating: start)
                stream.avail_in = uInt(src.count - inputOffset)
                stream.next_out = dst.baseAddress
                stream.avail_out = uInt(dst.count)
                defer { stream.next_in = nil; stream.next_out = nil }
                return inflate(&stream, Z_NO_FLUSH)
            }
        }
        guard status == Z_OK || status == Z_STREAM_END else { throw GzipError.corrupt(code: status) }
        inputOffset = input.count - Int(stream.avail_in)
        let produced = output.count - Int(stream.avail_out)
        total += produced
        guard total <= maxTotal else { throw GzipError.tooLarge }
        pending.append(contentsOf: output.prefix(produced))
        finished = status == Z_STREAM_END
    }
}

/// Writes lines/bytes through a gzip stream into a new file (never an existing one: the
/// patchers only create copies).
final class GzipLineWriter {
    private let handle: FileHandle
    private var stream = z_stream()
    private var open = true
    private var buffer: [UInt8] = []
    private let flushAt = 256 * 1024

    init(path: String) throws {
        // O_EXCL: never truncate or reuse what is already there — the file might be the
        // user's. A failed open is reported and nothing is removed by the caller.
        let fd = Darwin.open(path, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW, 0o644)
        guard fd >= 0 else {
            let code: CocoaError.Code = errno == EEXIST ? .fileWriteFileExists : .fileWriteUnknown
            throw CocoaError(code, userInfo: [NSFilePathErrorKey: path])
        }
        handle = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        let rc = deflateInit2_(&stream, 6, Z_DEFLATED, 31, 8, Z_DEFAULT_STRATEGY,
                               ZLIB_VERSION, Int32(MemoryLayout<z_stream>.size))
        guard rc == Z_OK else { throw GzipError.initFailed(code: rc) }
    }

    deinit {
        if open { deflateEnd(&stream); try? handle.close() }
    }

    func write(_ bytes: [UInt8]) throws {
        buffer.append(contentsOf: bytes)
        if buffer.count >= flushAt { try drain(final: false) }
    }

    func write(_ text: String) throws { try write(Array(text.utf8)) }

    /// Flushes the deflate stream and closes the file.
    func finish() throws {
        guard open else { return }
        try drain(final: true)
        deflateEnd(&stream)
        open = false
        try handle.close()
    }

    private func drain(final: Bool) throws {
        var input = buffer
        buffer = []
        var out = [UInt8](repeating: 0, count: flushAt)
        try input.withUnsafeMutableBufferPointer { inBuf in
            stream.next_in = inBuf.baseAddress
            stream.avail_in = uInt(inBuf.count)
            var status: Int32 = Z_OK
            repeat {
                status = out.withUnsafeMutableBufferPointer { o -> Int32 in
                    stream.next_out = o.baseAddress
                    stream.avail_out = uInt(o.count)
                    return deflate(&stream, final ? Z_FINISH : Z_NO_FLUSH)
                }
                guard status == Z_OK || status == Z_STREAM_END || status == Z_BUF_ERROR else {
                    throw GzipError.corrupt(code: status)
                }
                let produced = out.count - Int(stream.avail_out)
                if produced > 0 { try handle.write(contentsOf: Data(out[0..<produced])) }
            } while stream.avail_out == 0 || (final && status != Z_STREAM_END)
        }
    }
}

/// Byte-level substring search shared by the patchers.
enum ByteSearch {
    static func find(_ needle: [UInt8], in hay: [UInt8]) -> Int? {
        guard !needle.isEmpty, hay.count >= needle.count else { return nil }
        return hay.withUnsafeBufferPointer { h in
            needle.withUnsafeBufferPointer { n in
                memmem(h.baseAddress!, h.count, n.baseAddress!, n.count).map { h.baseAddress!.distance(to: $0.assumingMemoryBound(to: UInt8.self)) }
            }
        }
    }

    static func contains(_ needle: [UInt8], in hay: [UInt8]) -> Bool { find(needle, in: hay) != nil }
}
