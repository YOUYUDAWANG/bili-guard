let defaults = null;
let rules = null;

function linesToArray(text) {
  return String(text || '')
    .split(/\r?\n/)
    .map((s) => s.trim())
    .filter(Boolean);
}

function render() {
  const cg = rules.commentGuard;
  document.getElementById('ai-threshold').value = cg.aiBot.scoreThreshold ?? 58;
  document.getElementById('controversy-min-replies').value = cg.controversy.minRepliesForRatio ?? 10;
  document.getElementById('controversy-ratio').value = cg.controversy.replyToLikeRatio ?? 0.45;
  document.getElementById('custom-keywords').value = (cg.customKeywords || []).join('\n');
  document.getElementById('custom-regexes').value = (cg.customRegexes || []).join('\n');
  document.getElementById('blocked-uids').value = (cg.blockedUids || []).join('\n');

  const wrap = document.getElementById('topic-packs');
  wrap.innerHTML = '';
  for (const [key, pack] of Object.entries(cg.topicPacks || {})) {
    const row = document.createElement('label');
    row.className = 'row';
    const span = document.createElement('span');
    span.textContent = pack.label || key;
    const cb = document.createElement('input');
    cb.type = 'checkbox';
    cb.checked = !!pack.enabled;
    cb.addEventListener('change', () => {
      pack.enabled = cb.checked;
    });
    row.append(span, cb);
    wrap.appendChild(row);
  }
}

async function init() {
  defaults = await fetch(chrome.runtime.getURL('rules/default-rules.json')).then((r) => r.json());
  const stored = await chrome.storage.local.get(['biliGuardRules']);
  rules = stored.biliGuardRules || structuredClone(defaults);
  render();

  document.getElementById('save').addEventListener('click', async () => {
    const cg = rules.commentGuard;
    cg.aiBot.scoreThreshold = Number(document.getElementById('ai-threshold').value) || 58;
    cg.controversy.minRepliesForRatio = Number(document.getElementById('controversy-min-replies').value) || 10;
    cg.controversy.replyToLikeRatio = Number(document.getElementById('controversy-ratio').value) || 0.45;
    cg.customKeywords = linesToArray(document.getElementById('custom-keywords').value);
    cg.customRegexes = linesToArray(document.getElementById('custom-regexes').value);
    cg.blockedUids = linesToArray(document.getElementById('blocked-uids').value);
    await chrome.storage.local.set({ biliGuardRules: rules });
    document.getElementById('status').textContent = '已保存（刷新 B 站页面即可生效）';
  });

  document.getElementById('reset').addEventListener('click', async () => {
    rules = structuredClone(defaults);
    await chrome.storage.local.set({ biliGuardRules: rules });
    render();
    document.getElementById('status').textContent = '已恢复默认规则';
  });
}

init();
