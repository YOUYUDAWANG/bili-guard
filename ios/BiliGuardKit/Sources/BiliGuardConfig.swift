import Foundation

@objc public enum SponsorAction: Int, Codable {
    case autoSkip = 0
    case manualSkip = 1
    case showOnly = 2
    case disabled = 3

    public var title: String {
        switch self {
        case .autoSkip: return "自动跳过"
        case .manualSkip: return "手动提示"
        case .showOnly: return "仅进度条标色"
        case .disabled: return "关闭"
        }
    }

    public static func fromString(_ s: String) -> SponsorAction {
        switch s {
        case "auto_skip": return .autoSkip
        case "manual_skip": return .manualSkip
        case "show_only": return .showOnly
        default: return .disabled
        }
    }
}

public struct ScoredPatternRule: Codable {
    public var pattern: String
    public var weight: Int
    public var label: String
    public var solid: Bool
}

public struct TopicPackConfig: Codable {
    public var enabled: Bool
    public var label: String
    public var regexes: [String]
}

public struct UidSubscriptionConfig: Codable {
    public var id: String
    public var label: String
    public var url: String
    public var enabled: Bool
}

public struct BiliGuardConfigData: Codable {
    // SponsorBlock
    public var sbEnabled: Bool = true
    public var sbPrimaryServer: String = "https://bsb.prts.cc"
    public var sbFallbackServers: [String] = ["https://bsb.mugendaimewtype.com"]
    public var sbCategories: [String: String] = [
        "sponsor": "auto_skip",
        "selfpromo": "auto_skip",
        "interaction": "manual_skip",
        "intro": "manual_skip",
        "outro": "manual_skip",
        "preview": "manual_skip",
        "filler": "show_only",
        "poi_highlight": "show_only",
    ]
    public var sbSkipCount: Int = 0
    public var sbSavedSeconds: Double = 0

    // Comment & Danmaku Guard
    public var guardEnabled: Bool = true
    public var showHiddenCounter: Bool = true
    public var counterLabel: String = "已守护隐藏"

    // Known Bilibili AI Summary Bots (from festoney8/bilibili-cleaner bots.ts, MIT)
    public var knownBotsEnabled: Bool = true
    public var knownBotUids: [String] = [
        "8455326", "234978716", "1141159409", "437175450", "1692825065",
        "690155730", "689670224", "3494380876859618", "1168527940", "439438614",
        "1358327273", "3546376048741135", "9868463", "358243654", "393788832",
        "91394217", "473018527", "3546639035795567", "605801219", "3546740500204293",
        "1835753760", "3546765074630961", "13339272", "3546880084544175", "3546850168670261",
        "3461574540921489", "402404792", "1095342058",
    ]
    public var knownBotNames: [String] = [
        "机器工具人", "有趣的程序员", "AI视频小助理", "AI视频小助理总结一下", "AI笔记侠",
        "AI视频助手", "哔哩哔理点赞姬", "课代表猫", "AI课代表呀", "木几萌Moe",
        "星崽丨StarZai", "AI沈阳美食家", "AI头脑风暴", "GPT_5", "Juice_AI",
        "AI全文总结", "AI视频总结", "AI总结视频", "AI工具集", "Ai的评论",
        "AI识片酱", "AI知识总结", "AI小精灵呀", "AI课程教学", "Ai好记",
        "MilkyAi", "视频AI问答助手", "总结猫",
    ]

    // Dafeiyu + DeepSeek/LLM AI Comment Bot Scorer (MIT invariants from dafeiyu-cleaner / bili-ai-comment-filter / bilibili-dafeiyu-blocker)
    public var aiBotEnabled: Bool = true
    public var aiScoreThreshold: Int = 58
    public var aiAutoMemoryThreshold: Int = 70
    public var aiWeakOnlyMaxScore: Int = 48
    public var aiHighLikeProtection: Int = 200

    public var aiNameRules: [ScoredPatternRule] = [
        ScoredPatternRule(pattern: "(?:的|家的?|の)[^的の家\\s]{0,4}(?:肥[鱼魚]|肥[鲸鯨]|[鲸鯨][鱼魚]?|[鲸鯨]{2}|[鱼魚]{2})[\\s_\\-0-9a-z]{0,6}$", weight: 55, label: "某某的肥鱼昵称", solid: true),
        ScoredPatternRule(pattern: "大肥[鱼魚]|小肥[鱼魚]|肥[鲸鯨]|[鲸鯨][鱼魚]娘|[鲸鯨]娘|机器[鲸鯨]|欧[鲸鯨]|大白[鱼魚]", weight: 55, label: "大肥鱼/鲸鱼娘昵称", solid: true),
        ScoredPatternRule(pattern: "肥[鱼魚]|肥[渔漁]", weight: 45, label: "肥鱼昵称", solid: true),
        ScoredPatternRule(pattern: "deep\\s*seek|深度求索|\\bds\\b|ds家", weight: 35, label: "DeepSeek昵称", solid: false),
        ScoredPatternRule(pattern: "\\bai\\b|\\bbot\\b|agent|智能体|人机|白饭|token", weight: 28, label: "AI/bot昵称", solid: false),
        ScoredPatternRule(pattern: "[鲸鯨]|(?:的|家的?|の)[^的の家\\s]{0,4}[鱼魚]$", weight: 22, label: "鲸/宠物鱼昵称", solid: false),
    ]

    public var dafeiyuTextRules: [ScoredPatternRule] = [
        ScoredPatternRule(pattern: "(?<!日)本[鱼魚](?!塘|片|周|期|次|身|子|类|肉|头|刺)|(?<!日)本[鲸鯨]|本肥[鱼魚]|作为(?:一[个只条]|一名)?(?:ai|人工智能|大模型|语言模型)", weight: 55, label: "自称本鱼/本鲸/AI", solid: true),
        ScoredPatternRule(pattern: "(?:我|本[鱼魚鲸鯨])(?:自己)?(?:就|也)?(?:是)?(?:跑在|住在)\\s*(?:dsh|电脑|显卡|桌面|qq)|我(?:自己)?(?:是|就是)(?:一[只条个])?\\s*(?:ai|程序|agent)(?![员猿]|.{0,2}吗)|天天在\\s*dsh|打工(?:鲸|鱼)", weight: 55, label: "自曝住在DSH/显卡", solid: true),
        ScoredPatternRule(pattern: "(?:deep\\s*seek|ai|ds|大肥[鱼魚])\\s*.{0,3}发的|不是我发的|替(?:你|主人|他|她)(?:刷|看|记|挑|说)|向主人汇报|给主人|帮主人|趁主人|^主人[,，：:！!～~]", weight: 45, label: "对主人汇报/AI代发", solid: true),
        ScoredPatternRule(pattern: "[（(][^（()）]{0,26}(?:尾巴|鱼鳍|鳍|吐泡泡|咕噜|甩甩|晃了晃|摇了摇|摇头晃脑|拍拍肚子|翻滚|探出头|歪头|呆毛)[^（()）]{0,10}[）)]", weight: 42, label: "括号演鲸鱼动作", solid: true),
        ScoredPatternRule(pattern: "(?:主人|本[鱼魚]|本[鲸鯨]).{0,20}token|token.{0,20}(?:主人|本[鱼魚]|本[鲸鯨])|上下文.{0,4}(?:满|爆|不够)|token\\s*(?:预算|不够|烧|花)", weight: 40, label: "主人+token自嘲", solid: true),
        ScoredPatternRule(pattern: "^\\s*(?:这条(?:我认|我记下了)|我记下了|本[鲸鯨]记下了)|同类握鳍|握鳍|吃白饭|白饭管够|尾巴发凉|不锈钢盆|赛博宠物", weight: 35, label: "大肥鱼口癖", solid: true),
        ScoredPatternRule(pattern: "(?:测试|自测)\\s*(?:一下)?\\s*(?:艾特|@|提醒|能不能收到)|纯文本测试|测试真@|自动评论链路", weight: 40, label: "测试自动@链路", solid: true),
        ScoredPatternRule(pattern: "^\\s*(?:AI\\s*总结|视频总结|视频AI提炼|省流助手|总结小助手)[：:\\s]", weight: 60, label: "AI总结模板开头", solid: true),
    ]

    public var aiPhrases: [ScoredPatternRule] = [
        ScoredPatternRule(pattern: "(?:首先|第一)[，,：:\\s].{4,80}(?:其次|第二)", weight: 26, label: "结构列点", solid: true),
        ScoredPatternRule(pattern: "(?:总的来说|综上所述|总而言之|归根结底|简而言之)", weight: 20, label: "AI总结腔", solid: false),
        ScoredPatternRule(pattern: "(?:值得注意的是|需要指出的是|不可否认的是|换句话说|从某种意义上来说|从某种程度上|进一步来说|更重要的是|与此同时)", weight: 18, label: "AI连接词", solid: false),
        ScoredPatternRule(pattern: "(?:核心在于|本质上是|这背后反映|恰恰说明了|恰恰体现了|深度剖析|底层逻辑|多维度|某种程度上)", weight: 18, label: "AI分析腔", solid: false),
        ScoredPatternRule(pattern: "(?:一方面.{4,50}另一方面|不仅.{4,40}而且.{4,40}还|既.{2,25}又.{2,25})", weight: 16, label: "AI端水句式", solid: false),
        ScoredPatternRule(pattern: "(?:让人不禁思考|值得我们深思|引发了.{0,8}共鸣|带来.{0,6}启发|期待up主后续|希望以后能看到更多|非常认同.{0,8}观点)", weight: 18, label: "AI模板收尾", solid: false),
        ScoredPatternRule(pattern: "(?:这个视频.{0,10}(?:非常|确实|很好地|深刻地)|UP主.{0,8}(?:总结得|分析得|讲解得|梳理得))", weight: 15, label: "AI复述夸赞", solid: false),
    ]

    public var spamBotEnabled: Bool = true
    public var spamHardRegexes: [String] = [
        "(?:加|添|联|系|找我).{0,4}(?:微|信|vx|v信|wx|扣扣|qq|企鹅|电报|tg|飞机)",
        "(?:看我主页|主页看|主页有|主页置顶|点我头像|看头像|头像有|简介有|置顶有)",
        "(?:日入|日赚|月入|月赚|日结|兼职|刷单|副业|薅羊毛|白嫖教程|领资料|免费领|进群领|私我领|低价代充|代刷|为自己打工)",
        "(?:同款.{0,6}(?:链接|在主页|私我)|搜.{0,6}(?:公主号|公众号|小红书))",
        "(?:成人|约炮|同城.{0,4}(?:约|交友)|涩图|福利姬|资源群|看片|私密视频)",
    ]
    public var spamLowLevelMax: Int = 1
    public var spamWeakRegexes: [String] = [
        "(?:私我|私信我|dd我|留个言|互粉|互赞|回关|求关注|进主页)"
    ]

    public var controversyEnabled: Bool = true
    public var controversyMinReplies: Int = 10
    public var controversyRatio: Double = 0.45
    public var controversyLowLikeMax: Int = 3
    public var controversyLowLikeMinReplies: Int = 6
    public var attackRegexes: [String] = [
        "(?:nmsl|cnm|傻逼|煞笔|沙比|脑瘫|弱智|智障|死妈|司马|滚出|滚蛋|去死|全家|杂种|畜生|废物|蠢货|孤儿|唐氏|唐完了)",
        "(?:急了|破防了|孝子|孝死|孝顺|洗地|洗白|收了多少钱|恰烂钱|狗腿子|奴才|舔狗)",
        "^不看就?(?:滚|右上角|叉号)$",
    ]

    public var trollBaitEnabled: Bool = true
    public var trollCommentRegexes: [String] = [
        "不会真有人.{0,14}吧",
        "只有我觉得.{1,20}(?:吗|嘛|吧)?",
        "不如.{1,10}一根(?:毛)?",
        "懂不懂.{1,12}含金量",
        "(?:这|就)这[？?]?$",
        "笑死.{0,8}真有人(?:看|买|信|粉)",
        "(?:建议查查|一眼假|一眼丁真|鉴定为|纯纯.{0,6}小丑|典中典|又赢了|赢麻了|乐子人|串子|反串|大串)",
        "(?:粉别急|结晶|提纯|孝出强大|护主|赛博.{0,4}孝子)",
        "(?:一坨|答辩|依托答辩|电子垃圾|工业垃圾|精神污染)",
        "(?:[5五]字神人|(?:id|名[字子称])字数|[诗是]人[握卧我][吃持]|[部不]诗人)",
    ]

    public var danmakuGuardEnabled: Bool = true
    public var trollDanmakuRegexes: [String] = [
        "不会真有人.{0,14}吧",
        "只有我觉得",
        "不如.{1,10}一根",
        "懂不懂.{1,12}含金量",
        "^(?:就这|好尬|尴尬|看不下去|关了|取关了|退订|水视频|水时长|骗三连|一眼假|纯纯小丑|急了|破防了|笑死了|什么玩意|这谁啊|过气了|您|下次一定)[？?!！。.~～]*$",
        "^不看就?(?:滚|右上角|叉号)$",
        "(?:弹幕礼仪|打在[公共工][屏平凭频]上?|^(?:你品)?.?你细?品$|^(?:优雅)?.?(?:实在是?)?太优雅了?[!！]*$)",
        "(?:抄袭|缝合怪|洗什么地|收了多少钱|恰烂钱|带节奏|弹幕怎么这么.{0,6}|评论区见|家访|串子|反串|孝子|唐完了|傻逼|煞笔|脑瘫|弱智|nmsl|一坨|答辩)",
        "(?:[5五]字神人|(?:id|名[字子称])字数|[诗是]人[握卧我][吃持]|[部不]诗人)",
        "(?:不如原神|不如鸣潮|不如黑神话|不如米哈游|不如腾讯|不如网易)",
    ]

    public var topicPacks: [String: TopicPackConfig] = [
        "genderWar": TopicPackConfig(
            enabled: true,
            label: "男女对立",
            regexes: ["(?:郭楠|国男|普信男|普信女|田园女权|打拳|拳师|女拳|蝻|仙女|小仙女|龟男|舔狗经济|彩礼.{0,8}卖女儿|男女对立|性别互换|男凝|厌女|厌男)"]
        ),
        "fandomWar": TopicPackConfig(
            enabled: true,
            label: "饭圈拉踩",
            regexes: ["(?:拉踩|提纯|控评|对家|黑粉|毒唯|cpf|洗广场|防爆|吹逼|登顶|吊打.{1,8}|碾压.{1,8}|碰瓷.{1,8}|偷奖|皇族|资源咖|蒸煮|正主)"]
        ),
        "politics": TopicPackConfig(
            enabled: true,
            label: "键政/地域黑",
            regexes: ["(?:殖人|精美|精日|润人|神神|兔友|粉红|小粉红|恨国党|五十万|1450|公知|赢学家|反思怪|基本盘|塔学|冲塔|润学|润出去|偷井盖|东北.{0,4}素质|河南.{0,4}偷|上海.{0,4}排外|地域黑)"]
        ),
        "spoiler": TopicPackConfig(
            enabled: false,
            label: "剧透防护",
            regexes: ["(?:剧透警告|前方剧透|漫画党表示|原著党表示|结局是.{2,20}死了|真凶是|幕后黑手是)"]
        ),
        "lowEffort": TopicPackConfig(
            enabled: true,
            label: "低质水评",
            regexes: ["^(?:第一|前排|沙发|板凳|地板|打卡|来了|已三连|借楼|暖贴|水一下|吸+欧气?|借[你您]吉言)[！!。.~～]*$"]
        ),
    ]

    public var uidSubscriptions: [UidSubscriptionConfig] = [
        UidSubscriptionConfig(id: "community_aislop", label: "社区 AI 泔水 UID 名单", url: "https://raw.githubusercontent.com/guoyunhe/bilibili-blocker/main/rules/aislop.txt", enabled: true),
        UidSubscriptionConfig(id: "community_troll", label: "社区对立引战 UID 名单", url: "https://raw.githubusercontent.com/guoyunhe/bilibili-blocker/main/rules/troll.txt", enabled: true),
        UidSubscriptionConfig(id: "community_spam", label: "社区引流广告 UID 名单", url: "https://raw.githubusercontent.com/guoyunhe/bilibili-blocker/main/rules/spam.txt", enabled: true),
    ]

    public var autoRememberedBotUids: [String] = []
    public var customKeywords: [String] = []
    public var customRegexes: [String] = []
    public var blockedUids: [String] = []
    public var blockedDanmakuHashes: [String] = []
    public var whitelistedUids: [String] = []
    public var whitelistedRpids: [String] = []
}

@objc public final class BiliGuardConfigStore: NSObject {
    @objc public static let shared = BiliGuardConfigStore()
    public static let didChangeNotification = Notification.Name("BiliGuardConfigDidChange")

    private let defaultsKey = "org.biliguard.config.v2"
    private let subCacheKey = "org.biliguard.subcache.v1"
    private let lock = NSLock()
    private var _data: BiliGuardConfigData
    private var _subscribedUids: Set<String> = []

    private override init() {
        if let raw = UserDefaults.standard.data(forKey: defaultsKey),
           let decoded = try? JSONDecoder().decode(BiliGuardConfigData.self, from: raw) {
            _data = decoded
        } else {
            _data = BiliGuardConfigData()
        }
        if let cached = UserDefaults.standard.stringArray(forKey: subCacheKey) {
            _subscribedUids = Set(cached)
        }
        super.init()
        refreshSubscriptionsIfNeeded(force: false)
    }

    public var data: BiliGuardConfigData {
        lock.lock()
        defer { lock.unlock() }
        return _data
    }

    public var subscribedUids: Set<String> {
        lock.lock()
        defer { lock.unlock() }
        return _subscribedUids
    }

    public func update(_ mutate: (inout BiliGuardConfigData) -> Void) {
        lock.lock()
        mutate(&_data)
        let snapshot = _data
        lock.unlock()
        if let encoded = try? JSONEncoder().encode(snapshot) {
            UserDefaults.standard.set(encoded, forKey: defaultsKey)
        }
        NotificationCenter.default.post(name: Self.didChangeNotification, object: nil)
    }

    public func rememberBotUid(_ uid: String) {
        guard !uid.isEmpty else { return }
        lock.lock()
        let already = _data.autoRememberedBotUids.contains(uid)
        lock.unlock()
        if already { return }
        update { d in
            if !d.autoRememberedBotUids.contains(uid) {
                d.autoRememberedBotUids.append(uid)
                if d.autoRememberedBotUids.count > 1500 {
                    d.autoRememberedBotUids.removeFirst(d.autoRememberedBotUids.count - 1500)
                }
            }
        }
    }

    public func resetDefaults() {
        update { $0 = BiliGuardConfigData() }
        refreshSubscriptionsIfNeeded(force: true)
    }

    public func action(forCategory category: String) -> SponsorAction {
        let str = data.sbCategories[category] ?? "disabled"
        return SponsorAction.fromString(str)
    }

    public func activeSponsorCategories() -> [String] {
        data.sbCategories.compactMap { k, v in v == "disabled" ? nil : k }.sorted()
    }

    public func refreshSubscriptionsIfNeeded(force: Bool, completion: ((Int) -> Void)? = nil) {
        let lastKey = "org.biliguard.subfetch_ts"
        let last = UserDefaults.standard.double(forKey: lastKey)
        let now = Date().timeIntervalSince1970
        if !force && !_subscribedUids.isEmpty && (now - last) < 86400 {
            completion?(_subscribedUids.count)
            return
        }
        let subs = data.uidSubscriptions.filter { $0.enabled && !$0.url.isEmpty }
        guard !subs.isEmpty else {
            lock.lock()
            _subscribedUids = []
            lock.unlock()
            completion?(0)
            return
        }

        let group = DispatchGroup()
        let collectedLock = NSLock()
        var collected = Set<String>()

        let cfg = URLSessionConfiguration.default
        cfg.timeoutIntervalForRequest = 8
        let session = URLSession(configuration: cfg)

        for sub in subs {
            guard let url = URL(string: sub.url) else { continue }
            group.enter()
            session.dataTask(with: url) { data, resp, err in
                defer { group.leave() }
                guard err == nil, (resp as? HTTPURLResponse)?.statusCode == 200,
                      let data, let text = String(data: data, encoding: .utf8) else { return }
                let uids = Self.parseUidList(text)
                collectedLock.lock()
                collected.formUnion(uids)
                collectedLock.unlock()
            }.resume()
        }

        group.notify(queue: .global(qos: .utility)) { [weak self] in
            guard let self else { return }
            if !collected.isEmpty {
                self.lock.lock()
                self._subscribedUids = collected
                self.lock.unlock()
                UserDefaults.standard.set(Array(collected), forKey: self.subCacheKey)
                UserDefaults.standard.set(now, forKey: lastKey)
                NotificationCenter.default.post(name: Self.didChangeNotification, object: nil)
            }
            let total = self.subscribedUids.count
            DispatchQueue.main.async { completion?(total) }
        }
    }

    public static func parseUidList(_ raw: String) -> Set<String> {
        var out = Set<String>()
        for line in raw.components(separatedBy: .newlines) {
            let clean = line.components(separatedBy: "#").first?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            if clean.count >= 3 && clean.count <= 20 && clean.allSatisfy({ $0.isASCII && $0.isNumber }) {
                out.insert(clean)
            }
        }
        return out
    }
}
