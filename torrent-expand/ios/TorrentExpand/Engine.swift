// TorrentExpand engine: bencode, torrent metadata, trackers (HTTP/UDP),
// DHT (BEP 5), PEX (BEP 10/11),
// peer wire protocol over POSIX sockets, piece verification, resume state,
// and a small ZIP reader. Platform independent (Foundation + Darwin) so the
// same file compiles for iOS and for the macOS CLI test harness.
import Foundation
import CryptoKit
import Compression
#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif

// MARK: - Small helpers

func sha1(_ data: Data) -> Data { Data(Insecure.SHA1.hash(data: data)) }

extension Data {
    var hexString: String { map { String(format: "%02x", $0) }.joined() }
    func be32(at offset: Int) -> UInt32 {
        (UInt32(self[offset]) << 24) | (UInt32(self[offset + 1]) << 16)
            | (UInt32(self[offset + 2]) << 8) | UInt32(self[offset + 3])
    }
    func be16(at offset: Int) -> UInt16 {
        (UInt16(self[offset]) << 8) | UInt16(self[offset + 1])
    }
}

func be32Data(_ v: UInt32) -> Data {
    Data([UInt8((v >> 24) & 0xff), UInt8((v >> 16) & 0xff),
          UInt8((v >> 8) & 0xff), UInt8(v & 0xff)])
}
func be64Data(_ v: UInt64) -> Data {
    var d = Data()
    for i in stride(from: 56, through: 0, by: -8) { d.append(UInt8((v >> UInt64(i)) & 0xff)) }
    return d
}

struct TorrentError: Error, CustomStringConvertible {
    var description: String
    init(_ s: String) { description = s }
}

// MARK: - Bencode

enum BValue {
    case int(Int64)
    case bytes(Data)
    case list([BValue])
    case dict([(String, BValue)])

    subscript(key: String) -> BValue? {
        if case .dict(let pairs) = self {
            for (k, v) in pairs where k == key { return v }
        }
        return nil
    }
    var intValue: Int64? { if case .int(let v) = self { return v }; return nil }
    var bytesValue: Data? { if case .bytes(let v) = self { return v }; return nil }
    var stringValue: String? {
        guard let d = bytesValue else { return nil }
        return String(data: d, encoding: .utf8)
    }
    var listValue: [BValue]? { if case .list(let v) = self { return v }; return nil }
}

final class BencodeParser {
    let data: Data
    var pos: Int = 0
    init(_ data: Data) { self.data = data }

    func parse() throws -> BValue {
        let v = try parseValue()
        return v
    }

    func parseValue() throws -> BValue {
        guard pos < data.count else { throw TorrentError("bencode: 途中で終わっています") }
        let c = data[pos]
        switch c {
        case UInt8(ascii: "i"):
            pos += 1
            guard let end = data[pos...].firstIndex(of: UInt8(ascii: "e")) else {
                throw TorrentError("bencode: 整数が閉じていません")
            }
            let s = String(decoding: data[pos..<end], as: UTF8.self)
            guard let v = Int64(s) else { throw TorrentError("bencode: 整数が不正です") }
            pos = end + 1
            return .int(v)
        case UInt8(ascii: "l"):
            pos += 1
            var items: [BValue] = []
            while pos < data.count && data[pos] != UInt8(ascii: "e") {
                items.append(try parseValue())
            }
            guard pos < data.count else { throw TorrentError("bencode: リストが閉じていません") }
            pos += 1
            return .list(items)
        case UInt8(ascii: "d"):
            pos += 1
            var pairs: [(String, BValue)] = []
            while pos < data.count && data[pos] != UInt8(ascii: "e") {
                let k = try parseValue()
                guard let ks = k.stringValue else { throw TorrentError("bencode: キーが文字列ではありません") }
                let v = try parseValue()
                pairs.append((ks, v))
            }
            guard pos < data.count else { throw TorrentError("bencode: 辞書が閉じていません") }
            pos += 1
            return .dict(pairs)
        case UInt8(ascii: "0")...UInt8(ascii: "9"):
            guard let colon = data[pos...].firstIndex(of: UInt8(ascii: ":")) else {
                throw TorrentError("bencode: 文字列長が不正です")
            }
            let s = String(decoding: data[pos..<colon], as: UTF8.self)
            guard let len = Int(s), len >= 0 else { throw TorrentError("bencode: 文字列長が不正です") }
            let start = colon + 1
            guard start + len <= data.count else { throw TorrentError("bencode: 文字列が途中で終わっています") }
            pos = start + len
            return .bytes(data.subdata(in: start..<(start + len)))
        default:
            throw TorrentError("bencode: 不正な文字です")
        }
    }
}

func bencodeEncode(_ v: BValue) -> Data {
    var out = Data()
    switch v {
    case .int(let n):
        out.append(Data("i\(n)e".utf8))
    case .bytes(let d):
        out.append(Data("\(d.count):".utf8)); out.append(d)
    case .list(let items):
        out.append(Data("l".utf8))
        for i in items { out.append(bencodeEncode(i)) }
        out.append(Data("e".utf8))
    case .dict(let pairs):
        out.append(Data("d".utf8))
        for (k, val) in pairs.sorted(by: { $0.0 < $1.0 }) {
            out.append(bencodeEncode(.bytes(Data(k.utf8))))
            out.append(bencodeEncode(val))
        }
        out.append(Data("e".utf8))
    }
    return out
}

// MARK: - Torrent metadata

struct TorrentFileEntry {
    var components: [String]   // sanitized relative path components
    var length: Int64
    var offset: Int64          // global offset in the piece stream
    var displayPath: String { components.joined(separator: "/") }
}

struct TorrentMeta {
    var name: String
    var pieceLength: Int64
    var pieceHashes: [Data]
    var files: [TorrentFileEntry]
    var totalLength: Int64
    var trackers: [String]
    var infoHash: Data
    var isPrivate: Bool
    var pieceCount: Int { pieceHashes.count }
    func pieceSize(_ index: Int) -> Int64 {
        if index == pieceCount - 1 {
            return totalLength - Int64(index) * pieceLength
        }
        return pieceLength
    }
}

func sanitizeComponent(_ s: String) -> String {
    var t = s.replacingOccurrences(of: "/", with: "_")
        .replacingOccurrences(of: "\\", with: "_")
        .trimmingCharacters(in: .whitespaces)
    if t.isEmpty || t == "." || t == ".." { t = "_" }
    return t
}

func parseTorrent(_ data: Data) throws -> TorrentMeta {
    // Parse the top-level dict manually so we can capture the raw byte
    // range of the "info" value for the infohash.
    let parser = BencodeParser(data)
    guard parser.pos < data.count, data[parser.pos] == UInt8(ascii: "d") else {
        throw TorrentError("torrentファイルの形式が不正です")
    }
    parser.pos += 1
    var top: [(String, BValue)] = []
    var infoRaw: Data? = nil
    while parser.pos < data.count && data[parser.pos] != UInt8(ascii: "e") {
        let k = try parser.parseValue()
        guard let ks = k.stringValue else { throw TorrentError("torrentファイルの形式が不正です") }
        let start = parser.pos
        let v = try parser.parseValue()
        if ks == "info" { infoRaw = data.subdata(in: start..<parser.pos) }
        top.append((ks, v))
    }
    let root = BValue.dict(top)
    guard let info = root["info"], let raw = infoRaw else {
        throw TorrentError("info辞書がありません")
    }
    let infoHash = sha1(raw)
    guard let nameRaw = info["name"]?.stringValue, !nameRaw.isEmpty else {
        throw TorrentError("名前がありません")
    }
    let name = sanitizeComponent(nameRaw)
    guard let pieceLength = info["piece length"]?.intValue, pieceLength > 0 else {
        throw TorrentError("ピース長が不正です")
    }
    guard let piecesData = info["pieces"]?.bytesValue, piecesData.count % 20 == 0,
          !piecesData.isEmpty else {
        throw TorrentError("ピースハッシュが不正です")
    }
    var hashes: [Data] = []
    for i in stride(from: 0, to: piecesData.count, by: 20) {
        hashes.append(piecesData.subdata(in: i..<(i + 20)))
    }
    var files: [TorrentFileEntry] = []
    var offset: Int64 = 0
    if let length = info["length"]?.intValue {
        files.append(TorrentFileEntry(components: [name], length: length, offset: 0))
        offset = length
    } else if let list = info["files"]?.listValue {
        for f in list {
            guard let len = f["length"]?.intValue,
                  let pathList = f["path"]?.listValue, !pathList.isEmpty else { continue }
            var comps = [name]
            for c in pathList {
                if let s = c.stringValue { comps.append(sanitizeComponent(s)) }
            }
            if comps.count < 2 { continue }
            files.append(TorrentFileEntry(components: comps, length: len, offset: offset))
            offset += len
        }
    }
    guard !files.isEmpty, offset > 0 else { throw TorrentError("ファイル情報がありません") }
    let expectedPieces = Int((offset + pieceLength - 1) / pieceLength)
    guard hashes.count == expectedPieces else {
        throw TorrentError("ピース数が合いません (\(hashes.count) != \(expectedPieces))")
    }
    var trackers: [String] = []
    if let announce = root["announce"]?.stringValue, !announce.isEmpty {
        trackers.append(announce)
    }
    if let tiers = root["announce-list"]?.listValue {
        for tier in tiers {
            if let urls = tier.listValue {
                for u in urls {
                    if let s = u.stringValue, !s.isEmpty, !trackers.contains(s) {
                        trackers.append(s)
                    }
                }
            } else if let s = tier.stringValue, !trackers.contains(s) {
                trackers.append(s)
            }
        }
    }
    let isPrivate = (info["private"]?.intValue ?? 0) == 1
    return TorrentMeta(name: name, pieceLength: pieceLength, pieceHashes: hashes,
                       files: files, totalLength: offset, trackers: trackers,
                       infoHash: infoHash, isPrivate: isPrivate)
}

// MARK: - ZIP reader (stored + deflate)

struct ZipEntry {
    var name: String
    var method: UInt16
    var compressedSize: Int64
    var uncompressedSize: Int64
    var localHeaderOffset: Int64
    var isDirectory: Bool { name.hasSuffix("/") }
}

func zipEntries(_ data: Data) throws -> [ZipEntry] {
    // Find End Of Central Directory (search last 64KB + 22).
    let searchStart = max(0, data.count - 65557)
    var eocd = -1
    var i = data.count - 22
    while i >= searchStart {
        if data[i] == 0x50 && data[i + 1] == 0x4b && data[i + 2] == 0x05 && data[i + 3] == 0x06 {
            eocd = i; break
        }
        i -= 1
    }
    guard eocd >= 0 else { throw TorrentError("ZIP形式ではありません") }
    func le16(_ o: Int) -> Int { Int(data[o]) | (Int(data[o + 1]) << 8) }
    func le32(_ o: Int) -> Int64 {
        Int64(data[o]) | (Int64(data[o + 1]) << 8) | (Int64(data[o + 2]) << 16) | (Int64(data[o + 3]) << 24)
    }
    var cdOffset = le32(eocd + 16)
    var count = le16(eocd + 10)
    // ZIP64 EOCD locator/record if needed.
    if cdOffset == 0xFFFFFFFF || count == 0xFFFF {
        let loc = eocd - 20
        if loc >= 0 && data[loc] == 0x50 && data[loc + 1] == 0x4b && data[loc + 2] == 0x06 && data[loc + 3] == 0x07 {
            let rec = Int(le32(loc + 8))
            if rec + 56 <= data.count {
                func le64(_ o: Int) -> Int64 {
                    var v: Int64 = 0
                    for k in 0..<8 { v |= Int64(data[o + k]) << Int64(8 * k) }
                    return v
                }
                count = Int(le64(rec + 32))
                cdOffset = le64(rec + 48)
            }
        }
    }
    var entries: [ZipEntry] = []
    var p = Int(cdOffset)
    for _ in 0..<count {
        guard p + 46 <= data.count,
              data[p] == 0x50, data[p + 1] == 0x4b, data[p + 2] == 0x01, data[p + 3] == 0x02 else { break }
        let method = UInt16(le16(p + 10))
        var comp = le32(p + 20)
        var uncomp = le32(p + 24)
        let nameLen = le16(p + 28)
        let extraLen = le16(p + 30)
        let commentLen = le16(p + 32)
        var localOff = le32(p + 42)
        guard p + 46 + nameLen + extraLen + commentLen <= data.count else { break }
        let nameData = data.subdata(in: (p + 46)..<(p + 46 + nameLen))
        let name = String(data: nameData, encoding: .utf8)
            ?? String(decoding: nameData, as: UTF8.self)
        // ZIP64 extra field (0x0001): uncompressed, compressed, offset in order.
        if uncomp == 0xFFFFFFFF || comp == 0xFFFFFFFF || localOff == 0xFFFFFFFF {
            var e = p + 46 + nameLen
            let eEnd = e + extraLen
            while e + 4 <= eEnd {
                let tag = le16(e); let size = le16(e + 2)
                if tag == 0x0001 {
                    var q = e + 4
                    func next64() -> Int64 {
                        var v: Int64 = 0
                        for k in 0..<8 { v |= Int64(data[q + k]) << Int64(8 * k) }
                        q += 8; return v
                    }
                    if uncomp == 0xFFFFFFFF { uncomp = next64() }
                    if comp == 0xFFFFFFFF { comp = next64() }
                    if localOff == 0xFFFFFFFF { localOff = next64() }
                }
                e += 4 + size
            }
        }
        entries.append(ZipEntry(name: name, method: method, compressedSize: comp,
                                uncompressedSize: uncomp, localHeaderOffset: localOff))
        p += 46 + nameLen + extraLen + commentLen
    }
    return entries
}

func inflateRaw(_ src: Data, expectedSize: Int) throws -> Data {
    if expectedSize == 0 { return Data() }
    var dst = Data(count: expectedSize)
    let written: Int = dst.withUnsafeMutableBytes { dstPtr in
        src.withUnsafeBytes { srcPtr in
            compression_decode_buffer(
                dstPtr.bindMemory(to: UInt8.self).baseAddress!, expectedSize,
                srcPtr.bindMemory(to: UInt8.self).baseAddress!, src.count,
                nil, COMPRESSION_ZLIB)
        }
    }
    guard written == expectedSize else {
        throw TorrentError("deflate展開に失敗しました (\(written)/\(expectedSize))")
    }
    return dst
}

/// Extract a zip/ipa file into destDir. Returns extracted file count.
@discardableResult
func extractZip(at zipURL: URL, to destDir: URL) throws -> Int {
    let data = try Data(contentsOf: zipURL, options: [.mappedIfSafe])
    let entries = try zipEntries(data)
    let fm = FileManager.default
    try fm.createDirectory(at: destDir, withIntermediateDirectories: true)
    var count = 0
    for entry in entries {
        let comps = entry.name.split(separator: "/").map { sanitizeComponent(String($0)) }
        if comps.isEmpty { continue }
        var dest = destDir
        for c in comps { dest.appendPathComponent(c) }
        if entry.isDirectory {
            try fm.createDirectory(at: dest, withIntermediateDirectories: true)
            continue
        }
        let p = Int(entry.localHeaderOffset)
        guard p + 30 <= data.count, data[p] == 0x50, data[p + 1] == 0x4b,
              data[p + 2] == 0x03, data[p + 3] == 0x04 else {
            throw TorrentError("ZIPローカルヘッダが不正です: \(entry.name)")
        }
        let nameLen = Int(data[p + 26]) | (Int(data[p + 27]) << 8)
        let extraLen = Int(data[p + 28]) | (Int(data[p + 29]) << 8)
        let start = p + 30 + nameLen + extraLen
        let end = start + Int(entry.compressedSize)
        guard end <= data.count else { throw TorrentError("ZIPデータが途中で終わっています") }
        let compData = data.subdata(in: start..<end)
        let out: Data
        switch entry.method {
        case 0: out = compData
        case 8: out = try inflateRaw(compData, expectedSize: Int(entry.uncompressedSize))
        default: throw TorrentError("未対応のZIP圧縮方式です (method \(entry.method)): \(entry.name)")
        }
        try fm.createDirectory(at: dest.deletingLastPathComponent(),
                               withIntermediateDirectories: true)
        try out.write(to: dest)
        count += 1
    }
    return count
}

// MARK: - POSIX socket helpers

struct PeerAddress: Hashable {
    var ip: String
    var port: UInt16
    var key: String { "\(ip):\(port)" }
}

/// Resolve host/port and connect (TCP) with timeout. Returns fd or -1.
func tcpConnect(host: String, port: UInt16, timeoutSec: Int32) -> Int32 {
    var hints = addrinfo()
    hints.ai_family = AF_UNSPEC
    hints.ai_socktype = SOCK_STREAM
    hints.ai_protocol = IPPROTO_TCP
    var res: UnsafeMutablePointer<addrinfo>? = nil
    let rc = getaddrinfo(host, String(port), &hints, &res)
    guard rc == 0, let first = res else { return -1 }
    defer { freeaddrinfo(res) }
    var node: UnsafeMutablePointer<addrinfo>? = first
    while let cur = node {
        let fd = socket(cur.pointee.ai_family, cur.pointee.ai_socktype, cur.pointee.ai_protocol)
        if fd >= 0 {
            var one: Int32 = 1
            setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &one, socklen_t(MemoryLayout<Int32>.size))
            let flags = fcntl(fd, F_GETFL, 0)
            _ = fcntl(fd, F_SETFL, flags | O_NONBLOCK)
            let c = connect(fd, cur.pointee.ai_addr, cur.pointee.ai_addrlen)
            if c == 0 {
                _ = fcntl(fd, F_SETFL, flags)
                return fd
            }
            if errno == EINPROGRESS {
                var pfd = pollfd(fd: fd, events: Int16(POLLOUT), revents: 0)
                let pr = poll(&pfd, 1, timeoutSec * 1000)
                if pr > 0 {
                    var err: Int32 = 0
                    var len = socklen_t(MemoryLayout<Int32>.size)
                    getsockopt(fd, SOL_SOCKET, SO_ERROR, &err, &len)
                    if err == 0 {
                        _ = fcntl(fd, F_SETFL, flags)
                        return fd
                    }
                }
            }
            close(fd)
        }
        node = cur.pointee.ai_next
    }
    return -1
}

func sockSendAll(_ fd: Int32, _ data: Data) -> Bool {
    var sent = 0
    return data.withUnsafeBytes { raw -> Bool in
        let base = raw.bindMemory(to: UInt8.self).baseAddress!
        while sent < data.count {
            let n = send(fd, base + sent, data.count - sent, 0)
            if n <= 0 {
                if errno == EINTR { continue }
                return false
            }
            sent += n
        }
        return true
    }
}

/// Receive exactly count bytes. Returns nil on close/error/timeout.
func sockRecvExact(_ fd: Int32, _ count: Int) -> Data? {
    if count == 0 { return Data() }
    var buf = Data(count: count)
    var got = 0
    let ok: Bool = buf.withUnsafeMutableBytes { raw -> Bool in
        let base = raw.bindMemory(to: UInt8.self).baseAddress!
        while got < count {
            let n = recv(fd, base + got, count - got, 0)
            if n == 0 { return false }
            if n < 0 {
                if errno == EINTR { continue }
                return false
            }
            got += n
        }
        return true
    }
    return ok ? buf : nil
}

func setRecvTimeout(_ fd: Int32, seconds: Int) {
    var tv = timeval(tv_sec: seconds, tv_usec: 0)
    setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))
    setsockopt(fd, SOL_SOCKET, SO_SNDTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))
}

// MARK: - Trackers

struct TrackerResult {
    var peers: [PeerAddress] = []
    var interval: Int = 1800
    var error: String? = nil
    var tracker: String = ""
    var detail: String = ""   // human readable per-tracker state for the UI
}

struct TrackerStatus {
    var tracker: String
    var host: String
    var state: String
    var peers: Int = 0
}

func trackerHost(_ tracker: String) -> String {
    if let comps = URLComponents(string: tracker), let host = comps.host {
        if let port = comps.port { return "\(host):\(port)" }
        return host
    }
    return tracker
}

/// Percent-encode raw bytes for a tracker query. Only ASCII unreserved
/// characters (A-Z a-z 0-9 - _ . ~) may pass through; every other byte
/// (including high bytes such as 0xAA/0xB5/0xC0..0xFF, which Unicode
/// would call "letters") must become %XX or info_hash/peer_id break.
func percentEncodeBytes(_ data: Data) -> String {
    var s = ""
    s.reserveCapacity(data.count * 3)
    for b in data {
        let unreserved = (b >= 0x41 && b <= 0x5A)   // A-Z
            || (b >= 0x61 && b <= 0x7A)             // a-z
            || (b >= 0x30 && b <= 0x39)             // 0-9
            || b == 0x2D || b == 0x5F || b == 0x2E || b == 0x7E  // - _ . ~
        if unreserved {
            s.append(Character(UnicodeScalar(b)))
        } else {
            s += String(format: "%%%02X", b)
        }
    }
    return s
}

/// First bytes of a response as printable text, for error diagnostics.
func responseSnippet(_ data: Data, maxLen: Int = 60) -> String {
    if data.isEmpty { return "(空の応答)" }
    let head = data.prefix(maxLen)
    var out = ""
    for b in head {
        if b >= 0x20 && b < 0x7F {
            out.append(Character(UnicodeScalar(b)))
        } else if b == 0x0A || b == 0x0D || b == 0x09 {
            out.append(" ")
        } else {
            out += String(format: "\\x%02X", b)
        }
    }
    return out.trimmingCharacters(in: .whitespaces)
}

/// Inflate a gzip body (some trackers send one without Content-Encoding).
func inflateGzip(_ data: Data) -> Data? {
    guard data.count > 18, data[0] == 0x1F, data[1] == 0x8B, data[2] == 8 else { return nil }
    let flags = data[3]
    var pos = 10
    if flags & 0x04 != 0 {  // FEXTRA
        guard pos + 2 <= data.count else { return nil }
        let xlen = Int(data[pos]) | (Int(data[pos + 1]) << 8)
        pos += 2 + xlen
    }
    if flags & 0x08 != 0 {  // FNAME
        while pos < data.count && data[pos] != 0 { pos += 1 }
        pos += 1
    }
    if flags & 0x10 != 0 {  // FCOMMENT
        while pos < data.count && data[pos] != 0 { pos += 1 }
        pos += 1
    }
    if flags & 0x02 != 0 { pos += 2 }  // FHCRC
    guard pos < data.count - 8 else { return nil }
    let isize = Int(data[data.count - 4]) | (Int(data[data.count - 3]) << 8)
        | (Int(data[data.count - 2]) << 16) | (Int(data[data.count - 1]) << 24)
    guard isize > 0, isize <= 16 * 1024 * 1024 else { return nil }
    let deflate = data.subdata(in: pos..<(data.count - 8))
    return try? inflateRaw(deflate, expectedSize: isize)
}

/// Parse a tracker response body, tolerating gzip, a BOM and leading
/// whitespace. Returns nil when it is not bencode at all.
func parseTrackerBody(_ data: Data) -> BValue? {
    var body = data
    if body.count >= 2, body[0] == 0x1F, body[1] == 0x8B {
        guard let inflated = inflateGzip(body) else { return nil }
        body = inflated
    }
    var start = 0
    if body.count >= 3, body[0] == 0xEF, body[1] == 0xBB, body[2] == 0xBF { start = 3 }
    while start < body.count,
          body[start] == 0x20 || body[start] == 0x09 || body[start] == 0x0A || body[start] == 0x0D {
        start += 1
    }
    guard start < body.count else { return nil }
    return try? BencodeParser(body.subdata(in: start..<body.count)).parse()
}

func httpAnnounce(tracker: String, meta: TorrentMeta, peerId: Data,
                  uploaded: Int64, downloaded: Int64, left: Int64,
                  event: String, port: UInt16 = 6881,
                  completion: @escaping (TrackerResult) -> Void) {
    var result = TrackerResult()
    result.tracker = tracker
    var urlStr = tracker
    urlStr += tracker.contains("?") ? "&" : "?"
    urlStr += "info_hash=\(percentEncodeBytes(meta.infoHash))"
    urlStr += "&peer_id=\(percentEncodeBytes(peerId))"
    urlStr += "&port=\(port)&uploaded=\(uploaded)&downloaded=\(downloaded)&left=\(left)"
    urlStr += "&compact=1&numwant=50"
    if !event.isEmpty { urlStr += "&event=\(event)" }
    guard let url = URL(string: urlStr) else {
        result.error = "トラッカーURLが不正です"
        result.detail = result.error!
        completion(result); return
    }
    var req = URLRequest(url: url)
    req.timeoutInterval = 20
    req.setValue("TorrentExpand/1.1.0", forHTTPHeaderField: "User-Agent")
    req.setValue("gzip", forHTTPHeaderField: "Accept-Encoding")
    URLSession.shared.dataTask(with: req) { data, response, error in
        var result = TrackerResult()
        result.tracker = tracker
        let httpCode = (response as? HTTPURLResponse)?.statusCode
        if let error = error {
            result.error = error.localizedDescription
            result.detail = "接続失敗: \(error.localizedDescription)"
            completion(result); return
        }
        guard let data = data else {
            result.error = "トラッカー応答が空です (HTTP \(httpCode ?? 0))"
            result.detail = result.error!
            completion(result); return
        }
        guard let root = parseTrackerBody(data) else {
            result.error = "トラッカー応答が読めません (HTTP \(httpCode ?? 0)): \(responseSnippet(data))"
            result.detail = result.error!
            completion(result); return
        }
        if let failure = root["failure reason"]?.stringValue {
            result.error = failure
            result.detail = "failure: \(failure)"
            completion(result); return
        }
        if let warning = root["warning message"]?.stringValue {
            result.detail = "warning: \(warning)"
        }
        if let iv = root["interval"]?.intValue { result.interval = Int(iv) }
        if let peersData = root["peers"]?.bytesValue {
            var i = 0
            while i + 6 <= peersData.count {
                let ip = "\(peersData[i]).\(peersData[i+1]).\(peersData[i+2]).\(peersData[i+3])"
                let peerPort = peersData.be16(at: i + 4)
                if peerPort > 0 { result.peers.append(PeerAddress(ip: ip, port: peerPort)) }
                i += 6
            }
        } else if let list = root["peers"]?.listValue {
            for p in list {
                if let ip = p["ip"]?.stringValue, let peerPort = p["port"]?.intValue, peerPort > 0 {
                    result.peers.append(PeerAddress(ip: ip, port: UInt16(peerPort)))
                }
            }
        }
        if let peers6 = root["peers6"]?.bytesValue {
            var i = 0
            while i + 18 <= peers6.count {
                var addr = in6_addr()
                peers6.withUnsafeBytes { raw in
                    memcpy(&addr, raw.baseAddress! + i, 16)
                }
                var buf = [CChar](repeating: 0, count: Int(INET6_ADDRSTRLEN))
                inet_ntop(AF_INET6, &addr, &buf, socklen_t(INET6_ADDRSTRLEN))
                let ip = String(cString: buf)
                let peerPort = peers6.be16(at: i + 16)
                if peerPort > 0 && !ip.isEmpty {
                    result.peers.append(PeerAddress(ip: ip, port: peerPort))
                }
                i += 18
            }
        }
        let okDetail = "ピア\(result.peers.count)件 (HTTP \(httpCode ?? 200))"
        result.detail = result.detail.isEmpty ? okDetail : "\(okDetail) / \(result.detail)"
        completion(result)
    }.resume()
}

/// UDP tracker announce (BEP 15). Blocking; call on a background queue.
func udpAnnounce(tracker: String, meta: TorrentMeta, peerId: Data,
                 uploaded: Int64, downloaded: Int64, left: Int64,
                 event: String, port listenPort: UInt16 = 6881) -> TrackerResult {
    var result = TrackerResult()
    result.tracker = tracker
    guard let comps = URLComponents(string: tracker), let host = comps.host else {
        result.error = "UDPトラッカーURLが不正です"; result.detail = result.error!; return result
    }
    let port = UInt16(comps.port ?? 80)
    var hints = addrinfo()
    hints.ai_family = AF_INET
    hints.ai_socktype = SOCK_DGRAM
    hints.ai_protocol = IPPROTO_UDP
    var res: UnsafeMutablePointer<addrinfo>? = nil
    guard getaddrinfo(host, String(port), &hints, &res) == 0, let addr = res else {
        result.error = "UDPトラッカーの名前解決に失敗"; result.detail = result.error!; return result
    }
    defer { freeaddrinfo(res) }
    let fd = socket(addr.pointee.ai_family, SOCK_DGRAM, IPPROTO_UDP)
    guard fd >= 0 else { result.error = "UDPソケット作成失敗"; result.detail = result.error!; return result }
    defer { close(fd) }
    setRecvTimeout(fd, seconds: 6)
    if connect(fd, addr.pointee.ai_addr, addr.pointee.ai_addrlen) != 0 {
        result.error = "UDP接続失敗"; result.detail = result.error!; return result
    }
    func transact(_ packet: Data, expectAction: UInt32) -> Data? {
        for _ in 0..<2 {
            if !sockSendAll(fd, packet) { return nil }
            var buf = Data(count: 65536)
            let n: Int = buf.withUnsafeMutableBytes { raw in
                recv(fd, raw.baseAddress!, 65536, 0)
            }
            if n >= 8 {
                let resp = buf.subdata(in: 0..<n)
                if resp.be32(at: 0) == expectAction { return resp }
                if resp.be32(at: 0) == 3 { return resp } // error
            }
        }
        return nil
    }
    let tx1 = UInt32.random(in: 0...UInt32.max)
    var connectPacket = be64Data(0x41727101980)
    connectPacket.append(be32Data(0))
    connectPacket.append(be32Data(tx1))
    guard let connectResp = transact(connectPacket, expectAction: 0),
          connectResp.count >= 16 else {
        result.error = "UDPトラッカー応答なし"; result.detail = result.error!; return result
    }
    if connectResp.be32(at: 0) == 3 {
        result.error = String(decoding: connectResp.subdata(in: 8..<connectResp.count), as: UTF8.self); result.detail = result.error!
        return result
    }
    let connId = connectResp.subdata(in: 8..<16)
    let tx2 = UInt32.random(in: 0...UInt32.max)
    var packet = connId
    packet.append(be32Data(1))            // action: announce
    packet.append(be32Data(tx2))
    packet.append(meta.infoHash)
    packet.append(peerId)
    packet.append(be64Data(UInt64(bitPattern: downloaded)))
    packet.append(be64Data(UInt64(bitPattern: left)))
    packet.append(be64Data(UInt64(bitPattern: uploaded)))
    let eventCode: UInt32 = event == "completed" ? 1 : (event == "started" ? 2 : (event == "stopped" ? 3 : 0))
    packet.append(be32Data(eventCode))
    packet.append(be32Data(0))            // IP (0 = default)
    packet.append(be32Data(UInt32.random(in: 0...UInt32.max))) // key
    packet.append(be32Data(UInt32(bitPattern: -1)))             // numwant
    packet.append(Data([UInt8(listenPort >> 8), UInt8(listenPort & 0xFF)]))
    guard let resp = transact(packet, expectAction: 1), resp.count >= 20 else {
        result.error = "UDP announce応答なし"; result.detail = result.error!; return result
    }
    if resp.be32(at: 0) == 3 {
        result.error = String(decoding: resp.subdata(in: 8..<resp.count), as: UTF8.self); result.detail = result.error!
        return result
    }
    result.interval = Int(resp.be32(at: 8))
    var i = 20
    while i + 6 <= resp.count {
        let ip = "\(resp[i]).\(resp[i+1]).\(resp[i+2]).\(resp[i+3])"
        let p = resp.be16(at: i + 4)
        if p > 0 { result.peers.append(PeerAddress(ip: ip, port: p)) }
        i += 6
    }
    result.detail = "ピア\(result.peers.count)件 (UDP)"
    return result
}

// MARK: - DHT (BEP 5)

struct DHTNodeInfo {
    var id: Data          // 20 bytes (may be empty for bootstrap pseudo-nodes)
    var ip: String
    var port: UInt16
    var key: String { "\(ip):\(port)" }
}

func parseCompactPeers(_ data: Data) -> [PeerAddress] {
    var out: [PeerAddress] = []
    var i = 0
    while i + 6 <= data.count {
        let ip = "\(data[i]).\(data[i+1]).\(data[i+2]).\(data[i+3])"
        let port = data.be16(at: i + 4)
        if port > 0 { out.append(PeerAddress(ip: ip, port: port)) }
        i += 6
    }
    return out
}

func parseCompactNodes(_ data: Data) -> [DHTNodeInfo] {
    var out: [DHTNodeInfo] = []
    var i = 0
    while i + 26 <= data.count {
        let id = data.subdata(in: i..<(i + 20))
        let ip = "\(data[i+20]).\(data[i+21]).\(data[i+22]).\(data[i+23])"
        let port = data.be16(at: i + 24)
        if port > 0 { out.append(DHTNodeInfo(id: id, ip: ip, port: port)) }
        i += 26
    }
    return out
}

func compactPeerData(_ ip: String, _ port: UInt16) -> Data? {
    var addr = in_addr()
    guard inet_pton(AF_INET, ip, &addr) == 1 else { return nil }
    var d = Data(count: 6)
    d.withUnsafeMutableBytes { raw in
        memcpy(raw.baseAddress!, &addr, 4)
    }
    d[4] = UInt8(port >> 8)
    d[5] = UInt8(port & 0xFF)
    return d
}

/// True when a is closer to target than b (XOR distance). Empty ids sort last.
func dhtCloser(_ a: Data, _ b: Data, target: Data) -> Bool {
    if a.count != 20 { return false }
    if b.count != 20 { return true }
    for i in 0..<20 {
        let da = a[i] ^ target[i]
        let db = b[i] ^ target[i]
        if da != db { return da < db }
    }
    return false
}

let defaultDHTBootstrap: [(String, UInt16)] = [
    ("router.bittorrent.com", 6881),
    ("dht.transmissionbt.com", 6881),
    ("router.utorrent.com", 6881),
    ("dht.libtorrent.org", 25401),
]

/// Minimal mainline DHT client: bootstrap, iterative get_peers,
/// announce_peer, and answering ping/find_node/get_peers/announce_peer.
final class DHTClient {
    let infoHash: Data
    let nodeId: Data
    let bootstrap: [(String, UInt16)]
    var listenPortProvider: () -> UInt16 = { 6881 }
    var onPeers: (([PeerAddress]) -> Void)? = nil
    var onStatus: ((String) -> Void)? = nil

    private let lock = NSLock()
    private var fd: Int32 = -1
    private var running = false
    private var nodes: [String: DHTNodeInfo] = [:]
    private var pending: [String: (BValue?, DHTNodeInfo) -> Void] = [:]
    private var announcedPeers: [String: [PeerAddress]] = [:]  // infohash hex -> peers
    private var tokenSecret = Data((0..<16).map { _ in UInt8.random(in: 0...255) })
    private(set) var peersFoundTotal = 0
    private var searching = false

    init(infoHash: Data, bootstrap: [(String, UInt16)]) {
        self.infoHash = infoHash
        self.bootstrap = bootstrap
        self.nodeId = Data((0..<20).map { _ in UInt8.random(in: 0...255) })
    }

    var nodeCount: Int {
        lock.lock(); defer { lock.unlock() }
        return nodes.count
    }

    func start() {
        lock.lock()
        if running { lock.unlock(); return }
        let sock = socket(AF_INET, SOCK_DGRAM, IPPROTO_UDP)
        guard sock >= 0 else { lock.unlock(); return }
        var addr = sockaddr_in()
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_port = 0
        addr.sin_addr.s_addr = INADDR_ANY.bigEndian
        let bound = withUnsafePointer(to: &addr) { ptr in
            ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                bind(sock, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        guard bound == 0 else { close(sock); lock.unlock(); return }
        fd = sock
        running = true
        lock.unlock()
        setRecvTimeout(sock, seconds: 2)
        DispatchQueue.global(qos: .utility).async { [weak self] in
            self?.recvLoop()
        }
    }

    func stop() {
        lock.lock()
        running = false
        let sock = fd
        fd = -1
        pending.removeAll()
        lock.unlock()
        if sock >= 0 { shutdown(sock, SHUT_RDWR); close(sock) }
    }

    private var isRunning: Bool {
        lock.lock(); defer { lock.unlock() }
        return running
    }

    // MARK: wire helpers

    private func sendPacket(_ packet: Data, to ip: String, port: UInt16) {
        lock.lock(); let sock = fd; lock.unlock()
        guard sock >= 0 else { return }
        var addr = sockaddr_in()
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_port = port.bigEndian
        guard inet_pton(AF_INET, ip, &addr.sin_addr) == 1 else { return }
        packet.withUnsafeBytes { raw in
            withUnsafePointer(to: &addr) { ptr in
                ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sa in
                    _ = sendto(sock, raw.baseAddress!, packet.count, 0, sa,
                               socklen_t(MemoryLayout<sockaddr_in>.size))
                }
            }
        }
    }

    @discardableResult
    private func sendQuery(to node: DHTNodeInfo, method: String,
                           args: [(String, BValue)],
                           completion: ((BValue?, DHTNodeInfo) -> Void)?) -> String {
        let tid = Data([UInt8.random(in: 0...255), UInt8.random(in: 0...255)])
        let tidKey = tid.hexString + "@" + node.key
        if let completion = completion {
            lock.lock(); pending[tidKey] = completion; lock.unlock()
        }
        var allArgs: [(String, BValue)] = [("id", .bytes(nodeId))]
        allArgs.append(contentsOf: args)
        let msg = BValue.dict([
            ("t", .bytes(tid)),
            ("y", .bytes(Data("q".utf8))),
            ("q", .bytes(Data(method.utf8))),
            ("a", .dict(allArgs)),
        ])
        sendPacket(bencodeEncode(msg), to: node.ip, port: node.port)
        return tidKey
    }

    private func sendResponse(to ip: String, port: UInt16, tid: Data,
                              values: [(String, BValue)]) {
        var all: [(String, BValue)] = [("id", .bytes(nodeId))]
        all.append(contentsOf: values)
        let msg = BValue.dict([
            ("t", .bytes(tid)),
            ("y", .bytes(Data("r".utf8))),
            ("r", .dict(all)),
        ])
        sendPacket(bencodeEncode(msg), to: ip, port: port)
    }

    private func remember(_ node: DHTNodeInfo) {
        guard node.id.count == 20, node.port > 0 else { return }
        lock.lock()
        nodes[node.key] = node
        if nodes.count > 300 {
            // Keep the 200 closest to our infohash.
            let sorted = nodes.values.sorted { dhtCloser($0.id, $1.id, target: infoHash) }
            nodes = Dictionary(uniqueKeysWithValues: sorted.prefix(200).map { ($0.key, $0) })
        }
        lock.unlock()
    }

    private func closestNodes(to target: Data, count: Int) -> [DHTNodeInfo] {
        lock.lock(); defer { lock.unlock() }
        return Array(nodes.values
            .sorted { dhtCloser($0.id, $1.id, target: target) }
            .prefix(count))
    }

    private func resolveBootstrap() -> [DHTNodeInfo] {
        var out: [DHTNodeInfo] = []
        for (host, port) in bootstrap {
            // Literal IPv4?
            var addr = in_addr()
            if inet_pton(AF_INET, host, &addr) == 1 {
                out.append(DHTNodeInfo(id: Data(), ip: host, port: port))
                continue
            }
            var hints = addrinfo()
            hints.ai_family = AF_INET
            hints.ai_socktype = SOCK_DGRAM
            hints.ai_protocol = IPPROTO_UDP
            var res: UnsafeMutablePointer<addrinfo>? = nil
            guard getaddrinfo(host, String(port), &hints, &res) == 0, let first = res else { continue }
            var node: UnsafeMutablePointer<addrinfo>? = first
            var added = 0
            while let cur = node, added < 2 {
                if let sa = cur.pointee.ai_addr {
                    var sin = sockaddr_in()
                    memcpy(&sin, sa, MemoryLayout<sockaddr_in>.size)
                    var buf = [CChar](repeating: 0, count: Int(INET_ADDRSTRLEN))
                    var inAddr = sin.sin_addr
                    inet_ntop(AF_INET, &inAddr, &buf, socklen_t(INET_ADDRSTRLEN))
                    let ip = String(cString: buf)
                    if !ip.isEmpty {
                        out.append(DHTNodeInfo(id: Data(), ip: ip, port: port))
                        added += 1
                    }
                }
                node = cur.pointee.ai_next
            }
            freeaddrinfo(res)
        }
        return out
    }

    // MARK: receive loop

    private func recvLoop() {
        while isRunning {
            lock.lock(); let sock = fd; lock.unlock()
            guard sock >= 0 else { break }
            var buf = Data(count: 65536)
            var src = sockaddr_storage()
            var srcLen = socklen_t(MemoryLayout<sockaddr_storage>.size)
            let n: Int = buf.withUnsafeMutableBytes { raw in
                withUnsafeMutablePointer(to: &src) { ptr in
                    ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sa in
                        recvfrom(sock, raw.baseAddress!, 65536, 0, sa, &srcLen)
                    }
                }
            }
            if n <= 0 { continue }
            var sin = sockaddr_in()
            memcpy(&sin, &src, MemoryLayout<sockaddr_in>.size)
            var ipBuf = [CChar](repeating: 0, count: Int(INET_ADDRSTRLEN))
            var inAddr = sin.sin_addr
            inet_ntop(AF_INET, &inAddr, &ipBuf, socklen_t(INET_ADDRSTRLEN))
            let srcIP = String(cString: ipBuf)
            let srcPort = UInt16(bigEndian: sin.sin_port)
            guard !srcIP.isEmpty, srcPort > 0 else { continue }
            let packet = buf.subdata(in: 0..<n)
            guard let root = try? BencodeParser(packet).parse() else { continue }
            handle(root: root, srcIP: srcIP, srcPort: srcPort)
        }
    }

    private func handle(root: BValue, srcIP: String, srcPort: UInt16) {
        let y = root["y"]?.stringValue ?? ""
        let tid = root["t"]?.bytesValue ?? Data()
        if y == "r" || y == "e" {
            let key = tid.hexString + "@\(srcIP):\(srcPort)"
            lock.lock()
            let completion = pending.removeValue(forKey: key)
            lock.unlock()
            if let r = root["r"], let rid = r["id"]?.bytesValue {
                remember(DHTNodeInfo(id: rid, ip: srcIP, port: srcPort))
            }
            if let nodesData = root["r"]?["nodes"]?.bytesValue {
                for node in parseCompactNodes(nodesData) { remember(node) }
            }
            completion?(y == "r" ? root["r"] : nil,
                        DHTNodeInfo(id: root["r"]?["id"]?.bytesValue ?? Data(),
                                    ip: srcIP, port: srcPort))
            return
        }
        guard y == "q", let query = root["q"]?.stringValue,
              let args = root["a"] else { return }
        if let qid = args["id"]?.bytesValue {
            remember(DHTNodeInfo(id: qid, ip: srcIP, port: srcPort))
        }
        switch query {
        case "ping":
            sendResponse(to: srcIP, port: srcPort, tid: tid, values: [])
        case "find_node":
            let target = args["target"]?.bytesValue ?? nodeId
            sendResponse(to: srcIP, port: srcPort, tid: tid,
                         values: [("nodes", .bytes(compactNodes(closestNodes(to: target, count: 8))))])
        case "get_peers":
            let hash = args["info_hash"]?.bytesValue ?? infoHash
            let token = makeToken(ip: srcIP)
            lock.lock()
            let stored = announcedPeers[hash.hexString] ?? []
            lock.unlock()
            if !stored.isEmpty {
                let values = stored.compactMap { compactPeerData($0.ip, $0.port) }
                    .map { BValue.bytes($0) }
                sendResponse(to: srcIP, port: srcPort, tid: tid,
                             values: [("token", .bytes(token)), ("values", .list(values))])
            } else {
                sendResponse(to: srcIP, port: srcPort, tid: tid,
                             values: [("token", .bytes(token)),
                                      ("nodes", .bytes(compactNodes(closestNodes(to: hash, count: 8))))])
            }
        case "announce_peer":
            let hash = args["info_hash"]?.bytesValue ?? infoHash
            let implied = (args["implied_port"]?.intValue ?? 0) != 0
            let announcedPort = implied ? srcPort : UInt16(args["port"]?.intValue ?? 0)
            if announcedPort > 0 {
                lock.lock()
                var list = announcedPeers[hash.hexString] ?? []
                let addr = PeerAddress(ip: srcIP, port: announcedPort)
                if !list.contains(addr) { list.append(addr) }
                announcedPeers[hash.hexString] = Array(list.suffix(100))
                lock.unlock()
                if hash == infoHash { onPeers?([addr]) }
            }
            sendResponse(to: srcIP, port: srcPort, tid: tid, values: [])
        default:
            break
        }
    }

    private func compactNodes(_ list: [DHTNodeInfo]) -> Data {
        var out = Data()
        for node in list where node.id.count == 20 {
            if let peer = compactPeerData(node.ip, node.port) {
                out.append(node.id)
                out.append(peer)
            }
        }
        return out
    }

    private func makeToken(ip: String) -> Data {
        var material = Data(ip.utf8)
        material.append(tokenSecret)
        return sha1(material).prefix(8)
    }

    func searchAsync() {
        DispatchQueue.global(qos: .utility).async { [weak self] in
            self?.search()
        }
    }

    // MARK: iterative get_peers search (blocking; call on a background queue)

    func search() {
        lock.lock()
        if searching || !running { lock.unlock(); return }
        searching = true
        lock.unlock()
        defer {
            lock.lock(); searching = false; lock.unlock()
        }
        onStatus?("DHTでピアを探索中…（ノード\(nodeCount)件）")
        var candidates: [String: DHTNodeInfo] = [:]
        for node in closestNodes(to: infoHash, count: 32) { candidates[node.key] = node }
        if candidates.isEmpty {
            for node in resolveBootstrap() { candidates[node.key] = node }
        }
        var queried = Set<String>()
        var tokens: [(DHTNodeInfo, Data)] = []
        var foundPeers: [String: PeerAddress] = [:]
        let collectLock = NSLock()
        var rounds = 0
        while isRunning && rounds < 10 && foundPeers.count < 50 {
            rounds += 1
            let sorted = candidates.values
                .filter { !queried.contains($0.key) }
                .sorted { dhtCloser($0.id, $1.id, target: infoHash) }
            if sorted.isEmpty { break }
            // Stop once we have queried the 8 closest known nodes and
            // nothing closer is left unqueried.
            let batch = Array(sorted.prefix(3))
            let semaphore = DispatchSemaphore(value: 0)
            var pendingKeys: [String] = []
            for node in batch {
                queried.insert(node.key)
                let key = sendQuery(to: node, method: "get_peers",
                                    args: [("info_hash", .bytes(infoHash))]) { [weak self] response, from in
                    guard let self = self else { semaphore.signal(); return }
                    collectLock.lock()
                    if let response = response {
                        if let token = response["token"]?.bytesValue {
                            tokens.append((from, token))
                        }
                        if let values = response["values"]?.listValue {
                            for v in values {
                                if let data = v.bytesValue {
                                    for peer in parseCompactPeers(data) {
                                        foundPeers[peer.key] = peer
                                    }
                                }
                            }
                        }
                        if let nodesData = response["nodes"]?.bytesValue {
                            for n in parseCompactNodes(nodesData) {
                                candidates[n.key] = n
                            }
                        }
                    }
                    collectLock.unlock()
                    semaphore.signal()
                }
                pendingKeys.append(key)
            }
            // Wait for the batch (up to ~4s total).
            let deadline = Date().addingTimeInterval(4)
            for _ in batch {
                let remain = deadline.timeIntervalSinceNow
                if remain <= 0 { break }
                _ = semaphore.wait(timeout: .now() + remain)
            }
            lock.lock()
            for key in pendingKeys { pending.removeValue(forKey: key) }
            lock.unlock()
            collectLock.lock(); collectLock.unlock()  // sync with late callbacks
            if !foundPeers.isEmpty && queried.count >= 8 { break }
        }
        collectLock.lock()
        let peers = Array(foundPeers.values)
        let tokenCopy = tokens
        collectLock.unlock()
        if !peers.isEmpty {
            lock.lock(); peersFoundTotal += peers.count; lock.unlock()
            onPeers?(peers)
        }
        // announce_peer to the closest nodes that gave us a token.
        let announceTargets = tokenCopy
            .sorted { dhtCloser($0.0.id, $1.0.id, target: infoHash) }
            .prefix(8)
        for (node, token) in announceTargets {
            sendQuery(to: node, method: "announce_peer",
                      args: [("info_hash", .bytes(infoHash)),
                             ("port", .int(Int64(listenPortProvider()))),
                             ("token", .bytes(token)),
                             ("implied_port", .int(0))],
                      completion: nil)
        }
        onStatus?("DHT: ノード\(nodeCount)件・今回ピア\(peers.count)件")
    }
}


// MARK: - Torrent engine

struct EngineSnapshot {
    var progress: Double = 0
    var downloaded: Int64 = 0
    var total: Int64 = 0
    var uploaded: Int64 = 0
    var speedBps: Double = 0
    var peerCount: Int = 0
    var status: String = "停止中"
    var isComplete: Bool = false
    var isRunning: Bool = false
    var etaSeconds: Double? = nil
    var trackerStatuses: [TrackerStatus] = []
    var dhtStatus: String = ""
    var nextAnnounceSeconds: Int? = nil
    var dhtPeersFound: Int = 0
    var pexPeersReceived: Int = 0
}

struct BlockKey: Hashable {
    var piece: Int
    var begin: Int
}

final class PeerConn {
    let address: PeerAddress
    var fd: Int32 = -1
    var bitfield: [Bool]
    var chokedByPeer = true
    var connected = false
    var dead = false
    var inFlight: Set<BlockKey> = []
    var lastRecv = Date()
    var lastSend = Date()
    var supportsExtensions = false
    var pexExtId: Int? = nil   // id this peer expects for ut_pex messages
    let sendLock = NSLock()
    init(address: PeerAddress, pieceCount: Int) {
        self.address = address
        self.bitfield = [Bool](repeating: false, count: pieceCount)
    }
    func send(_ data: Data) -> Bool {
        sendLock.lock()
        defer { sendLock.unlock() }
        if fd < 0 { return false }
        let ok = sockSendAll(fd, data)
        if ok { lastSend = Date() }
        return ok
    }
    func sendMessage(id: UInt8, payload: Data = Data()) -> Bool {
        var msg = be32Data(UInt32(1 + payload.count))
        msg.append(id)
        msg.append(payload)
        return send(msg)
    }
}

final class TorrentEngine {
    let meta: TorrentMeta
    let dataDir: URL          // files are written under here (meta name included)
    let stateFile: URL
    let peerId: Data
    private let lock = NSLock()
    private var completed: [Bool]
    private var peers: [String: PeerConn] = [:]
    private var deadPeers: [String: Date] = [:]
    private var pieceBlocks: [Int: [Int: Data]] = [:]
    private var requestedBy: [BlockKey: (peer: String, at: Date)] = [:]
    private(set) var running = false
    private var statusText = "停止中"
    private var uploadedBytes: Int64 = 0
    private var payloadReceived: Int64 = 0
    private var speedSamples: [(Date, Int64)] = []
    private var lastAnnounce = Date.distantPast
    private var announceInterval = 1800
    private var announcedStarted = false
    private var timer: DispatchSourceTimer? = nil
    private var trackerStatusMap: [String: TrackerStatus] = [:]
    private var dht: DHTClient? = nil
    private var dhtStatusText = ""
    private var dhtPeersFound = 0
    private var pexPeersReceived = 0
    private var lastDHTSearch = Date.distantPast
    private var lastPEXSend = Date.distantPast
    private var listenFd: Int32 = -1
    private(set) var listenPort: UInt16 = 6881
    let dhtBootstrap: [(String, UInt16)]
    var onChange: (() -> Void)? = nil
    let maxPeers = 30
    let blockSize = 16384
    let pipelineDepth = 8

    init(meta: TorrentMeta, dataDir: URL, stateFile: URL,
         dhtBootstrap: [(String, UInt16)] = defaultDHTBootstrap) {
        self.meta = meta
        self.dataDir = dataDir
        self.stateFile = stateFile
        self.dhtBootstrap = dhtBootstrap
        var pid = Data("-TE1100-".utf8)
        while pid.count < 20 { pid.append(UInt8.random(in: 0...255)) }
        self.peerId = pid
        self.completed = [Bool](repeating: false, count: meta.pieceCount)
        for tracker in meta.trackers {
            trackerStatusMap[tracker] = TrackerStatus(
                tracker: tracker, host: trackerHost(tracker), state: "未接続")
        }
        dhtStatusText = meta.isPrivate ? "DHT: 無効（private）" : "DHT: 未開始"
        loadState()
    }

    // MARK: state / files

    private func loadState() {
        guard let data = try? Data(contentsOf: stateFile),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let b64 = obj["bitfield"] as? String,
              let bits = Data(base64Encoded: b64) else { return }
        // Trust saved bitfield only if every file exists with the right size.
        let fm = FileManager.default
        for f in meta.files {
            let url = fileURL(f)
            let attrs = try? fm.attributesOfItem(atPath: url.path)
            let size = (attrs?[.size] as? NSNumber)?.int64Value ?? -1
            if size != f.length { return }
        }
        for i in 0..<meta.pieceCount {
            let byte = i / 8, bit = 7 - (i % 8)
            if byte < bits.count && (bits[byte] >> UInt8(bit)) & 1 == 1 {
                completed[i] = true
            }
        }
    }

    private func saveStateLocked() {
        var bits = Data(count: (meta.pieceCount + 7) / 8)
        for i in 0..<meta.pieceCount where completed[i] {
            bits[i / 8] |= UInt8(1 << (7 - (i % 8)))
        }
        let obj: [String: Any] = ["bitfield": bits.base64EncodedString(),
                                  "name": meta.name]
        if let data = try? JSONSerialization.data(withJSONObject: obj) {
            try? FileManager.default.createDirectory(
                at: stateFile.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? data.write(to: stateFile, options: [.atomic])
        }
    }

    func fileURL(_ f: TorrentFileEntry) -> URL {
        var url = dataDir
        for c in f.components { url.appendPathComponent(c) }
        return url
    }

    private func prepareFiles() {
        let fm = FileManager.default
        for f in meta.files {
            let url = fileURL(f)
            try? fm.createDirectory(at: url.deletingLastPathComponent(),
                                    withIntermediateDirectories: true)
            if !fm.fileExists(atPath: url.path) {
                fm.createFile(atPath: url.path, contents: nil)
                if let h = try? FileHandle(forWritingTo: url) {
                    try? h.truncate(atOffset: UInt64(f.length))
                    try? h.close()
                }
            } else {
                let attrs = try? fm.attributesOfItem(atPath: url.path)
                let size = (attrs?[.size] as? NSNumber)?.int64Value ?? 0
                if size != f.length, let h = try? FileHandle(forWritingTo: url) {
                    try? h.truncate(atOffset: UInt64(f.length))
                    try? h.close()
                }
            }
        }
    }

    /// Write data at a global stream offset, splitting across files.
    private func writeRange(offset: Int64, data: Data) {
        var pos = offset
        var dataPos = 0
        while dataPos < data.count {
            guard let f = meta.files.first(where: { pos >= $0.offset && pos < $0.offset + $0.length }) else {
                // Gap (should not happen); skip one byte.
                pos += 1; dataPos += 1; continue
            }
            let inFile = pos - f.offset
            let chunk = min(Int64(data.count - dataPos), f.length - inFile)
            if let h = try? FileHandle(forWritingTo: fileURL(f)) {
                try? h.seek(toOffset: UInt64(inFile))
                h.write(data.subdata(in: dataPos..<(dataPos + Int(chunk))))
                try? h.close()
            }
            pos += chunk
            dataPos += Int(chunk)
        }
    }

    private func readRange(offset: Int64, length: Int) -> Data? {
        var out = Data()
        var pos = offset
        while out.count < length {
            guard let f = meta.files.first(where: { pos >= $0.offset && pos < $0.offset + $0.length }) else {
                return nil
            }
            let inFile = pos - f.offset
            let chunk = min(Int64(length - out.count), f.length - inFile)
            guard let h = try? FileHandle(forReadingFrom: fileURL(f)) else { return nil }
            try? h.seek(toOffset: UInt64(inFile))
            let d = h.readData(ofLength: Int(chunk))
            try? h.close()
            if d.count != Int(chunk) { return nil }
            out.append(d)
            pos += chunk
        }
        return out
    }

    // MARK: derived state (call with lock held unless noted)

    private var completedBytesLocked: Int64 {
        var sum: Int64 = 0
        for i in 0..<meta.pieceCount where completed[i] { sum += meta.pieceSize(i) }
        return sum
    }
    var isComplete: Bool {
        lock.lock(); defer { lock.unlock() }
        return completed.allSatisfy { $0 }
    }

    func snapshot() -> EngineSnapshot {
        lock.lock(); defer { lock.unlock() }
        var snap = EngineSnapshot()
        snap.downloaded = completedBytesLocked
        snap.total = meta.totalLength
        snap.progress = meta.totalLength > 0 ? Double(snap.downloaded) / Double(meta.totalLength) : 0
        snap.uploaded = uploadedBytes
        snap.peerCount = peers.values.filter { $0.connected && !$0.dead }.count
        snap.isComplete = completed.allSatisfy { $0 }
        snap.isRunning = running
        snap.status = snap.isComplete ? (running ? "完了（シード中）" : "完了") : statusText
        // Speed over the last ~10 seconds.
        let now = Date()
        speedSamples = speedSamples.filter { now.timeIntervalSince($0.0) < 12 }
        if let first = speedSamples.first, now.timeIntervalSince(first.0) > 1 {
            snap.speedBps = Double(payloadReceived - first.1) / now.timeIntervalSince(first.0)
        }
        if snap.speedBps > 0 && !snap.isComplete {
            snap.etaSeconds = Double(meta.totalLength - snap.downloaded) / snap.speedBps
        }
        snap.trackerStatuses = meta.trackers.compactMap { trackerStatusMap[$0] }
        snap.dhtStatus = dhtStatusText
        snap.dhtPeersFound = dhtPeersFound
        snap.pexPeersReceived = pexPeersReceived
        if running && !meta.trackers.isEmpty && lastAnnounce != Date.distantPast {
            let effective = snap.peerCount == 0 ? min(announceInterval, 20) : announceInterval
            let remain = Double(effective) - Date().timeIntervalSince(lastAnnounce)
            snap.nextAnnounceSeconds = max(0, Int(remain.rounded()))
        }
        return snap
    }

    private func notify() { onChange?() }

    // MARK: lifecycle

    func start() {
        lock.lock()
        if running { lock.unlock(); return }
        running = true
        statusText = isCompleteLocked ? "完了（シード中）" : "ピアを探しています…"
        lock.unlock()
        startListener()
        startDHT()
        DispatchQueue.global(qos: .utility).async { [weak self] in
            guard let self = self else { return }
            self.prepareFiles()
            // Verify saved pieces by hash when nothing was trusted yet but
            // files already contain data (e.g. state file was lost).
            self.verifyExistingPiecesIfNeeded()
            self.announce(event: self.announcedStarted ? "" : "started")
            self.announcedStarted = true
            self.startTimer()
            self.notify()
        }
    }

    private var isCompleteLocked: Bool { completed.allSatisfy { $0 } }

    private func verifyExistingPiecesIfNeeded() {
        lock.lock()
        let anyCompleted = completed.contains(true)
        lock.unlock()
        if anyCompleted { return }
        // Only hash-check if files look non-empty (avoid hashing fresh zeros
        // for a brand new download is cheap anyway for piece 0 check).
        guard let first = readRange(offset: 0, length: Int(min(meta.pieceSize(0), Int64(1 << 20)))),
              first.contains(where: { $0 != 0 }) else { return }
        lock.lock(); statusText = "既存データを検証中…"; lock.unlock(); notify()
        for i in 0..<meta.pieceCount {
            lock.lock(); let stillRunning = running; lock.unlock()
            if !stillRunning { return }
            let size = Int(meta.pieceSize(i))
            if let data = readRange(offset: Int64(i) * meta.pieceLength, length: size),
               sha1(data) == meta.pieceHashes[i] {
                lock.lock(); completed[i] = true; lock.unlock()
            }
        }
        lock.lock(); saveStateLocked(); lock.unlock()
        notify()
    }

    func stop() {
        lock.lock()
        if !running { lock.unlock(); return }
        running = false
        statusText = isCompleteLocked ? "完了" : "一時停止中"
        let currentPeers = Array(peers.values)
        peers.removeAll()
        requestedBy.removeAll()
        pieceBlocks.removeAll()
        lock.unlock()
        timer?.cancel(); timer = nil
        if listenFd >= 0 { shutdown(listenFd, SHUT_RDWR); close(listenFd); listenFd = -1 }
        dht?.stop(); dht = nil
        lock.lock()
        if !meta.isPrivate { dhtStatusText = "DHT: 停止中" }
        lock.unlock()
        for p in currentPeers {
            p.dead = true
            if p.fd >= 0 { shutdown(p.fd, SHUT_RDWR); close(p.fd); p.fd = -1 }
        }
        DispatchQueue.global(qos: .utility).async { [weak self] in
            self?.announce(event: "stopped")
        }
        notify()
    }

    private func startTimer() {
        timer?.cancel()
        let t = DispatchSource.makeTimerSource(queue: DispatchQueue.global(qos: .utility))
        t.schedule(deadline: .now() + 5, repeating: 5)
        t.setEventHandler { [weak self] in self?.tick() }
        t.resume()
        timer = t
    }

    private func tick() {
        lock.lock()
        if !running { lock.unlock(); return }
        let now = Date()
        // Drop stale requests so blocks can be re-requested elsewhere.
        let stale = requestedBy.filter { now.timeIntervalSince($0.value.at) > 30 }
        for (k, v) in stale {
            requestedBy.removeValue(forKey: k)
            peers[v.peer]?.inFlight.remove(k)
        }
        let currentPeers = Array(peers.values)
        let connected = currentPeers.filter { $0.connected && !$0.dead }.count
        let needAnnounce = now.timeIntervalSince(lastAnnounce) > Double(announceInterval)
            || (connected == 0 && now.timeIntervalSince(lastAnnounce) > 20 && !isCompleteLocked)
            || (connected < 8 && now.timeIntervalSince(lastAnnounce) > 45 && !isCompleteLocked)
        let needDHT = !meta.isPrivate
            && now.timeIntervalSince(lastDHTSearch) > (connected == 0 ? 30 : 120)
        if needDHT { lastDHTSearch = now }
        let needPEX = !meta.isPrivate && now.timeIntervalSince(lastPEXSend) > 60
        if needPEX { lastPEXSend = now }
        lock.unlock()
        if needDHT { dht?.searchAsync() }
        if needPEX { sendPEX() }
        for p in currentPeers where p.connected && !p.dead {
            if now.timeIntervalSince(p.lastSend) > 60 {
                _ = p.send(be32Data(0)) // keepalive
            }
            if now.timeIntervalSince(p.lastRecv) > 180 {
                dropPeer(p)
            } else {
                fillRequests(p)
            }
        }
        if needAnnounce { announce(event: "") }
        notify()
    }

    // MARK: announce

    private func announce(event: String) {
        lock.lock()
        let downloaded = completedBytesLocked
        let left = meta.totalLength - downloaded
        let uploaded = uploadedBytes
        lastAnnounce = Date()
        let port = listenPort
        for tracker in meta.trackers {
            if var st = trackerStatusMap[tracker], st.state == "未接続" || event != "stopped" {
                st.state = "接続中…"
                trackerStatusMap[tracker] = st
            }
        }
        lock.unlock()
        if meta.trackers.isEmpty {
            lock.lock()
            statusText = meta.isPrivate
                ? "トラッカーがありません（privateのためDHTも使えません）"
                : "トラッカーなし・DHTでピアを探しています…"
            lock.unlock()
            notify(); return
        }
        // Announce to every tracker, staggered in small batches so a
        // long announce-list does not fire dozens of requests at once.
        for (index, tracker) in meta.trackers.enumerated() {
            let delay = Double(index / 4) * 1.5
            DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + delay) { [weak self] in
                guard let self = self else { return }
                if tracker.hasPrefix("udp://") {
                    let r = udpAnnounce(tracker: tracker, meta: self.meta, peerId: self.peerId,
                                        uploaded: uploaded, downloaded: downloaded,
                                        left: left, event: event, port: port)
                    self.handleTrackerResult(r)
                } else if tracker.hasPrefix("http://") || tracker.hasPrefix("https://") {
                    httpAnnounce(tracker: tracker, meta: self.meta, peerId: self.peerId,
                                 uploaded: uploaded, downloaded: downloaded,
                                 left: left, event: event, port: port) { [weak self] r in
                        self?.handleTrackerResult(r)
                    }
                } else {
                    var r = TrackerResult()
                    r.tracker = tracker
                    r.error = "未対応のトラッカー形式です"
                    r.detail = r.error!
                    self.handleTrackerResult(r)
                }
            }
        }
    }

    private func handleTrackerResult(_ r: TrackerResult) {
        lock.lock()
        if r.interval > 0 { announceInterval = max(60, r.interval) }
        if !r.tracker.isEmpty {
            trackerStatusMap[r.tracker] = TrackerStatus(
                tracker: r.tracker, host: trackerHost(r.tracker),
                state: r.detail.isEmpty ? (r.error ?? "ピア\(r.peers.count)件") : r.detail,
                peers: r.peers.count)
        }
        if let err = r.error, peers.isEmpty, !isCompleteLocked {
            statusText = meta.isPrivate
                ? "トラッカーエラー: \(err)"
                : "ピアを探しています…（トラッカー: \(err)）"
        }
        lock.unlock()
        addPeers(r.peers)
        notify()
    }

    /// Connect to newly discovered peers (tracker / DHT / PEX / incoming).
    private func addPeers(_ addresses: [PeerAddress]) {
        lock.lock()
        guard running else { lock.unlock(); return }
        let now = Date()
        var toConnect: [PeerAddress] = []
        for addr in addresses {
            if peers.count + toConnect.count >= maxPeers { break }
            if peers[addr.key] != nil { continue }
            if let deadAt = deadPeers[addr.key], now.timeIntervalSince(deadAt) < 60 { continue }
            toConnect.append(addr)
        }
        for addr in toConnect {
            peers[addr.key] = PeerConn(address: addr, pieceCount: meta.pieceCount)
        }
        if !toConnect.isEmpty && !isCompleteLocked {
            statusText = "ダウンロード中"
        }
        lock.unlock()
        for addr in toConnect {
            DispatchQueue.global(qos: .utility).async { [weak self] in
                self?.runPeer(address: addr)
            }
        }
        if !toConnect.isEmpty { notify() }
    }

    // MARK: DHT / listener / PEX plumbing

    private func startDHT() {
        guard !meta.isPrivate else { return }
        lock.lock()
        if dht != nil { lock.unlock(); return }
        let client = DHTClient(infoHash: meta.infoHash, bootstrap: dhtBootstrap)
        dht = client
        dhtStatusText = "DHT: 開始中…"
        lastDHTSearch = Date()
        lock.unlock()
        client.listenPortProvider = { [weak self] in self?.listenPort ?? 6881 }
        client.onPeers = { [weak self] addresses in
            guard let self = self else { return }
            self.lock.lock()
            self.dhtPeersFound += addresses.count
            self.lock.unlock()
            self.addPeers(addresses)
        }
        client.onStatus = { [weak self] text in
            guard let self = self else { return }
            self.lock.lock()
            self.dhtStatusText = text
            self.lock.unlock()
            self.notify()
        }
        client.start()
        client.searchAsync()
    }

    private func startListener() {
        lock.lock()
        if listenFd >= 0 { lock.unlock(); return }
        lock.unlock()
        let sock = socket(AF_INET, SOCK_STREAM, IPPROTO_TCP)
        guard sock >= 0 else { return }
        var one: Int32 = 1
        setsockopt(sock, SOL_SOCKET, SO_REUSEADDR, &one, socklen_t(MemoryLayout<Int32>.size))
        setsockopt(sock, SOL_SOCKET, SO_NOSIGPIPE, &one, socklen_t(MemoryLayout<Int32>.size))
        func bindPort(_ port: UInt16) -> Bool {
            var addr = sockaddr_in()
            addr.sin_family = sa_family_t(AF_INET)
            addr.sin_port = port.bigEndian
            addr.sin_addr.s_addr = INADDR_ANY.bigEndian
            return withUnsafePointer(to: &addr) { ptr in
                ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                    bind(sock, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) == 0
                }
            }
        }
        if !bindPort(6881) && !bindPort(0) {
            close(sock); return
        }
        guard listen(sock, 16) == 0 else { close(sock); return }
        var bound = sockaddr_in()
        var boundLen = socklen_t(MemoryLayout<sockaddr_in>.size)
        withUnsafeMutablePointer(to: &bound) { ptr in
            ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                _ = getsockname(sock, $0, &boundLen)
            }
        }
        lock.lock()
        listenFd = sock
        listenPort = UInt16(bigEndian: bound.sin_port)
        lock.unlock()
        setRecvTimeout(sock, seconds: 2)
        DispatchQueue.global(qos: .utility).async { [weak self] in
            self?.acceptLoop(sock)
        }
    }

    private func acceptLoop(_ sock: Int32) {
        while true {
            lock.lock()
            let active = running && listenFd == sock
            lock.unlock()
            if !active { return }
            var src = sockaddr_storage()
            var srcLen = socklen_t(MemoryLayout<sockaddr_storage>.size)
            let clientFd: Int32 = withUnsafeMutablePointer(to: &src) { ptr in
                ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sa in
                    accept(sock, sa, &srcLen)
                }
            }
            if clientFd < 0 { continue }
            var sin = sockaddr_in()
            memcpy(&sin, &src, MemoryLayout<sockaddr_in>.size)
            var ipBuf = [CChar](repeating: 0, count: Int(INET_ADDRSTRLEN))
            var inAddr = sin.sin_addr
            inet_ntop(AF_INET, &inAddr, &ipBuf, socklen_t(INET_ADDRSTRLEN))
            let address = PeerAddress(ip: String(cString: ipBuf),
                                      port: UInt16(bigEndian: sin.sin_port))
            DispatchQueue.global(qos: .utility).async { [weak self] in
                self?.runIncomingPeer(fd: clientFd, address: address)
            }
        }
    }

    /// Periodically tell PEX-capable peers about other connected peers.
    private func sendPEX() {
        lock.lock()
        let connected = peers.values.filter { $0.connected && !$0.dead }
        lock.unlock()
        for peer in connected {
            guard let extId = peer.pexExtId, extId > 0, extId < 256 else { continue }
            var added = Data()
            var flags = Data()
            for other in connected where other !== peer {
                if let compact = compactPeerData(other.address.ip, other.address.port) {
                    added.append(compact)
                    flags.append(0)
                }
            }
            if added.isEmpty { continue }
            var payload = Data([UInt8(extId)])
            payload.append(bencodeEncode(.dict([
                ("added", .bytes(added)),
                ("added.f", .bytes(flags)),
            ])))
            _ = peer.sendMessage(id: 20, payload: payload)
        }
    }


    // MARK: peer connection

    private func dropPeer(_ p: PeerConn) {
        lock.lock()
        if peers[p.address.key] === p {
            peers.removeValue(forKey: p.address.key)
            deadPeers[p.address.key] = Date()
        }
        for k in p.inFlight { requestedBy.removeValue(forKey: k) }
        p.inFlight.removeAll()
        lock.unlock()
        p.dead = true
        if p.fd >= 0 { shutdown(p.fd, SHUT_RDWR); close(p.fd); p.fd = -1 }
        notify()
    }

    private func makeHandshake() -> Data {
        var hs = Data([19])
        hs.append(Data("BitTorrent protocol".utf8))
        var reserved = Data(count: 8)
        if !meta.isPrivate { reserved[5] |= 0x10 }  // BEP 10 extension protocol
        hs.append(reserved)
        hs.append(meta.infoHash)
        hs.append(peerId)
        return hs
    }

    private func validHandshake(_ resp: Data) -> Bool {
        resp.count == 68 && resp[0] == 19
            && String(decoding: resp.subdata(in: 1..<20), as: UTF8.self) == "BitTorrent protocol"
            && resp.subdata(in: 28..<48) == meta.infoHash
    }

    private func runPeer(address: PeerAddress) {
        lock.lock()
        guard let peer = peers[address.key], running else { lock.unlock(); return }
        lock.unlock()
        let fd = tcpConnect(host: address.ip, port: address.port, timeoutSec: 10)
        if fd < 0 { dropPeer(peer); return }
        peer.fd = fd
        setRecvTimeout(fd, seconds: 180)
        guard peer.send(makeHandshake()), let resp = sockRecvExact(fd, 68),
              validHandshake(resp) else {
            dropPeer(peer); return
        }
        peer.supportsExtensions = (resp[25] & 0x10) != 0
        peerSession(peer)
    }

    private func runIncomingPeer(fd: Int32, address: PeerAddress) {
        setRecvTimeout(fd, seconds: 15)
        guard let resp = sockRecvExact(fd, 68), validHandshake(resp) else {
            close(fd); return
        }
        let peer = PeerConn(address: address, pieceCount: meta.pieceCount)
        peer.fd = fd
        peer.supportsExtensions = (resp[25] & 0x10) != 0
        lock.lock()
        guard running, peers[address.key] == nil, peers.count < maxPeers else {
            lock.unlock()
            close(fd); return
        }
        peers[address.key] = peer
        if !isCompleteLocked { statusText = "ダウンロード中" }
        lock.unlock()
        setRecvTimeout(fd, seconds: 180)
        guard peer.send(makeHandshake()) else { dropPeer(peer); return }
        peerSession(peer)
    }

    private func peerSession(_ peer: PeerConn) {
        let fd = peer.fd
        peer.connected = true
        peer.lastRecv = Date()
        // Send our bitfield if we have anything, then interested.
        lock.lock()
        let haveAny = completed.contains(true)
        var bits = Data(count: (meta.pieceCount + 7) / 8)
        for i in 0..<meta.pieceCount where completed[i] {
            bits[i / 8] |= UInt8(1 << (7 - (i % 8)))
        }
        lock.unlock()
        if haveAny { _ = peer.sendMessage(id: 5, payload: bits) }
        _ = peer.sendMessage(id: 2) // interested
        // BEP 10 extended handshake advertising ut_pex (id 1).
        if peer.supportsExtensions && !meta.isPrivate {
            var payload = Data([0])
            payload.append(bencodeEncode(.dict([
                ("m", .dict([("ut_pex", .int(1))])),
                ("v", .bytes(Data("TorrentExpand 1.1.0".utf8))),
                ("p", .int(Int64(listenPort))),
            ])))
            _ = peer.sendMessage(id: 20, payload: payload)
        }
        notify()
        // Message loop
        while !peer.dead {
            lock.lock(); let stillRunning = running; lock.unlock()
            if !stillRunning { break }
            guard let lenData = sockRecvExact(fd, 4) else { break }
            let len = Int(lenData.be32(at: 0))
            peer.lastRecv = Date()
            if len == 0 { continue } // keepalive
            if len > 2 * 1024 * 1024 { break }
            guard let body = sockRecvExact(fd, len) else { break }
            let id = body[0]
            let payload = body.subdata(in: 1..<body.count)
            handleMessage(peer: peer, id: id, payload: payload)
        }
        dropPeer(peer)
    }


    private func handleMessage(peer: PeerConn, id: UInt8, payload: Data) {
        switch id {
        case 0: // choke
            peer.chokedByPeer = true
            lock.lock()
            for k in peer.inFlight { requestedBy.removeValue(forKey: k) }
            peer.inFlight.removeAll()
            lock.unlock()
        case 1: // unchoke
            peer.chokedByPeer = false
            fillRequests(peer)
        case 2: // interested (from peer): we unchoke everyone (simple seeding)
            _ = peer.sendMessage(id: 1)
        case 3: // not interested
            break
        case 4: // have
            if payload.count >= 4 {
                let idx = Int(payload.be32(at: 0))
                if idx < meta.pieceCount { peer.bitfield[idx] = true }
                fillRequests(peer)
            }
        case 5: // bitfield
            for i in 0..<meta.pieceCount {
                let byte = i / 8, bit = 7 - (i % 8)
                if byte < payload.count && (payload[byte] >> UInt8(bit)) & 1 == 1 {
                    peer.bitfield[i] = true
                }
            }
            fillRequests(peer)
        case 6: // request from peer (seeding)
            if payload.count >= 12 {
                let idx = Int(payload.be32(at: 0))
                let begin = Int(payload.be32(at: 4))
                let length = Int(payload.be32(at: 8))
                serveBlock(peer: peer, piece: idx, begin: begin, length: length)
            }
        case 7: // piece
            if payload.count >= 8 {
                let idx = Int(payload.be32(at: 0))
                let begin = Int(payload.be32(at: 4))
                let block = payload.subdata(in: 8..<payload.count)
                receiveBlock(peer: peer, piece: idx, begin: begin, block: block)
            }
        case 20: // BEP 10 extended message
            guard !meta.isPrivate, !payload.isEmpty else { break }
            let extId = payload[0]
            let body = payload.subdata(in: 1..<payload.count)
            guard let dict = try? BencodeParser(body).parse() else { break }
            if extId == 0 {
                // Extended handshake: learn the peer's ut_pex id.
                if let pexId = dict["m"]?["ut_pex"]?.intValue, pexId > 0, pexId < 256 {
                    peer.pexExtId = Int(pexId)
                }
            } else if extId == 1 {
                // ut_pex: peers this peer knows about.
                if let added = dict["added"]?.bytesValue {
                    let addresses = parseCompactPeers(added)
                    if !addresses.isEmpty {
                        lock.lock()
                        pexPeersReceived += addresses.count
                        lock.unlock()
                        addPeers(addresses)
                    }
                }
            }
        default:
            break
        }
    }

    private func serveBlock(peer: PeerConn, piece: Int, begin: Int, length: Int) {
        guard piece >= 0, piece < meta.pieceCount, length > 0, length <= 131072 else { return }
        lock.lock()
        let have = completed[piece]
        lock.unlock()
        guard have else { return }
        let offset = Int64(piece) * meta.pieceLength + Int64(begin)
        guard let data = readRange(offset: offset, length: length) else { return }
        var payload = be32Data(UInt32(piece))
        payload.append(be32Data(UInt32(begin)))
        payload.append(data)
        if peer.sendMessage(id: 7, payload: payload) {
            lock.lock(); uploadedBytes += Int64(length); lock.unlock()
        }
    }

    private func receiveBlock(peer: PeerConn, piece: Int, begin: Int, block: Data) {
        guard piece >= 0, piece < meta.pieceCount else { return }
        var completedPiece: Data? = nil
        var justFinishedAll = false
        lock.lock()
        payloadReceived += Int64(block.count)
        speedSamples.append((Date(), payloadReceived))
        let key = BlockKey(piece: piece, begin: begin)
        peer.inFlight.remove(key)
        requestedBy.removeValue(forKey: key)
        if !completed[piece] {
            var blocks = pieceBlocks[piece] ?? [:]
            blocks[begin] = block
            pieceBlocks[piece] = blocks
            let size = Int(meta.pieceSize(piece))
            var total = 0
            for (_, d) in blocks { total += d.count }
            if total >= size {
                var assembled = Data(count: size)
                var ok = true
                for (b, d) in blocks {
                    if b + d.count > size { ok = false; break }
                    assembled.replaceSubrange(b..<(b + d.count), with: d)
                }
                if ok && sha1(assembled) == meta.pieceHashes[piece] {
                    // Write before marking complete so state never claims
                    // data that is not on disk yet.
                    writeRange(offset: Int64(piece) * meta.pieceLength, data: assembled)
                    completedPiece = assembled
                    completed[piece] = true
                    pieceBlocks.removeValue(forKey: piece)
                    justFinishedAll = isCompleteLocked
                } else {
                    // Bad piece: discard and retry.
                    pieceBlocks.removeValue(forKey: piece)
                }
            }
        }
        lock.unlock()
        if completedPiece != nil {
            lock.lock(); saveStateLocked()
            let allPeers = Array(peers.values)
            lock.unlock()
            for p in allPeers where p.connected && !p.dead {
                _ = p.sendMessage(id: 4, payload: be32Data(UInt32(piece))) // have
            }
            if justFinishedAll {
                lock.lock(); statusText = "完了（シード中）"; lock.unlock()
                DispatchQueue.global(qos: .utility).async { [weak self] in
                    self?.announce(event: "completed")
                }
            }
        }
        fillRequests(peer)
        notify()
    }

    /// Pick next blocks for a peer: rarest-first, preferring pieces already
    /// partially downloaded so they finish and verify sooner.
    private func fillRequests(_ peer: PeerConn) {
        lock.lock()
        guard running, peer.connected, !peer.dead, !peer.chokedByPeer else {
            lock.unlock(); return
        }
        if isCompleteLocked { lock.unlock(); return }
        // Availability counts.
        var availability = [Int](repeating: 0, count: meta.pieceCount)
        for p in peers.values where p.connected && !p.dead {
            for i in 0..<meta.pieceCount where p.bitfield[i] { availability[i] += 1 }
        }
        var candidates: [Int] = []
        for i in 0..<meta.pieceCount where !completed[i] && peer.bitfield[i] {
            candidates.append(i)
        }
        candidates.sort { a, b in
            let pa = pieceBlocks[a] != nil ? 0 : 1
            let pb = pieceBlocks[b] != nil ? 0 : 1
            if pa != pb { return pa < pb }
            if availability[a] != availability[b] { return availability[a] < availability[b] }
            return a < b
        }
        var toSend: [BlockKey] = []
        let now = Date()
        for piece in candidates {
            if peer.inFlight.count + toSend.count >= pipelineDepth { break }
            let size = Int(meta.pieceSize(piece))
            var begin = 0
            while begin < size {
                if peer.inFlight.count + toSend.count >= pipelineDepth { break }
                let key = BlockKey(piece: piece, begin: begin)
                let haveBlock = pieceBlocks[piece]?[begin] != nil
                let requested = requestedBy[key]
                let staleRequest = requested.map { now.timeIntervalSince($0.at) > 30 } ?? false
                if !haveBlock && (requested == nil || staleRequest) {
                    requestedBy[key] = (peer: peer.address.key, at: now)
                    peer.inFlight.insert(key)
                    toSend.append(key)
                }
                begin += blockSize
            }
        }
        lock.unlock()
        for key in toSend {
            let size = Int(meta.pieceSize(key.piece))
            let length = min(blockSize, size - key.begin)
            var payload = be32Data(UInt32(key.piece))
            payload.append(be32Data(UInt32(key.begin)))
            payload.append(be32Data(UInt32(length)))
            if !peer.sendMessage(id: 6, payload: payload) {
                dropPeer(peer)
                return
            }
        }
    }
}
