import UIKit

// MARK: - Comment VC Subtle "已守护隐藏 N 条" Banner Manager

@objc public final class BiliGuardCommentBannerHelper: NSObject {
    @objc public static let shared = BiliGuardCommentBannerHelper()
    private static let bannerTag = 0xB6A101

    private override init() {
        super.init()
    }

    @objc public func updateBanner(for vc: UIViewController, oid: String?) {
        guard Thread.isMainThread else {
            DispatchQueue.main.async { [weak self, weak vc] in
                guard let vc else { return }
                self?.updateBanner(for: vc, oid: oid)
            }
            return
        }
        let key = (oid?.isEmpty == false) ? oid! : "default"
        let cfg = BiliGuardConfigStore.shared.data
        let count = BiliGuardEngine.shared.hiddenCount(forOid: key)

        if !cfg.guardEnabled || !cfg.showHiddenCounter || count <= 0 {
            vc.view.viewWithTag(Self.bannerTag)?.removeFromSuperview()
            return
        }

        let button: UIButton
        if let existing = vc.view.viewWithTag(Self.bannerTag) as? UIButton {
            button = existing
        } else {
            button = UIButton(type: .system)
            button.tag = Self.bannerTag
            button.titleLabel?.font = UIFont.systemFont(ofSize: 11.5, weight: .medium)
            button.setTitleColor(UIColor.secondaryLabel, for: .normal)
            button.backgroundColor = UIColor.secondarySystemBackground.withAlphaComponent(0.92)
            button.layer.cornerRadius = 13
            button.layer.borderWidth = 0.5
            button.layer.borderColor = UIColor.separator.withAlphaComponent(0.45).cgColor
            button.contentEdgeInsets = UIEdgeInsets(top: 4, left: 10, bottom: 4, right: 10)
            button.translatesAutoresizingMaskIntoConstraints = false
            button.addTarget(self, action: #selector(handleBannerTap(_:)), for: .touchUpInside)
            vc.view.addSubview(button)
            NSLayoutConstraint.activate([
                button.trailingAnchor.constraint(equalTo: vc.view.safeAreaLayoutGuide.trailingAnchor, constant: -12),
                button.topAnchor.constraint(equalTo: vc.view.safeAreaLayoutGuide.topAnchor, constant: 6),
                button.heightAnchor.constraint(equalToConstant: 26),
            ])
        }

        button.accessibilityIdentifier = key
        button.setTitle("🛡 \(cfg.counterLabel) \(count) 条 · 复核", for: .normal)
        vc.view.bringSubviewToFront(button)
    }

    @objc private func handleBannerTap(_ sender: UIButton) {
        let oid = sender.accessibilityIdentifier ?? "default"
        let sheet = BiliGuardHiddenListViewController(oid: oid)
        let nav = UINavigationController(rootViewController: sheet)
        if let presenter = findViewController(from: sender) {
            presenter.present(nav, animated: true)
        }
    }

    private func findViewController(from view: UIView) -> UIViewController? {
        var responder: UIResponder? = view.next
        while let r = responder {
            if let vc = r as? UIViewController { return vc }
            responder = r.next
        }
        return nil
    }
}

// MARK: - Hidden Comments Review Sheet (防误杀复核)

public final class BiliGuardHiddenListViewController: UITableViewController {
    private let oid: String
    private var records: [HiddenCommentRecord] = []

    public init(oid: String) {
        self.oid = oid
        super.init(style: .insetGrouped)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    public override func viewDidLoad() {
        super.viewDidLoad()
        title = "已守护隐藏的评论"
        navigationItem.rightBarButtonItem = UIBarButtonItem(barButtonSystemItem: .done, target: self, action: #selector(closeSelf))
        tableView.rowHeight = UITableView.automaticDimension
        tableView.estimatedRowHeight = 84
        reloadRecords()
    }

    private func reloadRecords() {
        records = BiliGuardEngine.shared.hiddenRecords(forOid: oid).reversed()
        tableView.reloadData()
    }

    @objc private func closeSelf() {
        dismiss(animated: true)
    }

    public override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        max(records.count, 1)
    }

    public override func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        "点击任意一条可选择「误杀放行」或「永久屏蔽该用户」（下拉刷新评论区后立即生效）"
    }

    public override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = UITableViewCell(style: .subtitle, reuseIdentifier: nil)
        if records.isEmpty {
            cell.textLabel?.text = "当前评论区暂无被隐藏的内容"
            cell.textLabel?.textColor = .secondaryLabel
            cell.selectionStyle = .none
            return cell
        }
        let rec = records[indexPath.row]
        cell.textLabel?.numberOfLines = 2
        cell.textLabel?.font = UIFont.systemFont(ofSize: 13, weight: .semibold)
        cell.textLabel?.text = "[\(rec.reason)]  \(rec.uname) (LV\(rec.level) · \(rec.like)赞/\(rec.rcount)回)"
        cell.detailTextLabel?.numberOfLines = 4
        cell.detailTextLabel?.font = UIFont.systemFont(ofSize: 13)
        cell.detailTextLabel?.textColor = .secondaryLabel
        cell.detailTextLabel?.text = rec.content
        return cell
    }

    public override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        guard indexPath.row < records.count else { return }
        let rec = records[indexPath.row]
        let alert = UIAlertController(title: rec.uname, message: "命中：\(rec.reason)\n\n\(rec.content)", preferredStyle: .actionSheet)
        if !rec.rpid.isEmpty {
            alert.addAction(UIAlertAction(title: "误杀放行这条评论", style: .default) { _ in
                BiliGuardConfigStore.shared.update { d in
                    if !d.whitelistedRpids.contains(rec.rpid) { d.whitelistedRpids.append(rec.rpid) }
                }
            })
        }
        if !rec.uid.isEmpty {
            alert.addAction(UIAlertAction(title: "将该用户加入白名单 (UID \(rec.uid))", style: .default) { _ in
                BiliGuardConfigStore.shared.update { d in
                    if !d.whitelistedUids.contains(rec.uid) { d.whitelistedUids.append(rec.uid) }
                    d.autoRememberedBotUids.removeAll { $0 == rec.uid }
                }
            })
            alert.addAction(UIAlertAction(title: "永久拉黑该用户 (UID \(rec.uid))", style: .destructive) { _ in
                BiliGuardConfigStore.shared.update { d in
                    if !d.blockedUids.contains(rec.uid) { d.blockedUids.append(rec.uid) }
                }
            })
        }
        alert.addAction(UIAlertAction(title: "取消", style: .cancel))
        if let pop = alert.popoverPresentationController, let cell = tableView.cellForRow(at: indexPath) {
            pop.sourceView = cell
            pop.sourceRect = cell.bounds
        }
        present(alert, animated: true)
    }
}

// MARK: - Settings ViewController (接入 B 站「我的 → 设置」)

@objc public final class BiliGuardSettingsViewController: UITableViewController {
    private let categoryOrder = ["sponsor", "selfpromo", "interaction", "intro", "outro", "preview", "filler", "poi_highlight"]
    private let topicOrder = ["genderWar", "fandomWar", "politics", "spoiler", "lowEffort"]

    @objc public static func present(from vc: UIViewController) {
        let settings = BiliGuardSettingsViewController(style: .insetGrouped)
        if let nav = vc.navigationController {
            nav.pushViewController(settings, animated: true)
        } else {
            let nav = UINavigationController(rootViewController: settings)
            settings.navigationItem.rightBarButtonItem = UIBarButtonItem(barButtonSystemItem: .done, target: settings, action: #selector(closeModal))
            vc.present(nav, animated: true)
        }
    }

    @objc private func closeModal() {
        dismiss(animated: true)
    }

    public override func viewDidLoad() {
        super.viewDidLoad()
        title = "空降助手与守护"
        NotificationCenter.default.addObserver(self, selector: #selector(reloadAll), name: BiliGuardConfigStore.didChangeNotification, object: nil)
    }

    @objc private func reloadAll() {
        DispatchQueue.main.async { [weak self] in
            self?.tableView.reloadData()
        }
    }

    public override func numberOfSections(in tableView: UITableView) -> Int { 5 }

    public override func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        switch section {
        case 0: return "开源空降助手 (SponsorBlock)"
        case 1: return "空降片段处理策略"
        case 2: return "评论与弹幕守护（纯本地零延迟）"
        case 3: return "话题屏蔽词包"
        case 4: return "自定义词库与维护"
        default: return nil
        }
    }

    public override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        switch section {
        case 0: return 4
        case 1: return categoryOrder.count
        case 2: return 8
        case 3: return topicOrder.count
        case 4: return 6
        default: return 0
        }
    }

    private func makeSwitchCell(title: String, detail: String? = nil, isOn: Bool, onChange: @escaping (Bool) -> Void) -> UITableViewCell {
        let cell = UITableViewCell(style: detail == nil ? .default : .subtitle, reuseIdentifier: nil)
        cell.selectionStyle = .none
        cell.textLabel?.text = title
        cell.detailTextLabel?.text = detail
        cell.detailTextLabel?.textColor = .secondaryLabel
        let sw = UISwitch()
        sw.isOn = isOn
        sw.addAction(UIAction { _ in onChange(sw.isOn) }, for: .valueChanged)
        cell.accessoryView = sw
        return cell
    }

    public override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cfg = BiliGuardConfigStore.shared.data
        switch indexPath.section {
        case 0:
            switch indexPath.row {
            case 0:
                return makeSwitchCell(title: "启用空降助手", isOn: cfg.sbEnabled) { on in
                    BiliGuardConfigStore.shared.update { $0.sbEnabled = on }
                }
            case 1:
                let cell = UITableViewCell(style: .value1, reuseIdentifier: nil)
                cell.textLabel?.text = "主服务器"
                cell.detailTextLabel?.text = cfg.sbPrimaryServer
                cell.accessoryType = .disclosureIndicator
                return cell
            case 2:
                let cell = UITableViewCell(style: .default, reuseIdentifier: nil)
                cell.textLabel?.text = "检测节点连通性"
                cell.textLabel?.textColor = .systemBlue
                return cell
            default:
                let cell = UITableViewCell(style: .value1, reuseIdentifier: nil)
                cell.selectionStyle = .none
                cell.textLabel?.text = "累计跳过统计"
                let mins = Int(cfg.sbSavedSeconds / 60)
                let secs = Int(cfg.sbSavedSeconds) % 60
                cell.detailTextLabel?.text = "\(cfg.sbSkipCount) 次 · 省 \(mins)分\(secs)秒"
                return cell
            }

        case 1:
            let cat = categoryOrder[indexPath.row]
            let cell = UITableViewCell(style: .value1, reuseIdentifier: nil)
            cell.textLabel?.text = BiliSponsorBlockManager.categoryDisplayName(cat)
            cell.detailTextLabel?.text = BiliGuardConfigStore.shared.action(forCategory: cat).title
            cell.accessoryType = .disclosureIndicator
            return cell

        case 2:
            switch indexPath.row {
            case 0:
                return makeSwitchCell(title: "启用评论与弹幕守护", isOn: cfg.guardEnabled) { on in
                    BiliGuardConfigStore.shared.update { $0.guardEnabled = on }
                }
            case 1:
                return makeSwitchCell(title: "顶部显示「已守护隐藏」复核条", detail: "点开可查被藏评论并一键误杀放行", isOn: cfg.showHiddenCounter) { on in
                    BiliGuardConfigStore.shared.update { $0.showHiddenCounter = on }
                }
            case 2:
                return makeSwitchCell(title: "屏蔽 AI 评论机器人", detail: "识别 DeepSeek/LLM 味小作文与模板回复", isOn: cfg.aiBotEnabled) { on in
                    BiliGuardConfigStore.shared.update { $0.aiBotEnabled = on }
                }
            case 3:
                return makeSwitchCell(title: "屏蔽引流 / 水军 / 评论区带货", isOn: cfg.spamBotEnabled) { on in
                    BiliGuardConfigStore.shared.update { $0.spamBotEnabled = on }
                }
            case 4:
                return makeSwitchCell(title: "屏蔽争议吵架楼", detail: "高回复低赞比（≥\(cfg.controversyMinReplies)回复且比≥\(cfg.controversyRatio)）+ 戾气词", isOn: cfg.controversyEnabled) { on in
                    BiliGuardConfigStore.shared.update { $0.controversyEnabled = on }
                }
            case 5:
                return makeSwitchCell(title: "屏蔽串子 / 钓鱼 / 阴阳怪气评论", isOn: cfg.trollBaitEnabled) { on in
                    BiliGuardConfigStore.shared.update { $0.trollBaitEnabled = on }
                }
            case 6:
                return makeSwitchCell(title: "屏蔽串子 / 引战弹幕", detail: "注入 B 站原生弹幕屏蔽引擎，零延迟生效", isOn: cfg.danmakuGuardEnabled) { on in
                    BiliGuardConfigStore.shared.update { $0.danmakuGuardEnabled = on }
                }
            default:
                let cell = UITableViewCell(style: .value1, reuseIdentifier: nil)
                cell.textLabel?.text = "AI 机器人判定阈值（越低越严）"
                cell.detailTextLabel?.text = "\(cfg.aiScoreThreshold) 分"
                cell.accessoryType = .disclosureIndicator
                return cell
            }

        case 3:
            let key = topicOrder[indexPath.row]
            let pack = cfg.topicPacks[key]
            return makeSwitchCell(title: pack?.label ?? key, isOn: pack?.enabled ?? false) { on in
                BiliGuardConfigStore.shared.update { d in
                    if var p = d.topicPacks[key] {
                        p.enabled = on
                        d.topicPacks[key] = p
                    }
                }
            }

        default:
            switch indexPath.row {
            case 0:
                let cell = UITableViewCell(style: .value1, reuseIdentifier: nil)
                cell.textLabel?.text = "自定义屏蔽关键词"
                cell.detailTextLabel?.text = "\(cfg.customKeywords.count) 个"
                cell.accessoryType = .disclosureIndicator
                return cell
            case 1:
                let cell = UITableViewCell(style: .value1, reuseIdentifier: nil)
                cell.textLabel?.text = "静默拉黑 UID"
                cell.detailTextLabel?.text = "\(cfg.blockedUids.count) 人"
                cell.accessoryType = .disclosureIndicator
                return cell
            case 2:
                let cell = UITableViewCell(style: .value1, reuseIdentifier: nil)
                cell.textLabel?.text = "已自动记忆的大肥鱼/AI号"
                cell.detailTextLabel?.text = "\(cfg.autoRememberedBotUids.count) 人"
                cell.accessoryType = .disclosureIndicator
                return cell
            case 3:
                let cell = UITableViewCell(style: .value1, reuseIdentifier: nil)
                cell.textLabel?.text = "刷新社区 UID 黑名单订阅"
                cell.detailTextLabel?.text = "已缓存 \(BiliGuardConfigStore.shared.subscribedUids.count) 人"
                cell.textLabel?.textColor = .systemBlue
                return cell
            case 4:
                let cell = UITableViewCell(style: .value1, reuseIdentifier: nil)
                cell.textLabel?.text = "白名单（防误杀）"
                cell.detailTextLabel?.text = "\(cfg.whitelistedUids.count + cfg.whitelistedRpids.count) 项"
                cell.accessoryType = .disclosureIndicator
                return cell
            default:
                let cell = UITableViewCell(style: .default, reuseIdentifier: nil)
                cell.textLabel?.text = "恢复全部默认规则"
                cell.textLabel?.textColor = .systemRed
                return cell
            }
        }
    }

    public override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        let cfg = BiliGuardConfigStore.shared.data
        switch (indexPath.section, indexPath.row) {
        case (0, 1):
            promptText(title: "主服务器地址", message: "默认使用社区接力主站 https://bsb.prts.cc", initial: cfg.sbPrimaryServer) { text in
                let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !trimmed.isEmpty else { return }
                BiliGuardConfigStore.shared.update { $0.sbPrimaryServer = trimmed }
            }
        case (0, 2):
            testServerConnectivity()
        case (1, let row):
            let cat = categoryOrder[row]
            let sheet = UIAlertController(title: BiliSponsorBlockManager.categoryDisplayName(cat), message: "选择命中片段时的处理方式", preferredStyle: .actionSheet)
            let choices: [(String, String)] = [
                ("自动跳过", "auto_skip"),
                ("手动提示", "manual_skip"),
                ("仅进度条标色", "show_only"),
                ("关闭", "disabled"),
            ]
            for (title, val) in choices {
                sheet.addAction(UIAlertAction(title: title, style: .default) { _ in
                    BiliGuardConfigStore.shared.update { $0.sbCategories[cat] = val }
                })
            }
            sheet.addAction(UIAlertAction(title: "取消", style: .cancel))
            present(sheet, animated: true)
        case (2, 7):
            promptText(title: "AI 机器人判定阈值", message: "建议 50～70，默认 58（越低越严格）", initial: "\(cfg.aiScoreThreshold)") { text in
                if let val = Int(text.trimmingCharacters(in: .whitespacesAndNewlines)), val >= 25, val <= 100 {
                    BiliGuardConfigStore.shared.update { $0.aiScoreThreshold = val }
                }
            }
        case (4, 0):
            promptText(title: "自定义屏蔽关键词", message: "用英文逗号或换行分隔，评论和弹幕同时生效", initial: cfg.customKeywords.joined(separator: ",")) { text in
                let list = text.components(separatedBy: CharacterSet(charactersIn: ",，\n")).map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
                BiliGuardConfigStore.shared.update { $0.customKeywords = list }
            }
        case (4, 1):
            promptText(title: "静默拉黑 UID", message: "用英文逗号分隔多个数字 UID", initial: cfg.blockedUids.joined(separator: ",")) { text in
                let list = text.components(separatedBy: CharacterSet(charactersIn: ",，\n ")).map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
                BiliGuardConfigStore.shared.update { $0.blockedUids = list }
            }
        case (4, 2):
            let alert = UIAlertController(title: "自动记忆的大肥鱼/AI号", message: "当前已本地记忆 \(cfg.autoRememberedBotUids.count) 个高置信度 AI 账号", preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: "清空记忆表", style: .destructive) { _ in
                BiliGuardConfigStore.shared.update { $0.autoRememberedBotUids = [] }
            })
            alert.addAction(UIAlertAction(title: "关闭", style: .cancel))
            present(alert, animated: true)
        case (4, 3):
            BiliGuardConfigStore.shared.refreshSubscriptionsIfNeeded(force: true) { [weak self] count in
                let alert = UIAlertController(title: "社区名单已刷新", message: "当前共订阅生效 \(count) 个社区黑名单 UID（AI泔水 + 对立引战 + 垃圾引流）", preferredStyle: .alert)
                alert.addAction(UIAlertAction(title: "好", style: .default))
                self?.present(alert, animated: true)
                self?.tableView.reloadData()
            }
        case (4, 4):
            let alert = UIAlertController(title: "白名单管理", message: "当前已放行 \(cfg.whitelistedRpids.count) 条评论、\(cfg.whitelistedUids.count) 位用户", preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: "清空白名单", style: .destructive) { _ in
                BiliGuardConfigStore.shared.update {
                    $0.whitelistedRpids = []
                    $0.whitelistedUids = []
                }
            })
            alert.addAction(UIAlertAction(title: "关闭", style: .cancel))
            present(alert, animated: true)
        case (4, 5):
            let alert = UIAlertController(title: "恢复默认规则？", message: "将重置服务器、屏蔽词包与阈值设置", preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: "恢复默认", style: .destructive) { _ in
                BiliGuardConfigStore.shared.resetDefaults()
            })
            alert.addAction(UIAlertAction(title: "取消", style: .cancel))
            present(alert, animated: true)
        default:
            break
        }
    }

    private func promptText(title: String, message: String, initial: String, onSave: @escaping (String) -> Void) {
        let alert = UIAlertController(title: title, message: message, preferredStyle: .alert)
        alert.addTextField { tf in
            tf.text = initial
            tf.clearButtonMode = .whileEditing
        }
        alert.addAction(UIAlertAction(title: "取消", style: .cancel))
        alert.addAction(UIAlertAction(title: "保存", style: .default) { _ in
            onSave(alert.textFields?.first?.text ?? "")
        })
        present(alert, animated: true)
    }

    private func testServerConnectivity() {
        let base = BiliGuardConfigStore.shared.data.sbPrimaryServer.trimmingCharacters(in: CharacterSet(charactersIn: "/ "))
        guard let url = URL(string: "\(base)/api/ready") else { return }
        let start = Date()
        URLSession.shared.dataTask(with: url) { [weak self] data, resp, err in
            let ms = Int(Date().timeIntervalSince(start) * 1000)
            let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
            let body = data.flatMap { String(data: $0, encoding: .utf8) } ?? ""
            DispatchQueue.main.async {
                let msg = (err == nil && code == 200)
                    ? "连接正常（HTTP 200 · \(ms)ms · \(body.trimmingCharacters(in: .whitespacesAndNewlines))）"
                    : "连接失败（HTTP \(code) · \(err?.localizedDescription ?? "未知错误")）"
                let alert = UIAlertController(title: "节点检测结果", message: "\(base)\n\(msg)", preferredStyle: .alert)
                alert.addAction(UIAlertAction(title: "好", style: .default))
                self?.present(alert, animated: true)
            }
        }.resume()
    }
}
