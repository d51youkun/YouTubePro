// macOS CLI harness for the TorrentExpand engine.
// Usage:
//   harness unit <torrent> <zip> <extractDir>
//   harness download <torrent> <dataDir> <stateFile> <timeoutSec>
import Foundation

func fail(_ msg: String) -> Never {
    print("FAIL: \(msg)")
    exit(1)
}

let args = CommandLine.arguments
guard args.count >= 2 else { fail("usage") }

switch args[1] {
case "unit":
    guard args.count == 5 else { fail("unit args") }
    let torrentData = try! Data(contentsOf: URL(fileURLWithPath: args[2]))
    let meta: TorrentMeta
    do { meta = try parseTorrent(torrentData) } catch { fail("parseTorrent: \(error)") }
    print("NAME \(meta.name)")
    print("INFOHASH \(meta.infoHash.hexString)")
    print("PIECES \(meta.pieceCount) PIECE_LENGTH \(meta.pieceLength) TOTAL \(meta.totalLength)")
    for f in meta.files {
        print("FILE \(f.displayPath) \(f.length) \(f.offset)")
    }
    for t in meta.trackers { print("TRACKER \(t)") }
    // bencode round-trip
    let v = BValue.dict([("b", .int(42)), ("a", .list([.bytes(Data("x".utf8))]))])
    let encoded = bencodeEncode(v)
    guard String(decoding: encoded, as: UTF8.self) == "d1:al1:xe1:bi42ee" else {
        fail("bencode encode mismatch: \(String(decoding: encoded, as: UTF8.self))")
    }
    let reparsed = try! BencodeParser(encoded).parse()
    guard reparsed["b"]?.intValue == 42 else { fail("bencode reparse") }
    print("BENCODE_OK")
    // percent-encoding: high bytes that Unicode calls letters must encode
    let tricky = Data([0xAA, 0xB5, 0xC0, 0xFF, 0x41, 0x2D, 0x5F, 0x2E, 0x7E, 0x20, 0x00])
    let encodedTricky = percentEncodeBytes(tricky)
    guard encodedTricky == "%AA%B5%C0%FFA-_.~%20%00" else {
        fail("percentEncodeBytes mismatch: \(encodedTricky)")
    }
    print("PERCENT_OK \(encodedTricky)")
    // zip extraction (stored + deflate entries are in the fixture)
    let dest = URL(fileURLWithPath: args[4])
    do {
        let n = try extractZip(at: URL(fileURLWithPath: args[3]), to: dest)
        print("ZIP_EXTRACTED \(n)")
    } catch { fail("extractZip: \(error)") }
    print("UNIT_OK")

case "download":
    guard args.count == 6 else { fail("download args") }
    let torrentData = try! Data(contentsOf: URL(fileURLWithPath: args[2]))
    let meta: TorrentMeta
    do { meta = try parseTorrent(torrentData) } catch { fail("parseTorrent: \(error)") }
    var bootstrap = defaultDHTBootstrap
    if let spec = ProcessInfo.processInfo.environment["DHT_BOOTSTRAP"] {
        bootstrap = spec.split(separator: ",").compactMap { part in
            let bits = part.split(separator: ":")
            guard bits.count == 2, let port = UInt16(bits[1]) else { return nil }
            return (String(bits[0]), port)
        }
    }
    let engine = TorrentEngine(meta: meta,
                               dataDir: URL(fileURLWithPath: args[3]),
                               stateFile: URL(fileURLWithPath: args[4]),
                               dhtBootstrap: bootstrap)
    let timeout = Double(args[5]) ?? 60
    engine.start()
    let deadline = Date().addingTimeInterval(timeout)
    var lastPrint = Date.distantPast
    while Date() < deadline {
        let snap = engine.snapshot()
        if Date().timeIntervalSince(lastPrint) > 2 {
            print("PROGRESS \(Int(snap.progress * 100))% peers=\(snap.peerCount) status=\(snap.status)")
            fflush(stdout)
            lastPrint = Date()
        }
        if snap.isComplete {
            print("DOWNLOAD_COMPLETE downloaded=\(snap.downloaded) total=\(snap.total) uploaded=\(snap.uploaded)")
            print("DHT_PEERS \(snap.dhtPeersFound) PEX_RECEIVED \(snap.pexPeersReceived) DHT_STATUS \(snap.dhtStatus)")
            for st in snap.trackerStatuses {
                print("TRACKER_STATUS \(st.host) \(st.state)")
            }
            // Give the seeder a moment to request a piece back from us
            // (proves the seeding path), then stop.
            Thread.sleep(forTimeInterval: 3)
            let snap2 = engine.snapshot()
            print("UPLOADED_AFTER_SEED \(snap2.uploaded)")
            engine.stop()
            Thread.sleep(forTimeInterval: 1)
            exit(0)
        }
        Thread.sleep(forTimeInterval: 0.2)
    }
    let snap = engine.snapshot()
    fail("timeout progress=\(snap.progress) status=\(snap.status) peers=\(snap.peerCount)")

default:
    fail("unknown mode \(args[1])")
}
