/* BiliGuard Isolated Content Script: Settings Sync + Subtle "已守护隐藏 N 条" Bar */
(function () {
  const CHANNEL = 'BILIGUARD_V1';
  let currentRules = null;
  let subscribedUids = [];
  let lastStats = { hiddenComments: [], hiddenDanmakuCount: 0, hiddenDanmakuSample: [] };
  let drawerOpen = false;

  function parseUidListText(raw) {
    const out = new Set();
    for (const line of String(raw || '').split(/\r?\n/)) {
      const clean = line.split('#')[0].trim();
      if (/^\d{3,20}$/.test(clean)) out.add(clean);
    }
    return Array.from(out);
  }

  async function loadSubscribedUids(rules) {
    const subs = (rules?.commentGuard?.uidSubscriptions || []).filter((s) => s && s.enabled && s.url);
    if (subs.length === 0) return [];
    const cacheKey = 'biliGuardSubCacheV1';
    const stored = await chrome.storage.local.get([cacheKey]);
    const cache = stored[cacheKey] || {};
    const now = Date.now();
    const TTL = 24 * 60 * 60 * 1000;
    const all = new Set();
    let dirty = false;

    for (const sub of subs) {
      const entry = cache[sub.url];
      if (entry && Array.isArray(entry.uids) && now - (entry.at || 0) < TTL) {
        for (const u of entry.uids) all.add(u);
      } else {
        if (entry && Array.isArray(entry.uids)) {
          for (const u of entry.uids) all.add(u);
        }
        try {
          const resp = await fetch(sub.url);
          if (resp.ok) {
            const uids = parseUidListText(await resp.text());
            cache[sub.url] = { at: now, uids };
            for (const u of uids) all.add(u);
            dirty = true;
          }
        } catch {
          // Fail open on network error
        }
      }
    }
    if (dirty) {
      await chrome.storage.local.set({ [cacheKey]: cache });
    }
    return Array.from(all);
  }

  async function loadRules() {
    const defaultUrl = chrome.runtime.getURL('rules/default-rules.json');
    const defaults = await fetch(defaultUrl).then((r) => r.json());
    const stored = await chrome.storage.local.get(['biliGuardRules']);
    if (stored.biliGuardRules) {
      currentRules = deepMerge(defaults, stored.biliGuardRules);
    } else {
      currentRules = defaults;
    }
    subscribedUids = await loadSubscribedUids(currentRules);
    window.postMessage({ channel: CHANNEL, type: 'SET_RULES', rules: currentRules, subscribedUids }, '*');
  }

  function deepMerge(base, patch) {
    if (!patch || typeof patch !== 'object' || Array.isArray(patch)) return patch ?? base;
    const out = { ...base };
    for (const [k, v] of Object.entries(patch)) {
      if (v && typeof v === 'object' && !Array.isArray(v) && base && typeof base[k] === 'object' && !Array.isArray(base[k])) {
        out[k] = deepMerge(base[k], v);
      } else {
        out[k] = v;
      }
    }
    return out;
  }

  async function saveRules(next) {
    currentRules = next;
    await chrome.storage.local.set({ biliGuardRules: next });
    window.postMessage({ channel: CHANNEL, type: 'SET_RULES', rules: currentRules, subscribedUids }, '*');
  }

  function ensureBarContainer() {
    let host = document.getElementById('biliguard-bar-host');
    if (host && host.isConnected) return host;

    const anchor =
      document.querySelector('#commentapp') ||
      document.querySelector('bili-comments') ||
      document.querySelector('.comment-m-v1') ||
      document.querySelector('#comment');
    if (!anchor || !anchor.parentElement) return null;

    host = document.createElement('div');
    host.id = 'biliguard-bar-host';
    host.style.cssText = 'margin: 8px 0 4px 0; font-family: -apple-system, BlinkMacSystemFont, "PingFang SC", sans-serif;';
    const shadow = host.attachShadow({ mode: 'open' });
    shadow.innerHTML = `
      <style>
        .bg-wrap {
          border-radius: 10px;
          background: rgba(128, 128, 128, 0.06);
          border: 1px solid rgba(128, 128, 128, 0.14);
          padding: 7px 12px;
          color: #6b7280;
          font-size: 12px;
          line-height: 1.5;
        }
        .bg-row {
          display: flex;
          align-items: center;
          justify-content: space-between;
          gap: 10px;
          cursor: pointer;
          user-select: none;
        }
        .bg-row:hover { color: #374151; }
        .bg-left { display: flex; align-items: center; gap: 6px; }
        .bg-dot { width: 6px; height: 6px; border-radius: 50%; background: #3b82f6; opacity: 0.7; }
        .bg-toggle { font-size: 11px; color: #9ca3af; }
        .bg-drawer {
          margin-top: 8px;
          padding-top: 8px;
          border-top: 1px dashed rgba(128, 128, 128, 0.18);
          max-height: 300px;
          overflow-y: auto;
          display: none;
        }
        .bg-drawer.open { display: block; }
        .bg-item {
          padding: 6px 0;
          border-bottom: 1px solid rgba(128, 128, 128, 0.08);
          display: flex;
          flex-direction: column;
          gap: 3px;
        }
        .bg-item:last-child { border-bottom: none; }
        .bg-meta { display: flex; align-items: center; justify-content: space-between; gap: 8px; font-size: 11px; color: #9ca3af; }
        .bg-tag {
          background: rgba(59, 130, 246, 0.1);
          color: #2563eb;
          border-radius: 999px;
          padding: 1px 7px;
          font-size: 11px;
        }
        .bg-text { color: #4b5563; word-break: break-word; }
        .bg-btn {
          border: 1px solid rgba(128, 128, 128, 0.25);
          background: transparent;
          color: #6b7280;
          border-radius: 6px;
          padding: 1px 6px;
          font-size: 11px;
          cursor: pointer;
        }
        .bg-btn:hover { color: #111827; border-color: #6b7280; }
      </style>
      <div class="bg-wrap">
        <div class="bg-row" id="bg-header">
          <div class="bg-left">
            <span class="bg-dot"></span>
            <span id="bg-summary"></span>
          </div>
          <span class="bg-toggle" id="bg-toggle-text">点开复核</span>
        </div>
        <div class="bg-drawer" id="bg-drawer"></div>
      </div>
    `;
    shadow.getElementById('bg-header').addEventListener('click', () => {
      drawerOpen = !drawerOpen;
      renderBar();
    });
    anchor.parentElement.insertBefore(host, anchor);
    return host;
  }

  function escapeHtml(s) {
    return String(s || '')
      .replace(/&/g, '&amp;')
      .replace(/</g, '&lt;')
      .replace(/>/g, '&gt;');
  }

  function renderBar() {
    const show = currentRules?.commentGuard?.showHiddenCounter !== false;
    const cCount = lastStats.hiddenComments.length;
    const dCount = lastStats.hiddenDanmakuCount;
    const host = ensureBarContainer();
    if (!host) return;

    if (!show || (cCount === 0 && dCount === 0)) {
      host.style.display = 'none';
      return;
    }
    host.style.display = 'block';

    const shadow = host.shadowRoot;
    const label = currentRules?.commentGuard?.counterLabel || '已守护隐藏';
    const parts = [];
    if (cCount > 0) parts.push(`${cCount} 条评论`);
    if (dCount > 0) parts.push(`${dCount} 条弹幕`);
    shadow.getElementById('bg-summary').textContent = `${label} ${parts.join(' · ')}`;
    shadow.getElementById('bg-toggle-text').textContent = drawerOpen ? '收起' : '点开复核防误杀';

    const drawer = shadow.getElementById('bg-drawer');
    drawer.classList.toggle('open', drawerOpen);
    if (!drawerOpen) return;

    const rows = [];
    for (const c of lastStats.hiddenComments) {
      rows.push(`
        <div class="bg-item">
          <div class="bg-meta">
            <span>${escapeHtml(c.uname)} (LV${c.level} · ${c.like}赞/${c.rcount}回)</span>
            <span>
              <span class="bg-tag">${escapeHtml(c.reason)}</span>
              ${c.rpid ? `<button class="bg-btn" data-allow-rpid="${escapeHtml(c.rpid)}">误杀放行</button>` : ''}
            </span>
          </div>
          <div class="bg-text">${escapeHtml(c.content)}</div>
        </div>
      `);
    }
    if (lastStats.hiddenDanmakuSample.length > 0) {
      rows.push(`<div class="bg-meta" style="margin-top:6px;">已拦截串子弹幕样本（最近 ${lastStats.hiddenDanmakuSample.length} 条）：</div>`);
      for (const d of lastStats.hiddenDanmakuSample.slice(-15)) {
        rows.push(`
          <div class="bg-item">
            <div class="bg-meta">
              <span class="bg-text">${escapeHtml(d.text)}</span>
              <span class="bg-tag">${escapeHtml(d.reason)}</span>
            </div>
          </div>
        `);
      }
    }
    drawer.innerHTML = rows.join('');
    drawer.querySelectorAll('[data-allow-rpid]').forEach((btn) => {
      btn.addEventListener('click', async (e) => {
        e.stopPropagation();
        const rpid = btn.getAttribute('data-allow-rpid');
        if (!rpid || !currentRules) return;
        const list = new Set(currentRules.commentGuard.whitelistedRpids || []);
        list.add(rpid);
        currentRules.commentGuard.whitelistedRpids = Array.from(list);
        await saveRules(currentRules);
        btn.textContent = '已放行(刷新生效)';
        btn.disabled = true;
      });
    });
  }

  window.addEventListener('message', async (ev) => {
    if (ev.source !== window || !ev.data || ev.data.channel !== CHANNEL) return;
    if (ev.data.type === 'READY' && currentRules) {
      window.postMessage({ channel: CHANNEL, type: 'SET_RULES', rules: currentRules, subscribedUids }, '*');
    } else if (ev.data.type === 'REMEMBER_BOT_UID' && ev.data.uid && currentRules) {
      const uid = String(ev.data.uid);
      const cur = new Set(currentRules.commentGuard.autoRememberedBotUids || []);
      if (!cur.has(uid)) {
        cur.add(uid);
        const arr = Array.from(cur).slice(-1500);
        currentRules.commentGuard.autoRememberedBotUids = arr;
        await chrome.storage.local.set({ biliGuardRules: currentRules });
      }
    } else if (ev.data.type === 'STATS_UPDATE') {
      lastStats = {
        hiddenComments: ev.data.hiddenComments || [],
        hiddenDanmakuCount: ev.data.hiddenDanmakuCount || 0,
        hiddenDanmakuSample: ev.data.hiddenDanmakuSample || [],
      };
      renderBar();
    }
  });

  chrome.runtime.onMessage.addListener((msg, _sender, sendResponse) => {
    if (msg?.type === 'GET_PAGE_STATS') {
      sendResponse({
        comments: lastStats.hiddenComments.length,
        danmaku: lastStats.hiddenDanmakuCount,
      });
    }
  });

  chrome.storage.onChanged.addListener((changes, area) => {
    if (area === 'local' && changes.biliGuardRules?.newValue) {
      loadRules();
    }
  });

  loadRules();
  const observer = new MutationObserver(() => {
    if (lastStats.hiddenComments.length > 0 || lastStats.hiddenDanmakuCount > 0) {
      renderBar();
    }
  });
  observer.observe(document.documentElement, { childList: true, subtree: true });
})();
