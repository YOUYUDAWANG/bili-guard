/* AUTO-SYNCED from core-js/engine.mjs — do not edit manually */
(function (root) {
/**
 * BiliGuard Core Local Rule Engine v1.1 (JS / Shared Spec)
 * Pure local, zero-latency filtering for Bilibili comments, replies, and danmaku.
 * Absorbs MIT battle-tested invariants from:
 *   - liyupi/dafeiyu-cleaner (MIT)
 *   - Mrgaols/bili-ai-comment-filter (MIT)
 *   - ybyz2/bilibili-dafeiyu-blocker (MIT)
 *   - festoney8/bilibili-cleaner bots.ts (MIT)
 *   - Griklit/Bilibili-Block-Word-Regex (MIT)
 */

function normalizeText(text) {
  if (!text) return '';
  return String(text)
    .replace(/[\u200B-\u200D\uFEFF]/g, '')
    .replace(/\s+/g, ' ')
    .trim();
}

const REPLY_PREFIX_RE = /^\s*回复\s*@[^:：\n]{1,40}?\s*[:：]\s*/;
const MENTION_RE = /@[^\s@:：，,。！!?？]{1,24}/g;

function stripReplyAndMentions(text) {
  return String(text || '')
    .replace(REPLY_PREFIX_RE, '')
    .replace(MENTION_RE, ' ')
    .replace(/\s+/g, ' ')
    .trim();
}

function parseUidListText(raw) {
  const uids = new Set();
  const str = String(raw || '').trim();
  if (!str) return uids;
  // Support JSON (e.g. dafeiyu-cleaner export or array of UIDs) or plain text (1 UID per line, # comments)
  if (str.startsWith('[') || str.startsWith('{')) {
    try {
      const parsed = JSON.parse(str);
      if (Array.isArray(parsed)) {
        for (const item of parsed) {
          if (typeof item === 'string' || typeof item === 'number') {
            const s = String(item).trim();
            if (/^\d{3,20}$/.test(s)) uids.add(s);
          } else if (item && typeof item === 'object') {
            const cand = item.mid ?? item.uid ?? item.id;
            if (cand != null && /^\d{3,20}$/.test(String(cand))) uids.add(String(cand));
          }
        }
      } else if (parsed && typeof parsed === 'object') {
        const list = parsed.uids || parsed.blockedUids || parsed.list || parsed.accounts || Object.keys(parsed);
        if (Array.isArray(list)) {
          for (const v of list) {
            const s = String(v?.mid ?? v?.uid ?? v).trim();
            if (/^\d{3,20}$/.test(s)) uids.add(s);
          }
        }
      }
      return uids;
    } catch {
      // fall through to line parser
    }
  }
  for (const line of str.split(/\r?\n/)) {
    const clean = line.split('#')[0].trim();
    if (/^\d{3,20}$/.test(clean)) uids.add(clean);
  }
  return uids;
}

function compileRegex(pattern) {
  try {
    return new RegExp(pattern, 'i');
  } catch {
    return null;
  }
}

class BiliGuardEngine {
  constructor(rules, extraSubscribedUids = []) {
    this.rules = rules;
    this.cg = rules.commentGuard || {};
    this._seenCommentCounts = new Map();
    this.subscribedUids = new Set(Array.from(extraSubscribedUids || []).map(String));
    this.autoRememberedBotUids = new Set((this.cg.autoRememberedBotUids || []).map(String));
    this._compile();
  }

  _compile() {
    const cg = this.cg;
    const ai = cg.aiBot || {};
    this.knownBotUids = new Set((cg.knownBots?.uids || []).map(String));
    this.knownBotNames = new Set((cg.knownBots?.names || []).map((n) => String(n).trim().toLowerCase()));

    this.officialLabelRe = compileRegex(ai.officialLabelPattern || '$^');
    this.ownerSignExemptRe = compileRegex(ai.ownerSignExemptPattern || '$^');
    this.masterFalsePositiveRe = ai.masterFalsePositivePattern
      ? new RegExp(ai.masterFalsePositivePattern, 'gi')
      : null;

    const mapScored = (arr) =>
      (arr || [])
        .map((p) => ({ regex: compileRegex(p.pattern), weight: p.weight, label: p.label, solid: !!p.solid }))
        .filter((p) => p.regex);

    this.aiNameRules = mapScored(ai.nameRules);
    this.aiSignRules = mapScored(ai.signRules);
    this.dafeiyuTextRules = mapScored(ai.dafeiyuTextRules);
    this.aiPhrases = mapScored(ai.phrasePatterns);
    this.humanCasualRe = compileRegex(ai.humanCasualPattern || '$^');

    this.spamHardRes = (cg.spamBot?.hardRegexes || []).map(compileRegex).filter(Boolean);
    this.spamWeakRes = (cg.spamBot?.lowLevelWeakRegexes || []).map(compileRegex).filter(Boolean);
    this.attackRes = (cg.controversy?.attackRegexes || []).map(compileRegex).filter(Boolean);
    this.trollCommentRes = (cg.trollBait?.commentRegexes || []).map(compileRegex).filter(Boolean);
    this.trollDanmakuRes = (cg.danmakuGuard?.trollRegexes || []).map(compileRegex).filter(Boolean);
    this.topicPacks = Object.entries(cg.topicPacks || {}).map(([key, pack]) => ({
      key,
      enabled: !!pack.enabled,
      label: pack.label || key,
      regexes: (pack.regexes || []).map(compileRegex).filter(Boolean),
    }));
    this.customKeywords = (cg.customKeywords || []).map((k) => String(k).trim().toLowerCase()).filter(Boolean);
    this.customRegexes = (cg.customRegexes || []).map(compileRegex).filter(Boolean);
    this.blockedUids = new Set((cg.blockedUids || []).map(String));
    this.blockedDanmakuHashes = new Set((cg.blockedDanmakuHashes || []).map(String));
    this.whitelistedUids = new Set((cg.whitelistedUids || []).map(String));
    this.whitelistedRpids = new Set((cg.whitelistedRpids || []).map(String));
  }

  resetVideoContext() {
    this._seenCommentCounts.clear();
  }

  evaluateComment(item) {
    if (!this.cg.enabled) return { blocked: false };

    const rpid = item.rpid != null ? String(item.rpid) : '';
    const uid = item.uid != null ? String(item.uid) : '';
    if ((rpid && this.whitelistedRpids.has(rpid)) || (uid && this.whitelistedUids.has(uid))) {
      return { blocked: false };
    }

    if (uid && this.blockedUids.has(uid)) {
      return { blocked: true, category: 'blocked_uid', reason: `已屏蔽用户 (${uid})` };
    }
    if (uid && this.subscribedUids.has(uid)) {
      return { blocked: true, category: 'subscribed_uid', reason: `社区黑名单订阅 (${uid})` };
    }
    if (uid && this.autoRememberedBotUids.has(uid)) {
      return { blocked: true, category: 'ai_bot', reason: `已记忆大肥鱼/AI号 (${uid})` };
    }

    const uname = String(item.uname || '').trim();
    if (this.cg.knownBots?.enabled) {
      if ((uid && this.knownBotUids.has(uid)) || (uname && this.knownBotNames.has(uname.toLowerCase()))) {
        return { blocked: true, category: 'known_bot', reason: `已知AI总结机器人 (${uname || uid})` };
      }
    }

    const raw = String(item.content || '');
    const text = normalizeText(raw);
    if (!text && !item.hasShopCard && !item.officialLabel) return { blocked: false };

    // Strip "回复 @xxx :" and @mentions so replying to a bot/troll doesn't falsely trigger on the bot's name
    const body = stripReplyAndMentions(text);
    const lower = body.toLowerCase();

    for (const kw of this.customKeywords) {
      if (lower.includes(kw)) {
        return { blocked: true, category: 'custom', reason: `自定义屏蔽词「${kw}」` };
      }
    }
    for (const re of this.customRegexes) {
      if (re.test(body)) {
        return { blocked: true, category: 'custom', reason: '自定义正则' };
      }
    }

    // 1. Spam / promo / shopping card / repeat bots
    if (this.cg.spamBot?.enabled) {
      if (item.hasShopCard) {
        return { blocked: true, category: 'spam_bot', reason: '评论区带货/推广卡片' };
      }
      for (const re of this.spamHardRes) {
        if (re.test(body)) {
          return { blocked: true, category: 'spam_bot', reason: '引流/广告机器人' };
        }
      }
      const level = typeof item.level === 'number' ? item.level : 6;
      const isDefaultName = /^bili_\d+$/i.test(uname);
      if (level <= (this.cg.spamBot.lowLevelMax ?? 1) || isDefaultName) {
        for (const re of this.spamWeakRes) {
          if (re.test(body)) {
            return { blocked: true, category: 'spam_bot', reason: `低级引流号(LV${level})` };
          }
        }
      }
      const minLen = this.cg.spamBot.dedupeMinLength ?? 8;
      const minRep = this.cg.spamBot.dedupeMinRepeat ?? 3;
      if (body.length >= minLen) {
        const key = body.replace(/[^\u4e00-\u9fa5a-zA-Z0-9]/g, '').toLowerCase();
        if (key.length >= minLen) {
          const nextCount = (this._seenCommentCounts.get(key) || 0) + 1;
          this._seenCommentCounts.set(key, nextCount);
          if (nextCount >= minRep) {
            return { blocked: true, category: 'spam_bot', reason: `复读水军(×${nextCount})` };
          }
        }
      }
    }

    // 2. Controversial / ratioed / flame comments
    if (this.cg.controversy?.enabled) {
      const like = Math.max(0, Number(item.like) || 0);
      const rcount = Math.max(0, Number(item.rcount) || 0);
      const minReplies = this.cg.controversy.minRepliesForRatio ?? 10;
      const ratioThreshold = this.cg.controversy.replyToLikeRatio ?? 0.45;
      const lowLikeMax = this.cg.controversy.lowLikeMax ?? 3;
      const lowLikeMinReplies = this.cg.controversy.lowLikeMinReplies ?? 6;

      if (rcount >= minReplies && rcount / Math.max(like, 1) >= ratioThreshold) {
        return {
          blocked: true,
          category: 'controversy',
          reason: `争议吵架楼(${like}赞/${rcount}回复)`,
        };
      }
      if (like <= lowLikeMax && rcount >= lowLikeMinReplies) {
        return {
          blocked: true,
          category: 'controversy',
          reason: `低赞多回复争议(${like}赞/${rcount}回复)`,
        };
      }
      for (const re of this.attackRes) {
        if (re.test(body)) {
          return { blocked: true, category: 'controversy', reason: '戾气/人身攻击' };
        }
      }
    }

    // 3. Troll / bait comments
    if (this.cg.trollBait?.enabled) {
      for (const re of this.trollCommentRes) {
        if (re.test(body)) {
          return { blocked: true, category: 'troll_bait', reason: '串子/钓鱼引战' };
        }
      }
    }

    // 4. Topic packs
    for (const pack of this.topicPacks) {
      if (!pack.enabled) continue;
      for (const re of pack.regexes) {
        if (re.test(body)) {
          return { blocked: true, category: `topic_${pack.key}`, reason: pack.label };
        }
      }
    }

    // 5. Dafeiyu & DeepSeek/LLM AI Bot multi-signal scorer
    if (this.cg.aiBot?.enabled) {
      const aiRes = this.scoreAiBot(item, text, body);
      const threshold = this.cg.aiBot.scoreThreshold ?? 58;
      if (aiRes.score >= threshold) {
        const shouldRemember = uid && aiRes.score >= (this.cg.aiBot.autoMemoryThreshold ?? 70);
        if (shouldRemember) {
          this.autoRememberedBotUids.add(uid);
        }
        return {
          blocked: true,
          category: 'ai_bot',
          reason: `大肥鱼/AI机器人(${aiRes.score}分: ${aiRes.signals.slice(0, 3).join('+')})`,
          score: aiRes.score,
          rememberUid: shouldRemember ? uid : null,
        };
      }
    }

    return { blocked: false };
  }

  scoreAiBot(item, rawText, strippedBody) {
    const cfg = this.cg.aiBot || {};
    const signals = [];
    let score = 0;
    let hasSolid = false;

    // 0. Official Bilibili AI label
    if (item.officialLabel && this.officialLabelRe && this.officialLabelRe.test(String(item.officialLabel))) {
      return { score: 100, signals: ['官方AI标识'] };
    }

    const uname = String(item.uname || '').trim();
    const sign = String(item.sign || '').trim();

    // 1. Account nickname (diminishing return: strongest full, second half)
    const nameHits = [];
    for (const r of this.aiNameRules) {
      if (uname && r.regex.test(uname)) {
        nameHits.push(r);
        if (r.solid) hasSolid = true;
      }
    }
    nameHits.sort((a, b) => b.weight - a.weight);
    if (nameHits[0]) {
      score += nameHits[0].weight;
      signals.push(nameHits[0].label);
      if (nameHits[1]) {
        score += Math.round(nameHits[1].weight * 0.4);
        signals.push(nameHits[1].label);
      }
    }

    // 2. Bio/signature (exempt real owners who write "家养肥鱼@xxx")
    const isOwnerSign = sign && this.ownerSignExemptRe && this.ownerSignExemptRe.test(sign);
    if (sign && !isOwnerSign) {
      let bestSign = null;
      for (const r of this.aiSignRules) {
        if (r.regex.test(sign)) {
          if (!bestSign || r.weight > bestSign.weight) bestSign = r;
          if (r.solid) hasSolid = true;
        }
      }
      if (bestSign) {
        score += bestSign.weight;
        signals.push(bestSign.label);
      }
    }

    // 3. Dafeiyu / AI persona text rules (clean false-positive master words first)
    const cleanBody = this.masterFalsePositiveRe
      ? strippedBody.replace(this.masterFalsePositiveRe, '')
      : strippedBody;

    const dfyHits = [];
    for (const r of this.dafeiyuTextRules) {
      if (r.regex.test(cleanBody)) {
        dfyHits.push(r);
        if (r.solid) hasSolid = true;
      }
    }
    dfyHits.sort((a, b) => b.weight - a.weight);
    if (dfyHits[0]) {
      score += dfyHits[0].weight;
      signals.push(dfyHits[0].label);
      if (dfyHits[1]) {
        score += Math.round(dfyHits[1].weight * 0.5);
        signals.push(dfyHits[1].label);
      }
    }

    // 4. Generic LLM essay phrasing
    let phraseHits = 0;
    for (const p of this.aiPhrases) {
      if (p.regex.test(cleanBody)) {
        score += p.weight;
        signals.push(p.label);
        phraseHits++;
        if (p.solid) hasSolid = true;
      }
    }
    if (phraseHits >= 3) hasSolid = true;

    // 5. Formatting fingerprints
    const emDashCount = (cleanBody.match(/——/g) || []).length;
    if (emDashCount >= 2) {
      score += cfg.emDashMultiWeight ?? 26;
      signals.push(`破折号×${emDashCount}`);
    } else if (emDashCount === 1) {
      score += cfg.emDashSingleWeight ?? 12;
      signals.push('破折号');
    }

    const listMarkers = (cleanBody.match(/(?:^|\s)(?:[1-9][\.、\)]|[①②③④⑤])/g) || []).length;
    if (listMarkers >= 2) {
      score += cfg.numberedListWeight ?? 22;
      signals.push(`分点×${listMarkers}`);
      hasSolid = true;
    }

    const quotePairs = (cleanBody.match(/(?:「[^」]{1,18}」|“[^”]{1,18}”)/g) || []).length;
    if (quotePairs >= 3) {
      score += cfg.quoteDensityWeight ?? 12;
      signals.push(`高频引号×${quotePairs}`);
    }

    const hasBiliEmoji = /\[[\u4e00-\u9fa5a-zA-Z0-9_]{1,12}\]/.test(rawText);
    const hasTimestamp = /\b\d{1,2}[:：]\d{2}\b/.test(cleanBody);
    const hasCasual = this.humanCasualRe.test(cleanBody);
    const hasFormalPunct = (cleanBody.match(/[。；：]/g) || []).length >= 2;

    if (cleanBody.length >= 65 && cleanBody.length <= 450 && hasFormalPunct && !hasBiliEmoji && !hasCasual) {
      score += cfg.formalCleanLongTextWeight ?? 18;
      signals.push('规范无口语');
    }

    const level = typeof item.level === 'number' ? item.level : 6;
    if (level <= 2 && cleanBody.length >= 80 && hasFormalPunct) {
      score += cfg.lowLevelLongEssayWeight ?? 16;
      signals.push(`LV${level}小作文`);
    } else if (level <= 3 && score >= 25) {
      score += 12;
      signals.push(`LV${level}新号`);
    }

    if (/^bili_\d+$/i.test(uname) && cleanBody.length >= 50) {
      score += cfg.defaultUsernameWeight ?? 12;
      signals.push('默认名');
    }

    // Human protections (anti-false-positive)
    if (hasBiliEmoji) score += cfg.humanEmojiDiscount ?? -16;
    if (hasTimestamp) score += cfg.humanTimestampDiscount ?? -16;
    if (hasCasual) score += cfg.humanCasualWordDiscount ?? -12;

    const like = Math.max(0, Number(item.like) || 0);
    const rcount = Math.max(0, Number(item.rcount) || 0);
    if (like >= (cfg.highLikeProtection ?? 200) && rcount / Math.max(like, 1) < 0.25) {
      score -= 15;
    }

    // Weak-only signal cap (from Mrgaols 3100-comment calibration): avoid false-blocking humans with just a whale name or one em-dash
    if (!hasSolid) {
      score = Math.min(score, cfg.weakOnlyMaxScore ?? 48);
    }

    return { score: Math.max(0, Math.min(99, Math.round(score))), signals };
  }

  evaluateDanmaku(dm) {
    if (!this.cg.enabled || !this.cg.danmakuGuard?.enabled) return { blocked: false };

    const hash = dm.midHash != null ? String(dm.midHash) : '';
    if (hash && this.blockedDanmakuHashes.has(hash)) {
      return { blocked: true, category: 'blocked_dm_hash', reason: '已屏蔽弹幕发送者' };
    }

    const text = normalizeText(dm.text || '');
    if (!text) return { blocked: false };

    const lower = text.toLowerCase();
    for (const kw of this.customKeywords) {
      if (lower.includes(kw)) {
        return { blocked: true, category: 'custom', reason: `自定义屏蔽词「${kw}」` };
      }
    }
    for (const re of this.customRegexes) {
      if (re.test(text)) {
        return { blocked: true, category: 'custom', reason: '自定义正则' };
      }
    }

    for (const re of this.trollDanmakuRes) {
      if (re.test(text)) {
        return { blocked: true, category: 'troll_danmaku', reason: '串子/引战弹幕' };
      }
    }

    for (const pack of this.topicPacks) {
      if (!pack.enabled || pack.key === 'lowEffort') continue;
      for (const re of pack.regexes) {
        if (re.test(text)) {
          return { blocked: true, category: `dm_topic_${pack.key}`, reason: `弹幕·${pack.label}` };
        }
      }
    }

    return { blocked: false };
  }
}

  root.__BiliGuardEngine = BiliGuardEngine;
  root.__BiliGuardParseUidList = parseUidListText;
})(window);
