/* BiliGuard Main-World Network Hook (Comments JSON + Danmaku Protobuf/XML) */
(function () {
  if (window.__biliGuardInjected) return;
  window.__biliGuardInjected = true;

  const CHANNEL = 'BILIGUARD_V1';
  let engine = null;
  let currentUrl = location.href;
  const hiddenComments = [];
  const hiddenDanmaku = [];
  const hiddenRpidSet = new Set();

  function emitStats() {
    window.postMessage(
      {
        channel: CHANNEL,
        type: 'STATS_UPDATE',
        url: location.href,
        hiddenComments: hiddenComments.slice(-120),
        hiddenDanmakuCount: hiddenDanmaku.length,
        hiddenDanmakuSample: hiddenDanmaku.slice(-40),
      },
      '*',
    );
  }

  function resetForUrlIfNeeded() {
    if (location.href !== currentUrl) {
      currentUrl = location.href;
      hiddenComments.length = 0;
      hiddenDanmaku.length = 0;
      hiddenRpidSet.clear();
      if (engine) engine.resetVideoContext();
      emitStats();
    }
  }

  window.addEventListener('message', (ev) => {
    if (ev.source !== window || !ev.data || ev.data.channel !== CHANNEL) return;
    if (ev.data.type === 'SET_RULES' && window.__BiliGuardEngine) {
      engine = new window.__BiliGuardEngine(ev.data.rules, ev.data.subscribedUids || []);
      emitStats();
    } else if (ev.data.type === 'REQUEST_STATS') {
      emitStats();
    }
  });

  function hasShopCard(reply) {
    if (!reply || typeof reply !== 'object') return false;
    const jumpUrl = reply.content?.jump_url;
    if (jumpUrl && typeof jumpUrl === 'object') {
      for (const v of Object.values(jumpUrl)) {
        if (v && (v.extra?.goods_cm_control || v.extra?.is_word_search === false && /taobao|jd\.com|mall\.bilibili|b23\.tv\/mall/i.test(String(v.url || '')))) {
          return true;
        }
      }
    }
    return false;
  }

  function filterReplyArray(arr) {
    if (!Array.isArray(arr) || !engine) return arr;
    const kept = [];
    for (const r of arr) {
      if (!r || typeof r !== 'object') {
        kept.push(r);
        continue;
      }
      const item = {
        rpid: r.rpid_str || r.rpid,
        uid: r.mid_str || r.mid || r.member?.mid,
        uname: r.member?.uname || '',
        sign: r.member?.sign || '',
        level: r.member?.level_info?.current_level,
        officialLabel: (r.card_label || []).map((c) => c?.text_content || '').join(' ') || r.reply_control?.ai_tag || '',
        content: r.content?.message || '',
        like: r.like || 0,
        rcount: r.rcount || r.count || 0,
        hasShopCard: hasShopCard(r),
      };
      const verdict = engine.evaluateComment(item);
      if (verdict.blocked) {
        if (verdict.rememberUid) {
          window.postMessage({ channel: CHANNEL, type: 'REMEMBER_BOT_UID', uid: verdict.rememberUid }, '*');
        }
        const key = String(item.rpid || Math.random());
        if (!hiddenRpidSet.has(key)) {
          hiddenRpidSet.add(key);
          hiddenComments.push({
            rpid: String(item.rpid || ''),
            uid: String(item.uid || ''),
            uname: item.uname,
            level: item.level ?? 0,
            like: item.like,
            rcount: item.rcount,
            content: item.content.slice(0, 220),
            category: verdict.category,
            reason: verdict.reason,
          });
        }
        continue;
      }
      if (Array.isArray(r.replies) && r.replies.length > 0) {
        r.replies = filterReplyArray(r.replies);
      }
      kept.push(r);
    }
    return kept;
  }

  function filterCommentPayload(json) {
    if (!json || json.code !== 0 || !json.data || !engine) return json;
    resetForUrlIfNeeded();
    const d = json.data;
    if (Array.isArray(d.replies)) d.replies = filterReplyArray(d.replies);
    if (Array.isArray(d.top_replies)) d.top_replies = filterReplyArray(d.top_replies);
    if (d.top && Array.isArray(d.top.upper)) d.top.upper = filterReplyArray(d.top.upper);
    if (d.top && d.top.upper && !Array.isArray(d.top.upper) && Array.isArray(d.top.upper.replies)) {
      d.top.upper.replies = filterReplyArray(d.top.upper.replies);
    }
    emitStats();
    return json;
  }

  // Minimal zero-dependency protobuf wire-format filter for DmSegMobileReply (repeated field 1 = DanmakuElem)
  function readVarint(buf, pos) {
    let val = 0n;
    let shift = 0n;
    while (pos < buf.length) {
      const b = buf[pos++];
      val |= BigInt(b & 0x7f) << shift;
      if ((b & 0x80) === 0) return { val: Number(val), pos };
      shift += 7n;
      if (shift > 63n) break;
    }
    return null;
  }

  const textDecoder = new TextDecoder('utf-8');

  function extractDanmakuFields(elemBytes) {
    let pos = 0;
    let midHash = '';
    let content = '';
    while (pos < elemBytes.length) {
      const tagRes = readVarint(elemBytes, pos);
      if (!tagRes) break;
      const tag = tagRes.val;
      pos = tagRes.pos;
      const fieldNum = tag >>> 3;
      const wireType = tag & 7;
      if (wireType === 0) {
        const v = readVarint(elemBytes, pos);
        if (!v) break;
        pos = v.pos;
      } else if (wireType === 1) {
        pos += 8;
      } else if (wireType === 2) {
        const lenRes = readVarint(elemBytes, pos);
        if (!lenRes) break;
        pos = lenRes.pos;
        const end = pos + lenRes.val;
        if (end > elemBytes.length) break;
        if (fieldNum === 6) midHash = textDecoder.decode(elemBytes.subarray(pos, end));
        else if (fieldNum === 7) content = textDecoder.decode(elemBytes.subarray(pos, end));
        pos = end;
      } else if (wireType === 5) {
        pos += 4;
      } else {
        break;
      }
    }
    return { midHash, content };
  }

  function filterDanmakuProtobuf(arrayBuffer) {
    if (!engine) return arrayBuffer;
    resetForUrlIfNeeded();
    const buf = new Uint8Array(arrayBuffer);
    const chunks = [];
    let totalLen = 0;
    let pos = 0;
    let changed = false;

    while (pos < buf.length) {
      const start = pos;
      const tagRes = readVarint(buf, pos);
      if (!tagRes) return arrayBuffer;
      const tag = tagRes.val;
      pos = tagRes.pos;
      const fieldNum = tag >>> 3;
      const wireType = tag & 7;

      if (wireType === 0) {
        const v = readVarint(buf, pos);
        if (!v) return arrayBuffer;
        pos = v.pos;
      } else if (wireType === 1) {
        pos += 8;
      } else if (wireType === 2) {
        const lenRes = readVarint(buf, pos);
        if (!lenRes) return arrayBuffer;
        pos = lenRes.pos;
        const end = pos + lenRes.val;
        if (end > buf.length) return arrayBuffer;
        if (fieldNum === 1) {
          const elem = buf.subarray(pos, end);
          const { midHash, content } = extractDanmakuFields(elem);
          const verdict = engine.evaluateDanmaku({ text: content, midHash });
          if (verdict.blocked) {
            changed = true;
            hiddenDanmaku.push({ text: content.slice(0, 80), midHash, reason: verdict.reason });
            pos = end;
            continue;
          }
        }
        pos = end;
      } else if (wireType === 5) {
        pos += 4;
      } else {
        return arrayBuffer;
      }
      const slice = buf.subarray(start, pos);
      chunks.push(slice);
      totalLen += slice.length;
    }

    if (!changed) return arrayBuffer;
    const out = new Uint8Array(totalLen);
    let off = 0;
    for (const c of chunks) {
      out.set(c, off);
      off += c.length;
    }
    emitStats();
    return out.buffer;
  }

  function isCommentUrl(url) {
    return /\/x\/v2\/reply\/(?:wbi\/)?(?:main|reply)\b/.test(url);
  }

  function isDanmakuSegUrl(url) {
    return /\/x\/v2\/dm\/(?:web\/)?seg\.so\b/.test(url);
  }

  // Hook fetch
  const origFetch = window.fetch;
  window.fetch = async function (...args) {
    const res = await origFetch.apply(this, args);
    try {
      const reqUrl = typeof args[0] === 'string' ? args[0] : args[0]?.url || res.url || '';
      if (!engine || !reqUrl) return res;

      if (isCommentUrl(reqUrl)) {
        const clone = res.clone();
        const json = await clone.json();
        const filtered = filterCommentPayload(json);
        const body = JSON.stringify(filtered);
        const headers = new Headers(res.headers);
        headers.delete('content-length');
        return new Response(body, {
          status: res.status,
          statusText: res.statusText,
          headers,
        });
      }

      if (isDanmakuSegUrl(reqUrl)) {
        const clone = res.clone();
        const ab = await clone.arrayBuffer();
        const filteredAb = filterDanmakuProtobuf(ab);
        const headers = new Headers(res.headers);
        headers.delete('content-length');
        return new Response(filteredAb, {
          status: res.status,
          statusText: res.statusText,
          headers,
        });
      }
    } catch {
      // Fail open: never break Bilibili page loading
    }
    return res;
  };

  // Hook XMLHttpRequest (Bilibili danmaku player often uses XHR arraybuffer)
  const origOpen = XMLHttpRequest.prototype.open;
  const origSend = XMLHttpRequest.prototype.send;

  XMLHttpRequest.prototype.open = function (method, url, ...rest) {
    this.__bgUrl = typeof url === 'string' ? url : String(url || '');
    return origOpen.call(this, method, url, ...rest);
  };

  XMLHttpRequest.prototype.send = function (...args) {
    const url = this.__bgUrl || '';
    if (isDanmakuSegUrl(url) || isCommentUrl(url)) {
      this.addEventListener('readystatechange', function () {
        if (this.readyState !== 4 || this.status !== 200 || !engine) return;
        try {
          if (isDanmakuSegUrl(url) && this.response instanceof ArrayBuffer) {
            const filtered = filterDanmakuProtobuf(this.response);
            Object.defineProperty(this, 'response', { configurable: true, value: filtered });
          } else if (isCommentUrl(url) && typeof this.responseText === 'string') {
            const json = JSON.parse(this.responseText);
            const filtered = filterCommentPayload(json);
            const text = JSON.stringify(filtered);
            Object.defineProperty(this, 'responseText', { configurable: true, value: text });
            if (this.responseType === '' || this.responseType === 'text') {
              Object.defineProperty(this, 'response', { configurable: true, value: text });
            } else if (this.responseType === 'json') {
              Object.defineProperty(this, 'response', { configurable: true, value: filtered });
            }
          }
        } catch {
          // Fail open
        }
      });
    }
    return origSend.apply(this, args);
  };

  // Request initial rules from content script
  window.postMessage({ channel: CHANNEL, type: 'READY' }, '*');
})();
