import Foundation

public struct GuardCommentItem {
    public let rpid: String
    public let uid: String
    public let uname: String
    public let level: Int
    public let content: String
    public let like: Int
    public let rcount: Int
    public let hasShopCard: Bool
    public let officialLabel: String

    public init(
        rpid: String,
        uid: String,
        uname: String,
        level: Int,
        content: String,
        like: Int,
        rcount: Int,
        hasShopCard: Bool = false,
        officialLabel: String = ""
    ) {
        self.rpid = rpid
        self.uid = uid
        self.uname = uname
        self.level = level
        self.content = content
        self.like = like
        self.rcount = rcount
        self.hasShopCard = hasShopCard
        self.officialLabel = officialLabel
    }
}

public struct GuardVerdict {
    public let blocked: Bool
    public let category: String
    public let reason: String
    public let score: Int
    public let rememberUid: String?

    public static let allowed = GuardVerdict(blocked: false, category: "", reason: "", score: 0, rememberUid: nil)
}

public struct HiddenCommentRecord {
    public let rpid: String
    public let uid: String
    public let uname: String
    public let level: Int
    public let like: Int
    public let rcount: Int
    public let content: String
    public let category: String
    public let reason: String
    public let timestamp: Date
}

@objc public final class BiliGuardEngine: NSObject {
    @objc public static let shared = BiliGuardEngine()
    public static let hiddenCountDidChangeNotification = Notification.Name("BiliGuardHiddenCountDidChange")

    private let lock = NSLock()
    private var config: BiliGuardConfigData = BiliGuardConfigStore.shared.data
    private var knownBotUids: Set<String> = []
    private var knownBotNames: Set<String> = []
    private var subscribedUids: Set<String> = []
    private var autoRememberedBotUids: Set<String> = []

    private var officialLabelRe: NSRegularExpression?
    private var masterFalsePositiveRe: NSRegularExpression?
    private var replyPrefixRe: NSRegularExpression?
    private var mentionRe: NSRegularExpression?

    private var aiNameRules: [(regex: NSRegularExpression, weight: Int, label: String, solid: Bool)] = []
    private var dafeiyuTextRules: [(regex: NSRegularExpression, weight: Int, label: String, solid: Bool)] = []
    private var aiPhrases: [(regex: NSRegularExpression, weight: Int, label: String, solid: Bool)] = []

    private var humanCasualRe: NSRegularExpression?
    private var biliEmojiRe: NSRegularExpression?
    private var timestampRe: NSRegularExpression?
    private var listMarkerRe: NSRegularExpression?
    private var quotePairRe: NSRegularExpression?
    private var defaultNameRe: NSRegularExpression?

    private var spamHardRes: [NSRegularExpression] = []
    private var spamWeakRes: [NSRegularExpression] = []
    private var attackRes: [NSRegularExpression] = []
    private var trollCommentRes: [NSRegularExpression] = []
    private var trollDanmakuRes: [NSRegularExpression] = []
    private var topicPacks: [(key: String, enabled: Bool, label: String, regexes: [NSRegularExpression])] = []
    private var customKeywords: [String] = []
    private var customRegexes: [NSRegularExpression] = []
    private var blockedUids: Set<String> = []
    private var blockedDanmakuHashes: Set<String> = []
    private var whitelistedUids: Set<String> = []
    private var whitelistedRpids: Set<String> = []

    private var seenRepeatsByOid: [String: [String: Int]] = [:]
    private var hiddenByOid: [String: [HiddenCommentRecord]] = [:]
    private var hiddenRpidSetByOid: [String: Set<String>] = [:]

    private override init() {
        super.init()
        recompile()
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleConfigChange),
            name: BiliGuardConfigStore.didChangeNotification,
            object: nil
        )
    }

    @objc private func handleConfigChange() {
        recompile()
    }

    private static func compile(_ pattern: String) -> NSRegularExpression? {
        try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive])
    }

    private func recompile() {
        lock.lock()
        defer { lock.unlock() }
        let cfg = BiliGuardConfigStore.shared.data
        config = cfg
        knownBotUids = Set(cfg.knownBotUids)
        knownBotNames = Set(cfg.knownBotNames.map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() })
        subscribedUids = BiliGuardConfigStore.shared.subscribedUids
        autoRememberedBotUids = Set(cfg.autoRememberedBotUids)

        officialLabelRe = Self.compile("(?:^|[\\s|｜·•:：（）()])(?:ai\\s*生成|ai\\s*创作|ai\\s*合成|由\\s*ai\\s*生成|内容由\\s*ai\\s*生成|ai\\s*辅助生成)(?=$|[\\s|｜·•:：（）()])")
        masterFalsePositiveRe = Self.compile("主人格|主人翁|女主人|男主人|主人公|主人设")
        replyPrefixRe = Self.compile("^\\s*回复\\s*@[^:：\\n]{1,40}?\\s*[:：]\\s*")
        mentionRe = Self.compile("@[^\\s@:：，,。！!?？]{1,24}")

        aiNameRules = cfg.aiNameRules.compactMap { p in
            guard let re = Self.compile(p.pattern) else { return nil }
            return (re, p.weight, p.label, p.solid)
        }
        dafeiyuTextRules = cfg.dafeiyuTextRules.compactMap { p in
            guard let re = Self.compile(p.pattern) else { return nil }
            return (re, p.weight, p.label, p.solid)
        }
        aiPhrases = cfg.aiPhrases.compactMap { p in
            guard let re = Self.compile(p.pattern) else { return nil }
            return (re, p.weight, p.label, p.solid)
        }

        humanCasualRe = Self.compile("(?:哈哈|笑死|绷不住|卧槽|我靠|牛逼|好家伙|确实啊|离谱|绝了|太草了|草生|难绷|真香|泪目|爷青回)")
        biliEmojiRe = Self.compile("\\[[\\u4e00-\\u9fa5a-zA-Z0-9_]{1,12}\\]")
        timestampRe = Self.compile("\\b\\d{1,2}[:：]\\d{2}\\b")
        listMarkerRe = Self.compile("(?:^|\\s)(?:[1-9][\\.、\\)]|[①②③④⑤])")
        quotePairRe = Self.compile("(?:「[^」]{1,18}」|“[^”]{1,18}”)")
        defaultNameRe = Self.compile("^bili_\\d+$")

        spamHardRes = cfg.spamHardRegexes.compactMap(Self.compile)
        spamWeakRes = cfg.spamWeakRegexes.compactMap(Self.compile)
        attackRes = cfg.attackRegexes.compactMap(Self.compile)
        trollCommentRes = cfg.trollCommentRegexes.compactMap(Self.compile)
        trollDanmakuRes = cfg.trollDanmakuRegexes.compactMap(Self.compile)
        topicPacks = cfg.topicPacks.map { key, pack in
            (key, pack.enabled, pack.label, pack.regexes.compactMap(Self.compile))
        }
        customKeywords = cfg.customKeywords.map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }.filter { !$0.isEmpty }
        customRegexes = cfg.customRegexes.compactMap(Self.compile)
        blockedUids = Set(cfg.blockedUids)
        blockedDanmakuHashes = Set(cfg.blockedDanmakuHashes)
        whitelistedUids = Set(cfg.whitelistedUids)
        whitelistedRpids = Set(cfg.whitelistedRpids)
    }

    private static func matches(_ re: NSRegularExpression?, in text: String) -> Bool {
        guard let re else { return false }
        let range = NSRange(text.startIndex..<text.endIndex, in: text)
        return re.firstMatch(in: text, options: [], range: range) != nil
    }

    private static func matchCount(_ re: NSRegularExpression?, in text: String) -> Int {
        guard let re else { return 0 }
        let range = NSRange(text.startIndex..<text.endIndex, in: text)
        return re.numberOfMatches(in: text, options: [], range: range)
    }

    private static func replacing(_ re: NSRegularExpression?, in text: String, with template: String) -> String {
        guard let re else { return text }
        let range = NSRange(text.startIndex..<text.endIndex, in: text)
        return re.stringByReplacingMatches(in: text, options: [], range: range, withTemplate: template)
    }

    public static func normalize(_ raw: String) -> String {
        let stripped = raw.replacingOccurrences(of: "[\\u200B-\\u200D\\uFEFF]", with: "", options: .regularExpression)
        return stripped.replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public func evaluateComment(_ item: GuardCommentItem, oid: String = "default") -> GuardVerdict {
        lock.lock()
        defer { lock.unlock() }

        guard config.guardEnabled else { return .allowed }
        if (!item.rpid.isEmpty && whitelistedRpids.contains(item.rpid)) ||
            (!item.uid.isEmpty && whitelistedUids.contains(item.uid)) {
            return .allowed
        }
        if !item.uid.isEmpty && blockedUids.contains(item.uid) {
            return GuardVerdict(blocked: true, category: "blocked_uid", reason: "已屏蔽用户(\(item.uid))", score: 100, rememberUid: nil)
        }
        if !item.uid.isEmpty && subscribedUids.contains(item.uid) {
            return GuardVerdict(blocked: true, category: "subscribed_uid", reason: "社区黑名单订阅(\(item.uid))", score: 100, rememberUid: nil)
        }
        if !item.uid.isEmpty && autoRememberedBotUids.contains(item.uid) {
            return GuardVerdict(blocked: true, category: "ai_bot", reason: "已记忆大肥鱼/AI号(\(item.uid))", score: 95, rememberUid: nil)
        }

        let uname = item.uname.trimmingCharacters(in: .whitespacesAndNewlines)
        if config.knownBotsEnabled {
            if (!item.uid.isEmpty && knownBotUids.contains(item.uid)) ||
                (!uname.isEmpty && knownBotNames.contains(uname.lowercased())) {
                return GuardVerdict(blocked: true, category: "known_bot", reason: "已知AI总结机器人(\(uname.isEmpty ? item.uid : uname))", score: 100, rememberUid: nil)
            }
        }

        let text = Self.normalize(item.content)
        if text.isEmpty && !item.hasShopCard && item.officialLabel.isEmpty { return .allowed }

        // Strip "回复 @xxx :" and @mentions to prevent false positives on humans replying to bots
        let noPrefix = Self.replacing(replyPrefixRe, in: text, with: "")
        let body = Self.normalize(Self.replacing(mentionRe, in: noPrefix, with: " "))
        let lower = body.lowercased()

        for kw in customKeywords where lower.contains(kw) {
            return GuardVerdict(blocked: true, category: "custom", reason: "自定义屏蔽词「\(kw)」", score: 100, rememberUid: nil)
        }
        for re in customRegexes where Self.matches(re, in: body) {
            return GuardVerdict(blocked: true, category: "custom", reason: "自定义正则", score: 100, rememberUid: nil)
        }

        // 1. Spam / promo / repeat bots
        if config.spamBotEnabled {
            if item.hasShopCard {
                return GuardVerdict(blocked: true, category: "spam_bot", reason: "评论区带货/推广卡片", score: 95, rememberUid: nil)
            }
            for re in spamHardRes where Self.matches(re, in: body) {
                return GuardVerdict(blocked: true, category: "spam_bot", reason: "引流/广告机器人", score: 95, rememberUid: nil)
            }
            let isDefaultName = Self.matches(defaultNameRe, in: uname)
            if item.level <= config.spamLowLevelMax || isDefaultName {
                for re in spamWeakRes where Self.matches(re, in: body) {
                    return GuardVerdict(blocked: true, category: "spam_bot", reason: "低级引流号(LV\(item.level))", score: 85, rememberUid: nil)
                }
            }
            if body.count >= 8 {
                let key = body.replacingOccurrences(of: "[^\\u4e00-\\u9fa5a-zA-Z0-9]", with: "", options: .regularExpression).lowercased()
                if key.count >= 8 {
                    var dict = seenRepeatsByOid[oid] ?? [:]
                    let next = (dict[key] ?? 0) + 1
                    dict[key] = next
                    if dict.count > 400 { dict.removeAll(keepingCapacity: true) }
                    seenRepeatsByOid[oid] = dict
                    if next >= 3 {
                        return GuardVerdict(blocked: true, category: "spam_bot", reason: "复读水军(×\(next))", score: 90, rememberUid: nil)
                    }
                }
            }
        }

        // 2. Controversial / ratioed / flame comments
        if config.controversyEnabled {
            let like = max(0, item.like)
            let rcount = max(0, item.rcount)
            if rcount >= config.controversyMinReplies &&
                Double(rcount) / Double(max(like, 1)) >= config.controversyRatio {
                return GuardVerdict(blocked: true, category: "controversy", reason: "争议吵架楼(\(like)赞/\(rcount)回复)", score: 92, rememberUid: nil)
            }
            if like <= config.controversyLowLikeMax && rcount >= config.controversyLowLikeMinReplies {
                return GuardVerdict(blocked: true, category: "controversy", reason: "低赞多回复争议(\(like)赞/\(rcount)回复)", score: 90, rememberUid: nil)
            }
            for re in attackRes where Self.matches(re, in: body) {
                return GuardVerdict(blocked: true, category: "controversy", reason: "戾气/人身攻击", score: 88, rememberUid: nil)
            }
        }

        // 3. Troll / bait comments
        if config.trollBaitEnabled {
            for re in trollCommentRes where Self.matches(re, in: body) {
                return GuardVerdict(blocked: true, category: "troll_bait", reason: "串子/钓鱼引战", score: 86, rememberUid: nil)
            }
        }

        // 4. Topic packs
        for pack in topicPacks where pack.enabled {
            for re in pack.regexes where Self.matches(re, in: body) {
                return GuardVerdict(blocked: true, category: "topic_\(pack.key)", reason: pack.label, score: 80, rememberUid: nil)
            }
        }

        // 5. Dafeiyu + DeepSeek/LLM AI bot multi-signal scorer
        if config.aiBotEnabled {
            if !item.officialLabel.isEmpty && Self.matches(officialLabelRe, in: item.officialLabel) {
                return GuardVerdict(blocked: true, category: "ai_bot", reason: "官方AI标识", score: 100, rememberUid: item.uid.isEmpty ? nil : item.uid)
            }

            var score = 0
            var signals: [String] = []
            var hasSolid = false

            // 5a. Nickname rules (diminishing returns)
            let nameHits = aiNameRules.filter { !uname.isEmpty && Self.matches($0.regex, in: uname) }.sorted { $0.weight > $1.weight }
            if let first = nameHits.first {
                score += first.weight
                signals.append(first.label)
                if first.solid { hasSolid = true }
                if nameHits.count >= 2 {
                    score += Int(round(Double(nameHits[1].weight) * 0.4))
                    signals.append(nameHits[1].label)
                    if nameHits[1].solid { hasSolid = true }
                }
            }

            // 5b. Dafeiyu persona text rules (clean false-positive master words first)
            let cleanBody = Self.replacing(masterFalsePositiveRe, in: body, with: "")
            let dfyHits = dafeiyuTextRules.filter { Self.matches($0.regex, in: cleanBody) }.sorted { $0.weight > $1.weight }
            if let first = dfyHits.first {
                score += first.weight
                signals.append(first.label)
                if first.solid { hasSolid = true }
                if dfyHits.count >= 2 {
                    score += Int(round(Double(dfyHits[1].weight) * 0.5))
                    signals.append(dfyHits[1].label)
                    if dfyHits[1].solid { hasSolid = true }
                }
            }

            // 5c. Generic LLM phrasing
            var phraseHits = 0
            for p in aiPhrases where Self.matches(p.regex, in: cleanBody) {
                score += p.weight
                signals.append(p.label)
                phraseHits += 1
                if p.solid { hasSolid = true }
            }
            if phraseHits >= 3 { hasSolid = true }

            // 5d. Formatting fingerprints
            let emDashCount = cleanBody.components(separatedBy: "——").count - 1
            if emDashCount >= 2 {
                score += 26
                signals.append("破折号×\(emDashCount)")
            } else if emDashCount == 1 {
                score += 12
                signals.append("破折号")
            }
            let listCount = Self.matchCount(listMarkerRe, in: cleanBody)
            if listCount >= 2 {
                score += 22
                signals.append("分点×\(listCount)")
                hasSolid = true
            }
            let quoteCount = Self.matchCount(quotePairRe, in: cleanBody)
            if quoteCount >= 3 {
                score += 12
                signals.append("高频引号×\(quoteCount)")
            }
            let hasEmoji = Self.matches(biliEmojiRe, in: text)
            let hasTs = Self.matches(timestampRe, in: cleanBody)
            let hasCasual = Self.matches(humanCasualRe, in: cleanBody)
            let formalPunctCount = cleanBody.filter { $0 == "。" || $0 == "；" || $0 == "：" }.count
            if cleanBody.count >= 65 && cleanBody.count <= 450 && formalPunctCount >= 2 && !hasEmoji && !hasCasual {
                score += 18
                signals.append("规范无口语")
            }
            if item.level <= 2 && cleanBody.count >= 80 && formalPunctCount >= 2 {
                score += 16
                signals.append("LV\(item.level)小作文")
            } else if item.level <= 3 && score >= 25 {
                score += 12
                signals.append("LV\(item.level)新号")
            }
            if Self.matches(defaultNameRe, in: uname) && cleanBody.count >= 50 {
                score += 12
                signals.append("默认名")
            }
            if hasEmoji { score -= 16 }
            if hasTs { score -= 16 }
            if hasCasual { score -= 12 }
            if item.like >= config.aiHighLikeProtection && Double(max(0, item.rcount)) / Double(max(item.like, 1)) < 0.25 {
                score -= 15
            }
            if !hasSolid {
                score = min(score, config.aiWeakOnlyMaxScore)
            }
            score = max(0, min(99, score))
            if score >= config.aiScoreThreshold {
                let topSignals = signals.prefix(3).joined(separator: "+")
                let remember = (!item.uid.isEmpty && score >= config.aiAutoMemoryThreshold) ? item.uid : nil
                if let remember {
                    autoRememberedBotUids.insert(remember)
                }
                return GuardVerdict(blocked: true, category: "ai_bot", reason: "大肥鱼/AI机器人(\(score)分: \(topSignals))", score: score, rememberUid: remember)
            }
        }

        return .allowed
    }

    public func recordHidden(_ item: GuardCommentItem, verdict: GuardVerdict, oid: String) {
        if let uidToRemember = verdict.rememberUid {
            DispatchQueue.global(qos: .utility).async {
                BiliGuardConfigStore.shared.rememberBotUid(uidToRemember)
            }
        }
        lock.lock()
        var seen = hiddenRpidSetByOid[oid] ?? Set<String>()
        let key = item.rpid.isEmpty ? "\(item.uid):\(item.content.prefix(32))" : item.rpid
        var inserted = false
        if !seen.contains(key) {
            seen.insert(key)
            hiddenRpidSetByOid[oid] = seen
            var list = hiddenByOid[oid] ?? []
            list.append(HiddenCommentRecord(
                rpid: item.rpid,
                uid: item.uid,
                uname: item.uname.isEmpty ? "用户\(item.uid)" : item.uname,
                level: item.level,
                like: item.like,
                rcount: item.rcount,
                content: String(item.content.prefix(240)),
                category: verdict.category,
                reason: verdict.reason,
                timestamp: Date()
            ))
            if list.count > 200 { list.removeFirst(list.count - 200) }
            hiddenByOid[oid] = list
            inserted = true
        }
        lock.unlock()
        if inserted {
            DispatchQueue.main.async {
                NotificationCenter.default.post(name: Self.hiddenCountDidChangeNotification, object: nil, userInfo: ["oid": oid])
            }
        }
    }

    public func hiddenRecords(forOid oid: String) -> [HiddenCommentRecord] {
        lock.lock()
        defer { lock.unlock() }
        return hiddenByOid[oid] ?? []
    }

    @objc public func hiddenCount(forOid oid: String) -> Int {
        lock.lock()
        defer { lock.unlock() }
        return hiddenByOid[oid]?.count ?? 0
    }

    // MARK: - ObjC Bridge for BFCCommentBaseListVM Filtering

    @objc public func filterCommentModels(_ models: NSArray, oid: String?) -> NSArray {
        let key = (oid?.isEmpty == false) ? oid! : "default"
        guard BiliGuardConfigStore.shared.data.guardEnabled else { return models }
        let kept = NSMutableArray(capacity: models.count)
        for obj in models {
            guard let model = obj as? NSObject else {
                kept.add(obj)
                continue
            }
            let clsName = NSStringFromClass(type(of: model))
            guard clsName.contains("Comment") && model.responds(to: NSSelectorFromString("rpid")) else {
                kept.add(obj)
                continue
            }
            if let item = extractCommentItem(from: model) {
                let verdict = evaluateComment(item, oid: key)
                if verdict.blocked {
                    recordHidden(item, verdict: verdict, oid: key)
                    continue
                }
            }
            filterSubComments(of: model, oid: key)
            kept.add(obj)
        }
        return kept
    }

    private func filterSubComments(of model: NSObject, oid: String) {
        let sel = NSSelectorFromString("displayingSubComments")
        guard model.responds(to: sel),
              let rawSubs = model.value(forKey: "displayingSubComments") as? NSMutableArray,
              rawSubs.count > 0 else { return }
        var toRemove: [Int] = []
        for idx in 0..<rawSubs.count {
            guard let sub = rawSubs[idx] as? NSObject,
                  let item = extractCommentItem(from: sub) else { continue }
            let verdict = evaluateComment(item, oid: oid)
            if verdict.blocked {
                recordHidden(item, verdict: verdict, oid: oid)
                toRemove.append(idx)
            }
        }
        for idx in toRemove.reversed() {
            rawSubs.removeObject(at: idx)
        }
    }

    private func extractCommentItem(from model: NSObject) -> GuardCommentItem? {
        func int64Val(_ key: String) -> Int64 {
            guard model.responds(to: NSSelectorFromString(key)),
                  let num = model.value(forKey: key) as? NSNumber else { return 0 }
            return num.int64Value
        }
        func strVal(_ key: String) -> String {
            guard model.responds(to: NSSelectorFromString(key)),
                  let s = model.value(forKey: key) as? String else { return "" }
            return s
        }
        let rpid = int64Val("rpid")
        let uid = int64Val("mid")
        let msg = strVal("message").isEmpty ? strVal("originMessage") : strVal("message")
        var nick = strVal("nick")
        if nick.isEmpty { nick = strVal("commentContentNickName") }
        let level = Int(int64Val("userLevel"))
        let like = Int(int64Val("like"))
        let rcount = Int(int64Val("totalReplyCount"))
        var hasShopCard = false
        if model.responds(to: NSSelectorFromString("jumpURLDict")),
           let dict = model.value(forKey: "jumpURLDict") as? NSDictionary,
           dict.count > 0 {
            let desc = dict.description.lowercased()
            if desc.contains("mall.bilibili") || desc.contains("taobao") || desc.contains("jd.com") || desc.contains("goods") {
                hasShopCard = true
            }
        }
        var officialLabel = ""
        if model.responds(to: NSSelectorFromString("cardLabels")),
           let labels = model.value(forKey: "cardLabels") as? NSArray,
           labels.count > 0 {
            officialLabel = labels.componentsJoined(by: " ")
        }
        if msg.isEmpty && !hasShopCard && officialLabel.isEmpty { return nil }
        return GuardCommentItem(
            rpid: rpid > 0 ? String(rpid) : "",
            uid: uid > 0 ? String(uid) : "",
            uname: nick,
            level: level,
            content: msg,
            like: like,
            rcount: rcount,
            hasShopCard: hasShopCard,
            officialLabel: officialLabel
        )
    }

    // MARK: - ObjC Bridge for BBPlayerDanmakuBlockService

    @objc public func extraDanmakuPatterns() -> NSSet {
        lock.lock()
        defer { lock.unlock() }
        guard config.guardEnabled && config.danmakuGuardEnabled else { return NSSet() }
        var patterns = Set<String>(config.trollDanmakuRegexes)
        for pack in topicPacks where pack.enabled && pack.key != "lowEffort" {
            for re in pack.regexes { patterns.insert(re.pattern) }
        }
        for re in customRegexes { patterns.insert(re.pattern) }
        return NSSet(set: patterns)
    }

    @objc public func extraDanmakuRegexObjects() -> NSSet {
        lock.lock()
        defer { lock.unlock() }
        guard config.guardEnabled && config.danmakuGuardEnabled else { return NSSet() }
        var set = Set<NSRegularExpression>(trollDanmakuRes)
        for pack in topicPacks where pack.enabled && pack.key != "lowEffort" {
            for re in pack.regexes { set.insert(re) }
        }
        for re in customRegexes { set.insert(re) }
        return NSSet(set: set)
    }

    @objc public func extraDanmakuKeywords() -> NSSet {
        lock.lock()
        defer { lock.unlock() }
        guard config.guardEnabled && config.danmakuGuardEnabled else { return NSSet() }
        return NSSet(array: customKeywords)
    }

    @objc public func extraDanmakuBlockedHashes() -> NSSet {
        lock.lock()
        defer { lock.unlock() }
        guard config.guardEnabled && config.danmakuGuardEnabled else { return NSSet() }
        return NSSet(set: blockedDanmakuHashes)
    }
}
