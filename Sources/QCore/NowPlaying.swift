import Foundation

public struct Song: Equatable, Sendable {
    public var title = "", artist = "", album = ""
    public var app = "", bundle = ""
    public var playing = false
    public var duration = 0.0, elapsed = 0.0, rate = 0.0
    public var at = Date.distantPast            // when `elapsed` was true
    public init() {}
    public func position(_ now: Date = Date()) -> Double {
        let p = elapsed + (playing ? max(0, now.timeIntervalSince(at)) * (rate > 0 ? rate : 1) : 0)
        return duration > 0 ? min(duration, p) : p
    }
    init?(_ o: [String: Any]) {
        guard let t = o["title"] as? String, !t.isEmpty else { return nil }
        func s(_ k: String) -> String { o[k] as? String ?? "" }
        func n(_ k: String) -> Double { (o[k] as? NSNumber)?.doubleValue ?? 0 }
        title = t; artist = s("artist"); album = s("album"); app = s("app"); bundle = s("bundle")
        playing = o["playing"] as? Bool ?? false
        duration = n("duration"); elapsed = n("elapsed"); rate = n("rate")
        at = n("at") > 0 ? Date(timeIntervalSince1970: n("at")) : Date()
    }
}

/// The song or video macOS shows in Control Center, whatever app plays it. macOS answers this question only to its own
/// programs, so its `osascript` asks. It runs only while the panel is open, and quits by itself when this app is gone.
public final class NowPlayingReader: @unchecked Sendable {
    private let lock = NSLock()
    private var child: Process?
    private var song: Song?
    private var art: Data?
    public init() {}

    public var current: (song: Song?, art: Data?) { lock.withLock { (song, art) } }

    static let script = #"""
    ObjC.import('Foundation');
    ObjC.bindFunction('getppid', ['int', []]);
    $.NSBundle.bundleWithPath('/System/Library/PrivateFrameworks/MediaRemote.framework/').load;
    const R = $.NSClassFromString('MRNowPlayingRequest'), out = $.NSFileHandle.fileHandleWithStandardOutput, parent = $.getppid();
    const say = o => out.writeData($(JSON.stringify(o) + '\n').dataUsingEncoding($.NSUTF8StringEncoding));
    let last = '', lastArt = '';
    while ($.getppid() === parent) {
      let o = {}, art = null;
      try {
        const d = R.localNowPlayingItem.nowPlayingInfo;
        const get = k => { const v = d.objectForKey('kMRMediaRemoteNowPlayingInfo' + k); return v.isNil() ? null : v };
        const val = k => { const v = get(k); return v ? ObjC.unwrap(v) : null };
        o = { title: val('Title'), artist: val('Artist'), album: val('Album'), duration: val('Duration'), elapsed: val('ElapsedTime'), rate: val('PlaybackRate') };
        const t = get('Timestamp'); if (t) o.at = t.timeIntervalSince1970;
        o.playing = !!R.localIsPlaying;
        const c = R.localNowPlayingPlayerPath.client;
        o.app = ObjC.unwrap(c.displayName); o.bundle = ObjC.unwrap(c.parentApplicationBundleIdentifier) || ObjC.unwrap(c.bundleIdentifier);
        art = get('ArtworkData');
      } catch (e) {}
      const s = JSON.stringify(o);
      if (s !== last) { say(o); last = s }
      const key = o.title + '|' + (art ? Number(art.length) : 0);
      if (key !== lastArt) { say({ art: art && art.length < 4e6 ? ObjC.unwrap(art.base64EncodedStringWithOptions(0)) : '' }); lastArt = key }
      delay(1);
    }
    """#

    public func start() {
        lock.withLock {
            guard child == nil else { return }
            let p = Process(), pipe = Pipe()
            p.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
            p.arguments = ["-l", "JavaScript", "-e", Self.script]
            p.standardOutput = pipe
            p.standardError = FileHandle.nullDevice
            guard (try? p.run()) != nil else { return }
            child = p
            Thread.detachNewThread { [weak self] in
                let h = pipe.fileHandleForReading
                var rest = Data()
                while case let d = h.availableData, !d.isEmpty {
                    rest += d
                    while let nl = rest.firstIndex(of: 10) {
                        if let o = try? JSONSerialization.jsonObject(with: rest[rest.startIndex..<nl]) as? [String: Any] { self?.take(o, from: p) }
                        rest = Data(rest[(nl + 1)...])
                    }
                }
                p.waitUntilExit()
            }
        }
    }

    public func stop() { lock.withLock { child?.terminate(); child = nil } }     // keeps the last song, to draw at once next time

    private func take(_ o: [String: Any], from p: Process) {
        lock.withLock {
            guard child === p else { return }
            if let a = o["art"] as? String { art = Data(base64Encoded: a).flatMap { $0.isEmpty ? nil : $0 } } else { song = Song(o) }
        }
    }

    public enum Command: Int32 { case toggle = 2, next = 4, previous = 5 }
    private static let send: (@convention(c) (Int32, NSDictionary?) -> Bool)? = {
        guard let h = dlopen("/System/Library/PrivateFrameworks/MediaRemote.framework/MediaRemote", RTLD_NOW),
              let f = dlsym(h, "MRMediaRemoteSendCommand") else { return nil }
        return unsafeBitCast(f, to: (@convention(c) (Int32, NSDictionary?) -> Bool).self)
    }()
    @discardableResult public static func command(_ c: Command) -> Bool { send?(c.rawValue, nil) ?? false }
}
