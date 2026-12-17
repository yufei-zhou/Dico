import Foundation

public enum MDictError: LocalizedError, CustomStringConvertible {
    case io(String)
    case badHeader(String)
    case unsupported(String)
    case corrupt(String)

    public var description: String {
        switch self {
        case .io(let s): return "I/O: \(s)"
        case .badHeader(let s): return "Bad header: \(s)"
        case .unsupported(let s): return "Unsupported: \(s)"
        case .corrupt(let s): return "Corrupt: \(s)"
        }
    }

    public var errorDescription: String? { description }
}

public enum TextEncoding: String, Sendable {
    case utf8, utf16le, gb18030, big5

    var unitWidth: Int { self == .utf16le ? 2 : 1 }

    func decode(_ bytes: UnsafeRawBufferPointer) -> String {
        switch self {
        case .utf8:
            return String(decoding: bytes, as: UTF8.self)
        case .utf16le:
            let data = Data(bytes)
            return String(data: data, encoding: .utf16LittleEndian) ?? ""
        case .gb18030:
            let enc = CFStringConvertEncodingToNSStringEncoding(CFStringEncoding(CFStringEncodings.GB_18030_2000.rawValue))
            return String(data: Data(bytes), encoding: String.Encoding(rawValue: enc)) ?? ""
        case .big5:
            let enc = CFStringConvertEncodingToNSStringEncoding(CFStringEncoding(CFStringEncodings.big5.rawValue))
            return String(data: Data(bytes), encoding: String.Encoding(rawValue: enc)) ?? ""
        }
    }

    static func from(header value: String, isResource: Bool) -> TextEncoding {
        if isResource { return .utf16le }
        switch value.uppercased().replacingOccurrences(of: "-", with: "").replacingOccurrences(of: "_", with: "") {
        case "UTF16", "UTF16LE", "UNICODE": return .utf16le
        case "GBK", "GB2312", "GB18030", "CP936": return .gb18030
        case "BIG5", "BIG5HKSCS", "CP950": return .big5
        default: return .utf8
        }
    }
}

/// A read-only MDict (.mdx or .mdd) file, versions 1.x and 2.x.
/// The file is memory-mapped; records are decompressed on demand with a small block cache.
public final class MDictFile: @unchecked Sendable {
    public struct RecordBlock {
        public let fileOffset: Int
        public let compressedSize: Int
        public let decompressedOffset: Int
        public let decompressedSize: Int
    }

    public let url: URL
    public let isResource: Bool
    public let attributes: [String: String]
    public let version: Double
    public let encryption: Int
    public let encoding: TextEncoding
    public let entryCount: Int
    public private(set) var recordBlocks: [RecordBlock] = []
    public var totalRecordSize: Int { recordBlocks.last.map { $0.decompressedOffset + $0.decompressedSize } ?? 0 }

    let data: Data
    private let numberWidth: Int
    private let numKeyBlocks: Int
    private let keyBlockInfoOffset: Int
    private let keyBlockInfoSize: Int
    private let keyBlockInfoDecompressedSize: Int
    private let keyBlocksOffset: Int
    private let keyBlocksSize: Int
    private let recordSectionOffset: Int

    private let cacheLock = NSLock()
    private var blockCache: [Int: [UInt8]] = [:]
    private var blockCacheOrder: [Int] = []
    private let blockCacheLimit = 8

    public init(url: URL) throws {
        self.url = url
        self.isResource = url.pathExtension.lowercased() == "mdd"
        do {
            data = try Data(contentsOf: url, options: .alwaysMapped)
        } catch {
            throw MDictError.io("cannot open \(url.lastPathComponent): \(error.localizedDescription)")
        }
        guard data.count > 8 else { throw MDictError.badHeader("file too small") }

        // Header: 4-byte big-endian length, UTF-16LE XML, 4-byte adler32 (little-endian).
        let headerLength = Int(Self.readBE32(data, 0))
        guard headerLength > 0, headerLength < 1 << 24, 4 + headerLength + 4 <= data.count else {
            throw MDictError.badHeader("invalid header length \(headerLength)")
        }
        let headerData = data.subdata(in: 4..<(4 + headerLength))
        let headerText = (String(data: headerData, encoding: .utf16LittleEndian) ?? "")
            .trimmingCharacters(in: CharacterSet(charactersIn: "\u{0}"))
        let attrs = Self.parseAttributes(headerText)
        guard !attrs.isEmpty else { throw MDictError.badHeader("no attributes") }
        attributes = attrs

        let versionString = attrs["GeneratedByEngineVersion"] ?? attrs["RequiredEngineVersion"] ?? "2.0"
        version = Double(versionString.trimmingCharacters(in: .whitespaces)) ?? 2.0
        if version >= 3.0 { throw MDictError.unsupported("MDict \(versionString) format") }

        let enc = (attrs["Encrypted"] ?? "0").trimmingCharacters(in: .whitespaces)
        switch enc.lowercased() {
        case "", "no", "0": encryption = 0
        case "yes": encryption = 1
        default: encryption = Int(enc) ?? 0
        }
        if encryption & 1 != 0 {
            throw MDictError.unsupported("record encryption (needs a registration key)")
        }
        encoding = TextEncoding.from(header: attrs["Encoding"] ?? "", isResource: isResource)
        numberWidth = version >= 2.0 ? 8 : 4

        // Key section header.
        var pos = 4 + headerLength + 4
        let headerCount = version >= 2.0 ? 5 : 4
        guard pos + headerCount * numberWidth <= data.count else { throw MDictError.corrupt("truncated key header") }
        var nums: [Int] = []
        for _ in 0..<headerCount {
            nums.append(Self.readNumber(data, pos, width: numberWidth))
            pos += numberWidth
        }
        if version >= 2.0 {
            pos += 4 // adler32 of the key header
            numKeyBlocks = nums[0]
            entryCount = nums[1]
            keyBlockInfoDecompressedSize = nums[2]
            keyBlockInfoSize = nums[3]
            keyBlocksSize = nums[4]
        } else {
            numKeyBlocks = nums[0]
            entryCount = nums[1]
            keyBlockInfoSize = nums[2]
            keyBlockInfoDecompressedSize = nums[2]
            keyBlocksSize = nums[3]
        }
        keyBlockInfoOffset = pos
        keyBlocksOffset = keyBlockInfoOffset + keyBlockInfoSize
        recordSectionOffset = keyBlocksOffset + keyBlocksSize
        guard recordSectionOffset <= data.count else { throw MDictError.corrupt("key section exceeds file") }
        try readRecordBlockInfo()
    }

    // MARK: Header helpers

    static func parseAttributes(_ xml: String) -> [String: String] {
        var result: [String: String] = [:]
        let pattern = try! NSRegularExpression(pattern: #"([A-Za-z_][\w\-]*)\s*=\s*"([^"]*)""#, options: [])
        let ns = xml as NSString
        for m in pattern.matches(in: xml, range: NSRange(location: 0, length: ns.length)) {
            let k = ns.substring(with: m.range(at: 1))
            let v = ns.substring(with: m.range(at: 2))
            result[k] = decodeXMLEntities(v)
        }
        return result
    }

    static func decodeXMLEntities(_ s: String) -> String {
        guard s.contains("&") else { return s }
        return s.replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&apos;", with: "'")
            .replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&amp;", with: "&")
    }

    static func readBE32(_ d: Data, _ o: Int) -> UInt32 {
        d.withUnsafeBytes { (p: UnsafeRawBufferPointer) -> UInt32 in
            var v: UInt32 = 0
            for i in 0..<4 { v = (v << 8) | UInt32(p[o + i]) }
            return v
        }
    }

    static func readNumber(_ d: Data, _ o: Int, width: Int) -> Int {
        d.withUnsafeBytes { p in Self.readNumber(p, o, width: width) }
    }

    @inline(__always)
    static func readNumber(_ p: UnsafeRawBufferPointer, _ o: Int, width: Int) -> Int {
        var v: UInt64 = 0
        for i in 0..<width { v = v << 8 | UInt64(p[o + i]) }
        return Int(truncatingIfNeeded: v)
    }

    // MARK: Block decoding

    /// Decode one compressed block (8-byte header: type/encryption info LE, adler32 BE).
    private func decodeBlock(_ raw: UnsafeRawBufferPointer, decompressedSize: Int) throws -> [UInt8] {
        guard raw.count >= 8 else { throw MDictError.corrupt("block too small") }
        var info: UInt32 = 0
        for i in (0..<4).reversed() { info = (info << 8) | UInt32(raw[i]) }
        let compression = info & 0xF
        let encryptionMethod = (info >> 4) & 0xF
        let encryptionSize = Int((info >> 8) & 0xFF)
        func run(_ p: UnsafeRawBufferPointer) throws -> [UInt8] {
            switch compression {
            case 0: return Array(p)
            case 1: return try Codec.lzo1xDecompress(p, expectedSize: decompressedSize)
            case 2: return try Codec.zlibInflate(p, expectedSize: decompressedSize)
            default: throw MDictError.unsupported("compression type \(compression)")
            }
        }
        let payload = UnsafeRawBufferPointer(rebasing: raw[8...])
        guard encryptionMethod != 0 else { return try run(payload) }
        guard encryptionMethod == 1 else { throw MDictError.unsupported("block encryption \(encryptionMethod)") }
        var decrypted = Array(payload)
        let key = RIPEMD128.hash(Array(raw[4..<8]))
        let n = encryptionSize > 0 ? min(encryptionSize, decrypted.count) : decrypted.count
        var head = Array(decrypted[0..<n])
        MDictCrypto.fastDecrypt(&head, key: key)
        decrypted.replaceSubrange(0..<n, with: head)
        return try decrypted.withUnsafeBytes { try run($0) }
    }

    private struct KeyBlockInfo { let compressedSize: Int; let decompressedSize: Int; let entries: Int }

    private func readKeyBlockInfo() throws -> [KeyBlockInfo] {
        guard keyBlockInfoOffset + keyBlockInfoSize <= data.count else { throw MDictError.corrupt("truncated key info") }
        var info: [UInt8]
        if version >= 2.0 {
            var raw = data.withUnsafeBytes { Array($0[keyBlockInfoOffset..<(keyBlockInfoOffset + keyBlockInfoSize)]) }
            guard raw.count >= 8, raw[0] == 2, raw[1] == 0, raw[2] == 0, raw[3] == 0 else {
                throw MDictError.corrupt("unexpected key info compression")
            }
            if encryption & 2 != 0 {
                var body = Array(raw[8...])
                MDictCrypto.fastDecrypt(&body, key: MDictCrypto.keyInfoKey(checksum: Array(raw[4..<8])))
                raw.replaceSubrange(8..., with: body)
            }
            info = try raw.withUnsafeBytes { p in
                try Codec.zlibInflate(UnsafeRawBufferPointer(rebasing: p[8...]), expectedSize: keyBlockInfoDecompressedSize)
            }
        } else {
            info = data.withUnsafeBytes { Array($0[keyBlockInfoOffset..<(keyBlockInfoOffset + keyBlockInfoSize)]) }
        }

        var result: [KeyBlockInfo] = []
        result.reserveCapacity(numKeyBlocks)
        let w = numberWidth
        let sizeWidth = version >= 2.0 ? 2 : 1
        let term = version >= 2.0 ? 1 : 0
        let unit = encoding.unitWidth
        try info.withUnsafeBytes { p in
            var i = 0
            var total = 0
            while i < p.count {
                guard i + w + sizeWidth <= p.count else { throw MDictError.corrupt("key info overrun") }
                let entries = Self.readNumber(p, i, width: w); i += w
                let headSize = Self.readNumber(p, i, width: sizeWidth); i += sizeWidth
                i += (headSize + term) * unit
                guard i + sizeWidth <= p.count else { throw MDictError.corrupt("key info overrun") }
                let tailSize = Self.readNumber(p, i, width: sizeWidth); i += sizeWidth
                i += (tailSize + term) * unit
                guard i + 2 * w <= p.count else { throw MDictError.corrupt("key info overrun") }
                let comp = Self.readNumber(p, i, width: w); i += w
                let decomp = Self.readNumber(p, i, width: w); i += w
                result.append(KeyBlockInfo(compressedSize: comp, decompressedSize: decomp, entries: entries))
                total += entries
            }
            if total != entryCount { throw MDictError.corrupt("key info lists \(total) entries, header says \(entryCount)") }
        }
        return result
    }

    private func readRecordBlockInfo() throws {
        let w = numberWidth
        var pos = recordSectionOffset
        guard pos + 4 * w <= data.count else { throw MDictError.corrupt("truncated record header") }
        let numBlocks = Self.readNumber(data, pos, width: w); pos += w
        let entries = Self.readNumber(data, pos, width: w); pos += w
        let infoSize = Self.readNumber(data, pos, width: w); pos += w
        _ = Self.readNumber(data, pos, width: w); pos += w
        guard entries == entryCount else { throw MDictError.corrupt("record entries \(entries) != \(entryCount)") }
        guard infoSize == numBlocks * 2 * w, pos + infoSize <= data.count else { throw MDictError.corrupt("bad record info size") }
        var blocks: [RecordBlock] = []
        blocks.reserveCapacity(numBlocks)
        var fileOffset = pos + infoSize
        var decompOffset = 0
        data.withUnsafeBytes { p in
            var i = pos
            for _ in 0..<numBlocks {
                let comp = Self.readNumber(p, i, width: w); i += w
                let decomp = Self.readNumber(p, i, width: w); i += w
                blocks.append(RecordBlock(fileOffset: fileOffset, compressedSize: comp,
                                          decompressedOffset: decompOffset, decompressedSize: decomp))
                fileOffset += comp
                decompOffset += decomp
            }
        }
        guard fileOffset <= data.count else { throw MDictError.corrupt("record blocks exceed file size") }
        recordBlocks = blocks
    }

    // MARK: Keys

    /// Enumerate all keys in file order together with their record offsets.
    public func enumerateKeys(_ body: (_ key: String, _ recordOffset: Int) -> Void) throws {
        let infos = try readKeyBlockInfo()
        var fileOffset = keyBlocksOffset
        let w = numberWidth
        let unit = encoding.unitWidth
        for info in infos {
            guard fileOffset + info.compressedSize <= data.count else { throw MDictError.corrupt("key block exceeds file") }
            let block = try data.withUnsafeBytes { p in
                try decodeBlock(UnsafeRawBufferPointer(rebasing: p[fileOffset..<(fileOffset + info.compressedSize)]),
                                decompressedSize: info.decompressedSize)
            }
            fileOffset += info.compressedSize
            try block.withUnsafeBytes { p in
                var i = 0
                var count = 0
                while i + w <= p.count {
                    let offset = Self.readNumber(p, i, width: w)
                    i += w
                    var end = i
                    if unit == 2 {
                        while end + 1 < p.count, !(p[end] == 0 && p[end + 1] == 0) { end += 2 }
                    } else {
                        while end < p.count, p[end] != 0 { end += 1 }
                    }
                    let key = encoding.decode(UnsafeRawBufferPointer(rebasing: p[i..<min(end, p.count)]))
                    body(key.trimmingCharacters(in: .whitespacesAndNewlines), offset)
                    count += 1
                    i = end + unit
                }
                if count != info.entries { throw MDictError.corrupt("key block has \(count) keys, expected \(info.entries)") }
            }
        }
    }

    // MARK: Records

    private func blockIndex(containing offset: Int) -> Int? {
        var lo = 0, hi = recordBlocks.count - 1
        while lo <= hi {
            let mid = (lo + hi) / 2
            let b = recordBlocks[mid]
            if offset < b.decompressedOffset { hi = mid - 1 }
            else if offset >= b.decompressedOffset + b.decompressedSize { lo = mid + 1 }
            else { return mid }
        }
        return nil
    }

    private func decompressedBlock(_ index: Int) throws -> [UInt8] {
        cacheLock.lock()
        if let cached = blockCache[index] {
            if let pos = blockCacheOrder.firstIndex(of: index) { blockCacheOrder.remove(at: pos) }
            blockCacheOrder.append(index)
            cacheLock.unlock()
            return cached
        }
        cacheLock.unlock()
        let b = recordBlocks[index]
        let bytes = try data.withUnsafeBytes { p in
            try decodeBlock(UnsafeRawBufferPointer(rebasing: p[b.fileOffset..<(b.fileOffset + b.compressedSize)]),
                            decompressedSize: b.decompressedSize)
        }
        cacheLock.lock()
        blockCache[index] = bytes
        blockCacheOrder.append(index)
        if blockCacheOrder.count > blockCacheLimit {
            let evict = blockCacheOrder.removeFirst()
            blockCache[evict] = nil
        }
        cacheLock.unlock()
        return bytes
    }

    /// Raw record bytes starting at `offset` with the given length (clamped to the record area).
    public func recordData(offset: Int, length: Int) throws -> [UInt8] {
        guard length > 0, var index = blockIndex(containing: offset) else { return [] }
        var result: [UInt8] = []
        var remaining = length
        var cursor = offset
        while remaining > 0, index < recordBlocks.count {
            let block = try decompressedBlock(index)
            let b = recordBlocks[index]
            let start = cursor - b.decompressedOffset
            let take = min(remaining, block.count - start)
            if take <= 0 { break }
            result.append(contentsOf: block[start..<(start + take)])
            remaining -= take
            cursor += take
            index += 1
        }
        return result
    }

    /// Decoded text of an .mdx record (trailing NULs and whitespace removed).
    public func recordText(offset: Int, length: Int) throws -> String {
        let bytes = try recordData(offset: offset, length: length)
        var end = bytes.count
        if encoding == .utf16le {
            while end >= 2, bytes[end - 1] == 0, bytes[end - 2] == 0 { end -= 2 }
        } else {
            while end > 0, bytes[end - 1] == 0 { end -= 1 }
        }
        let text = bytes.withUnsafeBytes { encoding.decode(UnsafeRawBufferPointer(rebasing: $0[0..<end])) }
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// "&#x27;" and "&#39;" as the characters they stand for (a title is HTML: "Learner&#x27;s"), then the named ones.
    static func decodeHTMLEntities(_ s: String) -> String {
        guard s.contains("&") else { return s }
        var out = s
        if let re = try? NSRegularExpression(pattern: "&#(x[0-9A-Fa-f]{1,6}|[0-9]{1,7});") {
            let ns = out as NSString
            for m in re.matches(in: out, range: NSRange(location: 0, length: ns.length)).reversed() {
                let code = ns.substring(with: m.range(at: 1))
                let value = code.hasPrefix("x") ? UInt32(code.dropFirst(), radix: 16) : UInt32(code)
                guard let value, let scalar = Unicode.Scalar(value), value >= 32 else { continue }
                out = (out as NSString).replacingCharacters(in: m.range, with: String(Character(scalar)))
            }
        }
        return decodeXMLEntities(out.replacingOccurrences(of: "&nbsp;", with: " "))
    }

    /// Human-readable title: the header title unless it is a builder placeholder.
    public var title: String {
        let raw = Self.decodeHTMLEntities(attributes["Title"] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let placeholder = raw.isEmpty || raw.lowercased().hasPrefix("title (no html") || raw.contains("<")
        return placeholder ? url.deletingPathExtension().lastPathComponent : raw
    }
}
