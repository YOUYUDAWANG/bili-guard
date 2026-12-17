import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import vm from 'node:vm';

// Test the exact protobuf danmaku filter inside extension/src/inject.js!
function encodeVarint(n) {
  const bytes = [];
  let v = BigInt(n);
  while (v >= 0x80n) {
    bytes.push(Number((v & 0x7fn) | 0x80n));
    v >>= 7n;
  }
  bytes.push(Number(v));
  return bytes;
}

function encodeStringField(fieldNum, str) {
  const data = Buffer.from(str, 'utf8');
  return Buffer.concat([Buffer.from(encodeVarint((fieldNum << 3) | 2)), Buffer.from(encodeVarint(data.length)), data]);
}

function encodeDmElem(id, progress, mode, midHash, content) {
  return Buffer.concat([
    Buffer.from(encodeVarint((1 << 3) | 0)),
    Buffer.from(encodeVarint(id)),
    Buffer.from(encodeVarint((2 << 3) | 0)),
    Buffer.from(encodeVarint(progress)),
    Buffer.from(encodeVarint((3 << 3) | 0)),
    Buffer.from(encodeVarint(mode)),
    encodeStringField(6, midHash),
    encodeStringField(7, content),
  ]);
}

function encodeSegReply(elems) {
  return Buffer.concat(
    elems.map((e) =>
      Buffer.concat([Buffer.from(encodeVarint((1 << 3) | 2)), Buffer.from(encodeVarint(e.length)), e]),
    ),
  );
}

test('extension inject.js filters troll danmaku protobuf and preserves clean danmaku intact', async () => {
  const rules = JSON.parse(fs.readFileSync(new URL('../rules/default-rules.json', import.meta.url), 'utf8'));
  const engineSrc = fs.readFileSync(new URL('../extension/src/engine-global.js', import.meta.url), 'utf8');
  const injectSrc = fs.readFileSync(new URL('../extension/src/inject.js', import.meta.url), 'utf8');

  const segBuf = encodeSegReply([
    encodeDmElem(1, 1000, 1, 'hash_ok', '哈哈哈太好玩了'),
    encodeDmElem(2, 2000, 1, 'hash_troll', '就这？'),
    encodeDmElem(3, 3000, 1, 'hash_troll2', '不会真有人看这个吧'),
    encodeDmElem(4, 4000, 1, 'hash_ok2', '前方高能'),
  ]);

  const listeners = [];
  let postedStats = null;
  const fakeWindow = {
    location: { href: 'https://www.bilibili.com/video/BV1bY4y1v7Mb/' },
    addEventListener(type, fn) {
      if (type === 'message') listeners.push(fn);
    },
    postMessage(msg) {
      if (msg?.type === 'STATS_UPDATE') postedStats = msg;
    },
    fetch: async () => new Response(segBuf, { status: 200 }),
    XMLHttpRequest: class {
      open() {}
      send() {}
      addEventListener() {}
    },
    Headers,
    Response,
    TextDecoder,
  };
  const ctx = vm.createContext(fakeWindow);
  vm.runInContext('this.window = this;', ctx);
  vm.runInContext(engineSrc, ctx);
  vm.runInContext(injectSrc, ctx);
  const vmWin = vm.runInContext('window', ctx);

  // Deliver rules via message
  for (const fn of listeners) {
    fn({ source: vmWin, data: { channel: 'BILIGUARD_V1', type: 'SET_RULES', rules } });
  }

  const res = await vmWin.fetch('https://api.bilibili.com/x/v2/dm/web/seg.so?type=1&oid=123&segment_index=1');
  const outBuf = Buffer.from(await res.arrayBuffer());
  const outStr = outBuf.toString('utf8');
  assert.ok(outStr.includes('哈哈哈太好玩了'));
  assert.ok(outStr.includes('前方高能'));
  assert.ok(!outStr.includes('就这？'));
  assert.ok(!outStr.includes('不会真有人看这个吧'));
  assert.equal(postedStats.hiddenDanmakuCount, 2);
});
