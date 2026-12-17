import Foundation
import Compression

// MARK: - RIPEMD-128 (used by MDict to derive the key-index decryption key)

public enum RIPEMD128 {
    private static let r1: [Int] = [
        0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15,
        7, 4, 13, 1, 10, 6, 15, 3, 12, 0, 9, 5, 2, 14, 11, 8,
        3, 10, 14, 4, 9, 15, 8, 1, 2, 7, 0, 6, 13, 11, 5, 12,
        1, 9, 11, 10, 0, 8, 12, 4, 13, 3, 7, 15, 14, 5, 6, 2,
    ]
    private static let r2: [Int] = [
        5, 14, 7, 0, 9, 2, 11, 4, 13, 6, 15, 8, 1, 10, 3, 12,
        6, 11, 3, 7, 0, 13, 5, 10, 14, 15, 8, 12, 4, 9, 1, 2,
        15, 5, 1, 3, 7, 14, 6, 9, 11, 8, 12, 2, 10, 0, 4, 13,
        8, 6, 4, 1, 3, 11, 15, 0, 5, 12, 2, 13, 9, 7, 10, 14,
    ]
    private static let s1: [UInt32] = [
        11, 14, 15, 12, 5, 8, 7, 9, 11, 13, 14, 15, 6, 7, 9, 8,
        7, 6, 8, 13, 11, 9, 7, 15, 7, 12, 15, 9, 11, 7, 13, 12,
        11, 13, 6, 7, 14, 9, 13, 15, 14, 8, 13, 6, 5, 12, 7, 5,
        11, 12, 14, 15, 14, 15, 9, 8, 9, 14, 5, 6, 8, 6, 5, 12,
    ]
    private static let s2: [UInt32] = [
        8, 9, 9, 11, 13, 15, 15, 5, 7, 7, 8, 11, 14, 14, 12, 6,
        9, 13, 15, 7, 12, 8, 9, 11, 7, 7, 12, 7, 6, 15, 13, 11,
        9, 7, 15, 11, 8, 6, 6, 14, 12, 13, 5, 14, 13, 13, 7, 5,
        15, 5, 8, 11, 14, 14, 6, 14, 6, 9, 12, 9, 12, 5, 15, 8,
    ]
    private static let k1: [UInt32] = [0x0000_0000, 0x5A82_7999, 0x6ED9_EBA1, 0x8F1B_BCDC]
    private static let k2: [UInt32] = [0x50A2_8BE6, 0x5C4D_D124, 0x6D70_3EF3, 0x0000_0000]

    @inline(__always) private static func rol(_ x: UInt32, _ n: UInt32) -> UInt32 { (x << n) | (x >> (32 - n)) }

    @inline(__always) private static func f(_ j: Int, _ x: UInt32, _ y: UInt32, _ z: UInt32) -> UInt32 {
        switch j >> 4 {
        case 0: return x ^ y ^ z
        case 1: return (x & y) | (~x & z)
        case 2: return (x | ~y) ^ z
        default: return (x & z) | (y & ~z)
        }
    }

    public static func hash(_ message: [UInt8]) -> [UInt8] {
        var h: [UInt32] = [0x6745_2301, 0xEFCD_AB89, 0x98BA_DCFE, 0x1032_5476]
        var msg = message
        let bitLength = UInt64(message.count) &* 8
        msg.append(0x80)
        while msg.count % 64 != 56 { msg.append(0) }
        for i in 0..<8 { msg.append(UInt8((bitLength >> (8 * UInt64(i))) & 0xFF)) }

        var x = [UInt32](repeating: 0, count: 16)
        for chunk in stride(from: 0, to: msg.count, by: 64) {
            for i in 0..<16 {
                let b = chunk + i * 4
                x[i] = UInt32(msg[b]) | UInt32(msg[b + 1]) << 8 | UInt32(msg[b + 2]) << 16 | UInt32(msg[b + 3]) << 24
            }
            var (a1, b1, c1, d1) = (h[0], h[1], h[2], h[3])
            var (a2, b2, c2, d2) = (h[0], h[1], h[2], h[3])
            for j in 0..<64 {
                var t = rol(a1 &+ f(j, b1, c1, d1) &+ x[r1[j]] &+ k1[j >> 4], s1[j])
                a1 = d1; d1 = c1; c1 = b1; b1 = t
                t = rol(a2 &+ f(63 - j, b2, c2, d2) &+ x[r2[j]] &+ k2[j >> 4], s2[j])
                a2 = d2; d2 = c2; c2 = b2; b2 = t
            }
            let t = h[1] &+ c1 &+ d2
            h[1] = h[2] &+ d1 &+ a2
            h[2] = h[3] &+ a1 &+ b2
            h[3] = h[0] &+ b1 &+ c2
            h[0] = t
        }
        var out: [UInt8] = []
        out.reserveCapacity(16)
        for v in h { for i in 0..<4 { out.append(UInt8((v >> (8 * UInt32(i))) & 0xFF)) } }
        return out
    }
}

// MARK: - MDict "fast" decryption

enum MDictCrypto {
    /// MDict's nibble-swap XOR cipher (encryption method 1 / key-index encryption).
    static func fastDecrypt(_ data: inout [UInt8], key: [UInt8]) {
        var previous: UInt8 = 0x36
        let n = key.count
        for i in 0..<data.count {
            let b = data[i]
            var t = (b >> 4) | (b << 4)
            t = t ^ previous ^ UInt8(truncatingIfNeeded: i) ^ key[i % n]
            previous = b
            data[i] = t
        }
    }

    /// Key used for the encrypted key-block-info section: ripemd128(checksum bytes + 0x3695 little-endian).
    static func keyInfoKey(checksum: [UInt8]) -> [UInt8] {
        RIPEMD128.hash(checksum + [0x95, 0x36, 0x00, 0x00])
    }
}

// MARK: - Checksums and decompression

enum Codec {
    static func adler32(_ bytes: UnsafeRawBufferPointer) -> UInt32 {
        var a: UInt32 = 1, b: UInt32 = 0
        let mod: UInt32 = 65521
        var i = 0
        let n = bytes.count
        while i < n {
            let end = min(i + 5552, n)
            while i < end {
                a &+= UInt32(bytes[i]); b &+= a; i += 1
            }
            a %= mod; b %= mod
        }
        return (b << 16) | a
    }

    static func adler32(_ data: [UInt8]) -> UInt32 { data.withUnsafeBytes { adler32($0) } }

    /// Inflate a zlib stream (2-byte header + deflate + adler32) whose decompressed size is known.
    static func zlibInflate(_ src: UnsafeRawBufferPointer, expectedSize: Int) throws -> [UInt8] {
        guard src.count >= 2 else { throw MDictError.corrupt("zlib stream too short") }
        if expectedSize == 0 { return [] }
        var out = [UInt8](repeating: 0, count: expectedSize)
        let written = out.withUnsafeMutableBytes { dst -> Int in
            compression_decode_buffer(dst.baseAddress!.assumingMemoryBound(to: UInt8.self), expectedSize,
                                      src.baseAddress!.advanced(by: 2).assumingMemoryBound(to: UInt8.self), src.count - 2,
                                      nil, COMPRESSION_ZLIB)
        }
        guard written == expectedSize else {
            throw MDictError.corrupt("zlib inflate produced \(written) of \(expectedSize) bytes")
        }
        return out
    }

    /// Deflate into a zlib stream (used by the test fixture writer).
    public static func zlibDeflate(_ input: [UInt8]) -> [UInt8] {
        var out = [UInt8](repeating: 0, count: input.count + 1024)
        let n = input.withUnsafeBytes { src -> Int in
            out.withUnsafeMutableBytes { dst in
                compression_encode_buffer(dst.baseAddress!.assumingMemoryBound(to: UInt8.self), dst.count,
                                          src.baseAddress!.assumingMemoryBound(to: UInt8.self), input.count,
                                          nil, COMPRESSION_ZLIB)
            }
        }
        var result: [UInt8] = [0x78, 0x9C]
        result += out[0..<n]
        let ad = adler32(input)
        result += [UInt8(ad >> 24), UInt8((ad >> 16) & 0xFF), UInt8((ad >> 8) & 0xFF), UInt8(ad & 0xFF)]
        return result
    }

    /// LZO1X decompression (port of minilzo's lzo1x_decompress_safe).
    static func lzo1xDecompress(_ src: UnsafeRawBufferPointer, expectedSize: Int) throws -> [UInt8] {
        var out = [UInt8]()
        out.reserveCapacity(expectedSize)
        let ip = src
        var i = 0
        let n = ip.count
        func need(_ k: Int) throws { if i + k > n { throw MDictError.corrupt("lzo: input overrun") } }
        func copyMatch(distance: Int, length: Int) throws {
            let start = out.count - distance
            guard start >= 0, distance > 0 else { throw MDictError.corrupt("lzo: lookbehind overrun") }
            for k in 0..<length { out.append(out[start + k]) }
        }
        func copyLiterals(_ count: Int) throws {
            try need(count)
            out.append(contentsOf: UnsafeRawBufferPointer(rebasing: ip[i..<(i + count)]))
            i += count
        }

        enum State { case literalRun, firstLiteralRun, match, matchNext }
        var t = 0
        var state = State.literalRun

        try need(1)
        if ip[i] > 17 {
            t = Int(ip[i]) - 17; i += 1
            if t < 4 {
                state = .matchNext
            } else {
                try copyLiterals(t)
                state = .firstLiteralRun
            }
        }

        while true {
            switch state {
            case .literalRun:
                try need(1)
                t = Int(ip[i]); i += 1
                if t >= 16 { state = .match; continue }
                if t == 0 {
                    try need(1)
                    while ip[i] == 0 { t += 255; i += 1; try need(1) }
                    t += 15 + Int(ip[i]); i += 1
                }
                try copyLiterals(t + 3)
                state = .firstLiteralRun

            case .firstLiteralRun:
                try need(1)
                t = Int(ip[i]); i += 1
                if t >= 16 { state = .match; continue }
                try need(1)
                let dist = 1 + 0x0800 + (t >> 2) + (Int(ip[i]) << 2); i += 1
                try copyMatch(distance: dist, length: 3)
                // match_done
                t = Int(ip[i - 2]) & 3
                if t == 0 { state = .literalRun } else { state = .matchNext }

            case .match:
                var dist = 0
                var length = 0
                if t >= 64 {                                   // M2
                    try need(1)
                    dist = 1 + ((t >> 2) & 7) + (Int(ip[i]) << 3); i += 1
                    length = (t >> 5) + 1
                } else if t >= 32 {                            // M3
                    t &= 31
                    if t == 0 {
                        try need(1)
                        while ip[i] == 0 { t += 255; i += 1; try need(1) }
                        t += 31 + Int(ip[i]); i += 1
                    }
                    try need(2)
                    dist = 1 + (Int(ip[i]) >> 2) + (Int(ip[i + 1]) << 6); i += 2
                    length = t + 2
                } else if t >= 16 {                            // M4
                    var d = (t & 8) << 11
                    t &= 7
                    if t == 0 {
                        try need(1)
                        while ip[i] == 0 { t += 255; i += 1; try need(1) }
                        t += 7 + Int(ip[i]); i += 1
                    }
                    try need(2)
                    d += (Int(ip[i]) >> 2) + (Int(ip[i + 1]) << 6); i += 2
                    if d == 0 {                                // end of stream
                        guard out.count == expectedSize else {
                            throw MDictError.corrupt("lzo: produced \(out.count) of \(expectedSize) bytes")
                        }
                        return out
                    }
                    dist = d + 0x4000
                    length = t + 2
                } else {                                       // M1
                    try need(1)
                    dist = 1 + (t >> 2) + (Int(ip[i]) << 2); i += 1
                    length = 2
                }
                try copyMatch(distance: dist, length: length)
                t = Int(ip[i - 2]) & 3
                state = t == 0 ? .literalRun : .matchNext

            case .matchNext:
                try copyLiterals(t)
                try need(1)
                t = Int(ip[i]); i += 1
                state = .match
            }
            if out.count > expectedSize { throw MDictError.corrupt("lzo: output overrun") }
        }
    }
}
