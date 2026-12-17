# BiliGuard · 开源 B 站空降助手与评论/弹幕守护

完全开源、纯本地零延迟、无闭源黑盒 `.dylib` 的 B 站观影体验守护套件，由一套双端共用的规则规范（[`rules/default-rules.json`](rules/default-rules.json)）驱动：

- **iOS 动态库（`ios/BiliGuardKit`）**：开源 SponsorBlock 空降助手（默认对接社区接力主站 `https://bsb.prts.cc` + 备用节点）+ 纯本地评论区与串子弹幕守护，直接编成 `arm64` 动态库注入 [BiliBiliMApp](https://github.com/TouchFriend/BiliBiliMApp) 等非越狱修改版客户端（无需 MonkeyDev）。
- **浏览器扩展（`extension/`）**：Manifest V3 开源扩展（Chrome / Edge / Firefox），纯本地拦截 B 站网页版评论 JSON 与实时弹幕 Protobuf，和 [BiliFlashDrop](https://github.com/BilibiliSponsorBlock/plugin) 搭配使用。

---

## 核心能力

### 1. 开源空降助手（iOS）
- 默认连社区接力节点 `https://bsb.prts.cc`，失败自动回退 `https://bsb.mugendaimewtype.com`，设置页支持自定义地址与一键测速；
- 支持按分类（恰饭赞助 / 自我推广 / 一键三连 / 片头动画 / 片尾画面 / 预告回顾 / 离题闲聊 / 高能时刻）分别设为「自动跳过 / 手动提示 / 仅标色 / 关闭」；
- 自动跳过时弹出轻量 **「已空降跳过恰饭 (Xs) · 撤销」** 浮条，进度条叠加彩色分段标记。

### 2. 评论与弹幕「守护隐藏」（双端共用纯本地引擎）
- **AI 评论机器人（DeepSeek Harness / LLM 味）多维评分器**：综合结构列点、总结官话、破折号密度、规范无口语长评、低等级小作文与真人表情/时间戳/高赞防误杀减分；
- **引流 / 广告 / 复读水军 / 评论区带货**：自动过滤微信号/主页引流、低级小号弱引流、同楼层复读刷屏与带货卡片；
- **争议吵架楼**：基于原生 `点赞 / 回复` 结构比（默认 `回复 ≥ 10` 且 `回复/赞 ≥ 0.45`，或低赞高回复）+ 戾气攻击词精准拦截；
- **串子 / 钓鱼评论 & 串子弹幕**：过滤故意引战、拉踩、求家访的串子评论与弹幕（iOS 端直连 B 站原生 `BBPlayerDanmakuBlockService`，Web 端直接在 Protobuf 层滤除）；
- **可开关话题词包**：男女对立 / 饭圈拉踩 / 键政地域黑 / 剧透防护 / 低质水评，外加自定义关键词、正则、UID 拉黑；
- **「已守护隐藏 N 条」防误杀复核条**：彻底隐藏命中的评论，只在评论区顶部留一行很淡的计数入口，点开可查看原文、命中原因并一键 **「误杀放行」**。

---

## 快速使用

### 浏览器扩展（Chrome / Edge）
1. 打开 `chrome://extensions/` 并开启 **开发者模式**；
2. 点击 **加载已解压的扩展程序**，选择本仓库的 `extension/` 目录；
3. 打开任意 B 站视频页即自动生效，点击扩展图标可快捷开关各类规则或进入「详细规则与词库」。

### iOS 动态库构建（macOS + Xcode）
```bash
# 1. 编译纯开源 arm64 动态库
bash ios/scripts/build-dylib.sh

# 2. 注入到脱壳/修改版 IPA 并用本地开发证书重签安装（按需设置环境变量）
# SIGN_ID="..." BUNDLE_ID="..." DEVICE_ID="..." bash ios/scripts/repack-and-install.sh /path/to/input.ipa
```

### 运行规则引擎单测
```bash
node --test core-js/engine.test.mjs
```

## 开源致谢（MIT 吸收）
本项目的「大肥鱼 / AI 评论机器人」「已知总结号」「引战/串子/弹幕正则」规则设计与防误杀不变量吸收自以下 MIT 开源社区项目：
- [liyupi/dafeiyu-cleaner](https://github.com/liyupi/dafeiyu-cleaner)（MIT）
- [Mrgaols/bili-ai-comment-filter](https://github.com/Mrgaols/bili-ai-comment-filter)（MIT）
- [ybyz2/bilibili-dafeiyu-blocker](https://github.com/ybyz2/bilibili-dafeiyu-blocker)（MIT）
- [festoney8/bilibili-cleaner](https://github.com/festoney8/bilibili-cleaner)（MIT）
- [Griklit/Bilibili-Block-Word-Regex](https://github.com/Griklit/Bilibili-Block-Word-Regex)（MIT）
- [gendu-amd/biliHoyoFairy](https://github.com/gendu-amd/biliHoyoFairy)（MIT）

社区 UID 黑名单订阅功能支持用户按需订阅纯文本 / JSON 外部规则 URL（默认可选源指向社区公开维护的纯文本列表，客户端本地拉取缓存）。

## 开源协议
MIT License. 仅用于个人学习、无障碍阅读与个人观影净化，不包含任何 B 站官方二进制或受保护资源。
