import UIKit

public struct SponsorSegment: Equatable {
    public let uuid: String
    public let category: String
    public let actionType: String
    public let startTime: Double
    public let endTime: Double
    public let votes: Int
}

public enum BiliAvBvConverter {
    private static let xorCode: UInt64 = 23442827791579
    private static let maxAid: UInt64 = 1 << 51
    private static let base: UInt64 = 58
    private static let alphabet = Array("FcwAPNKTMug3GV5Lj7EJnHpWsx4tb8haYeviqBz6rkCy12mUSDQX9RdoZf")

    /// Official Bilibili 2024+ AV -> BV1 conversion algorithm
    public static func avToBv(_ avid: Int64) -> String {
        guard avid > 0 else { return "" }
        var bytes: [Character] = ["B", "V", "1", "0", "0", "0", "0", "0", "0", "0", "0", "0"]
        var tmp = (maxAid | UInt64(avid)) ^ xorCode
        var idx = 11
        while tmp > 0 && idx >= 3 {
            bytes[idx] = alphabet[Int(tmp % base)]
            tmp /= base
            idx -= 1
        }
        bytes.swapAt(3, 9)
        bytes.swapAt(4, 7)
        return String(bytes)
    }
}

@objc public final class BiliSponsorBlockManager: NSObject {
    @objc public static let shared = BiliSponsorBlockManager()

    private let lock = NSLock()
    private var cache: [String: [SponsorSegment]] = [:]
    private var activeBvid: String = ""
    private var activeCid: Int64 = 0
    private var activeSegments: [SponsorSegment] = []
    private var skippedUUIDs: Set<String> = []
    private var lastPromptedUUID: String = ""
    private weak var activePlayback: NSObject?
    private weak var activeSeekbarTrack: UIView?
    private var activeDuration: Double = 0
    private var lastUndoTarget: Double?

    private weak var toastView: UIView?
    private var toastHideWork: DispatchWorkItem?
    private weak var manualPillView: UIView?
    private var currentManualSegment: SponsorSegment?

    private let session: URLSession = {
        let cfg = URLSessionConfiguration.default
        cfg.timeoutIntervalForRequest = 6
        cfg.timeoutIntervalForResource = 8
        return URLSession(configuration: cfg)
    }()

    private override init() {
        super.init()
    }

    public static func categoryDisplayName(_ cat: String) -> String {
        switch cat {
        case "sponsor": return "恰饭赞助"
        case "selfpromo": return "自我推广"
        case "interaction": return "一键三连"
        case "intro": return "片头动画"
        case "outro": return "片尾画面"
        case "preview": return "预告/回顾"
        case "filler": return "离题闲聊"
        case "poi_highlight": return "高能时刻"
        default: return cat
        }
    }

    public static func categoryColor(_ cat: String) -> UIColor {
        switch cat {
        case "sponsor": return UIColor(red: 0.0, green: 0.83, blue: 0.0, alpha: 0.92)
        case "selfpromo": return UIColor(red: 1.0, green: 0.84, blue: 0.0, alpha: 0.92)
        case "interaction": return UIColor(red: 0.80, green: 0.0, blue: 1.0, alpha: 0.92)
        case "intro": return UIColor(red: 0.0, green: 0.86, blue: 0.95, alpha: 0.92)
        case "outro": return UIColor(red: 0.15, green: 0.35, blue: 1.0, alpha: 0.92)
        case "preview": return UIColor(red: 0.0, green: 0.56, blue: 0.88, alpha: 0.92)
        case "filler": return UIColor(red: 0.45, green: 0.0, blue: 1.0, alpha: 0.92)
        case "poi_highlight": return UIColor(red: 1.0, green: 0.09, blue: 0.52, alpha: 0.95)
        default: return UIColor.systemOrange
        }
    }

    @objc public func onPlaybackItemChanged(_ playback: NSObject, oid: Int64, cid: Int64) {
        guard BiliGuardConfigStore.shared.data.sbEnabled, oid > 0 else { return }
        let bvid = BiliAvBvConverter.avToBv(oid)
        guard !bvid.isEmpty else { return }

        lock.lock()
        let same = (bvid == activeBvid && cid == activeCid)
        activePlayback = playback
        if !same {
            activeBvid = bvid
            activeCid = cid
            activeSegments = []
            skippedUUIDs.removeAll()
            lastPromptedUUID = ""
        }
        let cached = cache["\(bvid):\(cid)"]
        lock.unlock()

        if let cached {
            lock.lock()
            activeSegments = cached
            lock.unlock()
            DispatchQueue.main.async { [weak self] in
                self?.refreshSeekbarMarkers()
            }
            return
        }

        if !same {
            DispatchQueue.main.async { [weak self] in
                self?.hideManualPill()
                self?.refreshSeekbarMarkers()
            }
            fetchSegments(bvid: bvid, cid: cid)
        }
    }

    @objc public func onPlaybackTimeUpdate(_ playback: NSObject, currentTime: Double, duration: Double) {
        guard BiliGuardConfigStore.shared.data.sbEnabled, currentTime.isFinite, currentTime >= 0 else { return }

        // Check if currentItem changed silently (e.g. autoplay next video)
        if playback.responds(to: NSSelectorFromString("currentItem")),
           let item = playback.value(forKey: "currentItem") as? NSObject,
           item.responds(to: NSSelectorFromString("oid")) {
            let oid = (item.value(forKey: "oid") as? NSNumber)?.int64Value ?? 0
            let cid = item.responds(to: NSSelectorFromString("cid")) ? ((item.value(forKey: "cid") as? NSNumber)?.int64Value ?? 0) : 0
            if oid > 0 {
                let bvid = BiliAvBvConverter.avToBv(oid)
                lock.lock()
                let changed = (bvid != activeBvid || cid != activeCid)
                lock.unlock()
                if changed {
                    onPlaybackItemChanged(playback, oid: oid, cid: cid)
                }
            }
        }

        lock.lock()
        activePlayback = playback
        if duration > 0 { activeDuration = duration }
        let segs = activeSegments
        let alreadySkipped = skippedUUIDs
        lock.unlock()

        guard !segs.isEmpty else { return }

        var matchedManual: SponsorSegment?

        for seg in segs {
            guard seg.actionType == "skip" || seg.actionType.isEmpty else { continue }
            guard seg.endTime > seg.startTime + 0.4 else { continue }
            if currentTime >= seg.startTime && currentTime < seg.endTime - 0.5 {
                let action = BiliGuardConfigStore.shared.action(forCategory: seg.category)
                switch action {
                case .autoSkip:
                    if !alreadySkipped.contains(seg.uuid) {
                        lock.lock()
                        skippedUUIDs.insert(seg.uuid)
                        lastUndoTarget = currentTime
                        lock.unlock()
                        let saved = max(0, seg.endTime - currentTime)
                        performSeek(on: playback, to: seg.endTime)
                        BiliGuardConfigStore.shared.update { d in
                            d.sbSkipCount += 1
                            d.sbSavedSeconds += saved
                        }
                        DispatchQueue.main.async { [weak self] in
                            self?.showSkipToast(category: seg.category, savedSeconds: saved, undoTo: currentTime)
                        }
                        return
                    }
                case .manualSkip:
                    matchedManual = seg
                case .showOnly, .disabled:
                    break
                }
            }
        }

        DispatchQueue.main.async { [weak self] in
            if let seg = matchedManual {
                self?.showManualPill(segment: seg)
            } else {
                self?.hideManualPill()
            }
        }
    }

    @objc public func onSeekbarUpdated(_ trackView: UIView, duration: Double) {
        lock.lock()
        activeSeekbarTrack = trackView
        if duration > 0 { activeDuration = duration }
        lock.unlock()
        refreshSeekbarMarkers()
    }

    private func performSeek(on playback: NSObject, to target: Double) {
        DispatchQueue.main.async {
            let accSel = NSSelectorFromString("seekTo:withAccurate:")
            if playback.responds(to: accSel), let imp = playback.method(for: accSel) {
                typealias Fn = @convention(c) (AnyObject, Selector, Double, Bool) -> Void
                unsafeBitCast(imp, to: Fn.self)(playback, accSel, target, true)
                return
            }
            let sel = NSSelectorFromString("seekTo:")
            if playback.responds(to: sel), let imp = playback.method(for: sel) {
                typealias Fn = @convention(c) (AnyObject, Selector, Double) -> Void
                unsafeBitCast(imp, to: Fn.self)(playback, sel, target)
            }
        }
    }

    private func fetchSegments(bvid: String, cid: Int64) {
        let cfg = BiliGuardConfigStore.shared.data
        var servers: [String] = []
        let primary = cfg.sbPrimaryServer.trimmingCharacters(in: .whitespacesAndNewlines).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        if !primary.isEmpty { servers.append(primary) }
        for fb in cfg.sbFallbackServers {
            let clean = fb.trimmingCharacters(in: .whitespacesAndNewlines).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            if !clean.isEmpty && !servers.contains(clean) { servers.append(clean) }
        }
        guard !servers.isEmpty else { return }
        fetchFromServers(servers, index: 0, bvid: bvid, cid: cid)
    }

    private func fetchFromServers(_ servers: [String], index: Int, bvid: String, cid: Int64) {
        guard index < servers.count else { return }
        let base = servers[index]
        var comps = URLComponents(string: "\(base)/api/skipSegments")
        var q: [URLQueryItem] = [URLQueryItem(name: "videoID", value: bvid)]
        if cid > 0 { q.append(URLQueryItem(name: "cid", value: String(cid))) }
        let cats = BiliGuardConfigStore.shared.activeSponsorCategories()
        if !cats.isEmpty, let catData = try? JSONSerialization.data(withJSONObject: cats),
           let catStr = String(data: catData, encoding: .utf8) {
            q.append(URLQueryItem(name: "categories", value: catStr))
        }
        comps?.queryItems = q
        guard let url = comps?.url else { return }

        session.dataTask(with: url) { [weak self] data, resp, err in
            guard let self else { return }
            let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
            if code == 404 {
                // No segments for this video on primary
                self.storeSegments([], bvid: bvid, cid: cid)
                return
            }
            guard err == nil, code == 200, let data,
                  let arr = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] else {
                // Try fallback mirror
                self.fetchFromServers(servers, index: index + 1, bvid: bvid, cid: cid)
                return
            }
            let parsed: [SponsorSegment] = arr.compactMap { obj in
                guard let segArr = obj["segment"] as? [Double], segArr.count == 2 else { return nil }
                let uuid = (obj["UUID"] as? String) ?? UUID().uuidString
                let category = (obj["category"] as? String) ?? "sponsor"
                let actionType = (obj["actionType"] as? String) ?? "skip"
                let votes = (obj["votes"] as? Int) ?? 0
                return SponsorSegment(uuid: uuid, category: category, actionType: actionType, startTime: segArr[0], endTime: segArr[1], votes: votes)
            }.sorted { $0.startTime < $1.startTime }
            self.storeSegments(parsed, bvid: bvid, cid: cid)
        }.resume()
    }

    private func storeSegments(_ segments: [SponsorSegment], bvid: String, cid: Int64) {
        lock.lock()
        if cache.count > 120 { cache.removeAll(keepingCapacity: true) }
        cache["\(bvid):\(cid)"] = segments
        if activeBvid == bvid && activeCid == cid {
            activeSegments = segments
        }
        lock.unlock()
        DispatchQueue.main.async { [weak self] in
            self?.refreshSeekbarMarkers()
        }
    }

    // MARK: - Seekbar Colored Segment Overlays

    private func refreshSeekbarMarkers() {
        guard Thread.isMainThread else {
            DispatchQueue.main.async { [weak self] in self?.refreshSeekbarMarkers() }
            return
        }
        lock.lock()
        let track = activeSeekbarTrack
        let segs = activeSegments
        let duration = activeDuration
        lock.unlock()

        guard let track else { return }
        let overlayTag = 0xB5B001
        track.viewWithTag(overlayTag)?.removeFromSuperview()
        guard BiliGuardConfigStore.shared.data.sbEnabled, duration > 1, !segs.isEmpty, track.bounds.width > 10 else { return }

        let overlay = UIView(frame: track.bounds)
        overlay.tag = overlayTag
        overlay.isUserInteractionEnabled = false
        overlay.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        overlay.clipsToBounds = true
        overlay.layer.cornerRadius = track.layer.cornerRadius

        let w = track.bounds.width
        let h = max(track.bounds.height, 2.5)
        for seg in segs {
            let action = BiliGuardConfigStore.shared.action(forCategory: seg.category)
            if action == .disabled { continue }
            let startFrac = max(0, min(1, seg.startTime / duration))
            let endFrac = max(startFrac, min(1, seg.endTime / duration))
            let barX = CGFloat(startFrac) * w
            let barW = max(3, CGFloat(endFrac - startFrac) * w)
            let bar = UIView(frame: CGRect(x: barX, y: 0, width: barW, height: h))
            bar.backgroundColor = Self.categoryColor(seg.category)
            overlay.addSubview(bar)
        }
        track.addSubview(overlay)
    }

    // MARK: - Skip Toast & Manual Skip Pill

    private static func keyWindow() -> UIWindow? {
        UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap { $0.windows }
            .first(where: { $0.isKeyWindow })
    }

    private func showSkipToast(category: String, savedSeconds: Double, undoTo: Double) {
        toastHideWork?.cancel()
        toastView?.removeFromSuperview()
        guard let win = Self.keyWindow() else { return }

        let pill = UIView()
        pill.backgroundColor = UIColor(white: 0.08, alpha: 0.86)
        pill.layer.cornerRadius = 18
        pill.layer.borderWidth = 0.5
        pill.layer.borderColor = UIColor(white: 1, alpha: 0.16).cgColor
        pill.translatesAutoresizingMaskIntoConstraints = false

        let dot = UIView()
        dot.backgroundColor = Self.categoryColor(category)
        dot.layer.cornerRadius = 4
        dot.translatesAutoresizingMaskIntoConstraints = false

        let label = UILabel()
        let secs = Int(round(savedSeconds))
        label.text = "已空降跳过\(Self.categoryDisplayName(category)) (\(secs)s)"
        label.font = UIFont.systemFont(ofSize: 13, weight: .medium)
        label.textColor = .white
        label.translatesAutoresizingMaskIntoConstraints = false

        let undoBtn = UIButton(type: .system)
        undoBtn.setTitle("撤销", for: .normal)
        undoBtn.titleLabel?.font = UIFont.systemFont(ofSize: 13, weight: .semibold)
        undoBtn.setTitleColor(UIColor(red: 0.45, green: 0.78, blue: 1.0, alpha: 1.0), for: .normal)
        undoBtn.translatesAutoresizingMaskIntoConstraints = false
        undoBtn.addTarget(self, action: #selector(handleUndoTap), for: .touchUpInside)

        pill.addSubview(dot)
        pill.addSubview(label)
        pill.addSubview(undoBtn)
        win.addSubview(pill)

        NSLayoutConstraint.activate([
            dot.leadingAnchor.constraint(equalTo: pill.leadingAnchor, constant: 12),
            dot.centerYAnchor.constraint(equalTo: pill.centerYAnchor),
            dot.widthAnchor.constraint(equalToConstant: 8),
            dot.heightAnchor.constraint(equalToConstant: 8),

            label.leadingAnchor.constraint(equalTo: dot.trailingAnchor, constant: 8),
            label.centerYAnchor.constraint(equalTo: pill.centerYAnchor),

            undoBtn.leadingAnchor.constraint(equalTo: label.trailingAnchor, constant: 10),
            undoBtn.trailingAnchor.constraint(equalTo: pill.trailingAnchor, constant: -12),
            undoBtn.centerYAnchor.constraint(equalTo: pill.centerYAnchor),

            pill.heightAnchor.constraint(equalToConstant: 36),
            pill.centerXAnchor.constraint(equalTo: win.centerXAnchor),
            pill.topAnchor.constraint(equalTo: win.safeAreaLayoutGuide.topAnchor, constant: 14),
        ])

        pill.alpha = 0
        UIView.animate(withDuration: 0.2) { pill.alpha = 1 }
        toastView = pill
        lastUndoTarget = undoTo

        let work = DispatchWorkItem { [weak self, weak pill] in
            UIView.animate(withDuration: 0.25, animations: {
                pill?.alpha = 0
            }, completion: { _ in
                pill?.removeFromSuperview()
                if self?.toastView === pill { self?.toastView = nil }
            })
        }
        toastHideWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 4.0, execute: work)
    }

    @objc private func handleUndoTap() {
        toastHideWork?.cancel()
        toastView?.removeFromSuperview()
        toastView = nil
        lock.lock()
        let playback = activePlayback
        let target = lastUndoTarget
        lock.unlock()
        if let playback, let target {
            performSeek(on: playback, to: max(0, target - 0.3))
        }
    }

    private func showManualPill(segment: SponsorSegment) {
        if currentManualSegment?.uuid == segment.uuid && manualPillView != nil { return }
        hideManualPill()
        guard let win = Self.keyWindow() else { return }

        currentManualSegment = segment
        let btn = UIButton(type: .system)
        btn.setTitle("空降跳过\(Self.categoryDisplayName(segment.category)) →", for: .normal)
        btn.titleLabel?.font = UIFont.systemFont(ofSize: 13, weight: .semibold)
        btn.setTitleColor(.white, for: .normal)
        btn.backgroundColor = UIColor(white: 0.1, alpha: 0.85)
        btn.layer.cornerRadius = 17
        btn.layer.borderWidth = 1
        btn.layer.borderColor = Self.categoryColor(segment.category).cgColor
        btn.contentEdgeInsets = UIEdgeInsets(top: 7, left: 14, bottom: 7, right: 14)
        btn.translatesAutoresizingMaskIntoConstraints = false
        btn.addTarget(self, action: #selector(handleManualSkipTap), for: .touchUpInside)

        win.addSubview(btn)
        NSLayoutConstraint.activate([
            btn.trailingAnchor.constraint(equalTo: win.safeAreaLayoutGuide.trailingAnchor, constant: -16),
            btn.topAnchor.constraint(equalTo: win.safeAreaLayoutGuide.topAnchor, constant: 60),
        ])
        manualPillView = btn
    }

    private func hideManualPill() {
        manualPillView?.removeFromSuperview()
        manualPillView = nil
        currentManualSegment = nil
    }

    @objc private func handleManualSkipTap() {
        guard let seg = currentManualSegment else { return }
        lock.lock()
        let playback = activePlayback
        skippedUUIDs.insert(seg.uuid)
        lock.unlock()
        hideManualPill()
        if let playback {
            performSeek(on: playback, to: seg.endTime)
        }
    }
}
