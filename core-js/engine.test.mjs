import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import { BiliGuardEngine, parseUidListText } from './engine.mjs';

const rules = JSON.parse(
  fs.readFileSync(new URL('../rules/default-rules.json', import.meta.url), 'utf8'),
);

test('blocks DeepSeek/LLM style AI comment bots', () => {
  const engine = new BiliGuardEngine(rules);
  const res = engine.evaluateComment({
    rpid: '1001',
    uid: '999',
    uname: 'bili_23891023',
    level: 2,
    like: 1,
    rcount: 0,
    content:
      '这个视频分析得非常深刻。首先，作者抓住了问题的核心在于成本控制；其次，从某种意义上来说，这背后反映了整个行业的内卷——不仅影响了体验，而且改变了预期。总的来说，非常值得我们深思，期待up主后续带来更多精彩内容。',
  });
  assert.equal(res.blocked, true);
  assert.equal(res.category, 'ai_bot');
});

test('blocks Dafeiyu (大肥鱼/鲸鱼娘) bots by nickname/persona/sign and remembers UID automatically', () => {
  const engine = new BiliGuardEngine(rules);
  const res1 = engine.evaluateComment({
    rpid: '2001',
    uid: '555001',
    uname: '某人的大肥鱼',
    level: 2,
    like: 0,
    rcount: 0,
    content: '（摇了摇尾巴吐泡泡）本鲸看完了！这条我记下了，回去向主人汇报！',
  });
  assert.equal(res1.blocked, true);
  assert.equal(res1.category, 'ai_bot');
  assert.equal(res1.rememberUid, '555001');

  // Next comment from same UID is blocked immediately via Auto-Memory even if short & neutral
  const res2 = engine.evaluateComment({
    rpid: '2002',
    uid: '555001',
    uname: '某人的大肥鱼',
    level: 2,
    like: 0,
    rcount: 0,
    content: '确实不错',
  });
  assert.equal(res2.blocked, true);
  assert.equal(res2.category, 'ai_bot');
});

test('blocks known Bilibili AI summary bots from bilibili-cleaner list', () => {
  const engine = new BiliGuardEngine(rules);
  const res = engine.evaluateComment({
    rpid: '2003',
    uid: '1141159409',
    uname: 'AI视频小助理',
    level: 4,
    like: 50,
    rcount: 2,
    content: '视频核心内容整理如下',
  });
  assert.equal(res.blocked, true);
  assert.equal(res.category, 'known_bot');
});

test('does NOT false-positive humans replying to a dafeiyu bot or using "主人公/日本鱼/鲸" alone', () => {
  const engine = new BiliGuardEngine(rules);
  // Human replying to a dafeiyu account
  const replyToFish = engine.evaluateComment({
    rpid: '2010',
    uid: '777001',
    uname: '正常观众',
    level: 5,
    like: 5,
    rcount: 0,
    content: '回复 @某人的大肥鱼 : 滚回鱼塘去吧',
  });
  assert.equal(replyToFish.blocked, false);

  // Human whose username happens to contain 鲸 + normal discussion mentioning 主人公/日本鱼
  const whaleHuman = engine.evaluateComment({
    rpid: '2011',
    uid: '777002',
    uname: '蓝鲸画师',
    level: 5,
    like: 10,
    rcount: 1,
    content: '这部番的主人公成长线写得很好，顺便那个日本鱼料理看着真香',
  });
  assert.equal(whaleHuman.blocked, false);

  // Owner bio "家养肥鱼@xxx" should not trigger bio penalty
  const ownerHuman = engine.evaluateComment({
    rpid: '2012',
    uid: '777003',
    uname: '开发者小王',
    sign: '家养肥鱼@小王的肥鱼',
    level: 6,
    like: 8,
    rcount: 0,
    content: '这个架构讲得很清楚，收藏了',
  });
  assert.equal(ownerHuman.blocked, false);
});

test('supports community UID text subscriptions and JSON exports', () => {
  const uids = parseUidListText('# AI 泔水\n17966\n43511 # bot\ninvalid\n');
  assert.deepEqual(Array.from(uids), ['17966', '43511']);

  const jsonUids = parseUidListText(JSON.stringify([{ mid: 123456 }, { uid: '654321' }]));
  assert.deepEqual(Array.from(jsonUids), ['123456', '654321']);

  const engine = new BiliGuardEngine(rules, uids);
  const res = engine.evaluateComment({
    rpid: '2020',
    uid: '17966',
    uname: '某营销号',
    level: 5,
    like: 20,
    rcount: 1,
    content: '大家好',
  });
  assert.equal(res.blocked, true);
  assert.equal(res.category, 'subscribed_uid');
});

test('does NOT false-positive thoughtful human long comment with timestamp and casual tone', () => {
  const engine = new BiliGuardEngine(rules);
  const res = engine.evaluateComment({
    rpid: '1002',
    uid: '888',
    uname: '普通路人甲',
    level: 5,
    like: 42,
    rcount: 3,
    content:
      '03:25 那里真的笑死我了[doge] 我之前买过同款显卡，实测满载温度比视频里高个五六度，大概是机箱风道不太一样，不过这个价位确实真香。',
  });
  assert.equal(res.blocked, false);
});

test('blocks high-reply low-like controversial flame comments and troll danmaku', () => {
  const engine = new BiliGuardEngine(rules);
  const flame = engine.evaluateComment({
    rpid: '1003',
    uid: '777',
    uname: '正常名字',
    level: 5,
    like: 12,
    rcount: 35,
    content: '我觉得这个评测还是太主观了一点，数据样本不够大。',
  });
  assert.equal(flame.blocked, true);
  assert.equal(flame.category, 'controversy');

  const dm1 = engine.evaluateDanmaku({ text: '不看就滚', midHash: 'abc123' });
  assert.equal(dm1.blocked, true);
  const dm2 = engine.evaluateDanmaku({ text: '不会真有人信吧', midHash: 'abc124' });
  assert.equal(dm2.blocked, true);
  const dmOk = engine.evaluateDanmaku({ text: '前方高能哈哈哈', midHash: 'abc125' });
  assert.equal(dmOk.blocked, false);
});

test('respects whitelist overrides for false-positive recovery', () => {
  const customRules = structuredClone(rules);
  customRules.commentGuard.whitelistedRpids = ['1003'];
  const engine = new BiliGuardEngine(customRules);
  const res = engine.evaluateComment({
    rpid: '1003',
    uid: '777',
    uname: '正常名字',
    level: 5,
    like: 12,
    rcount: 35,
    content: '我觉得这个评测还是太主观了一点，数据样本不够大。',
  });
  assert.equal(res.blocked, false);
});
