const TOGGLE_ITEMS = [
  { path: ['commentGuard', 'enabled'], label: '守护总开关' },
  { path: ['commentGuard', 'aiBot', 'enabled'], label: 'AI 评论机器人（DeepSeek 味）' },
  { path: ['commentGuard', 'spamBot', 'enabled'], label: '引流 / 水军 / 评论区带货' },
  { path: ['commentGuard', 'controversy', 'enabled'], label: '争议吵架楼（高回复低赞）' },
  { path: ['commentGuard', 'trollBait', 'enabled'], label: '串子 / 钓鱼 / 阴阳怪气评论' },
  { path: ['commentGuard', 'danmakuGuard', 'enabled'], label: '串子 / 引战弹幕' },
  { path: ['commentGuard', 'showHiddenCounter'], label: '顶部显示「已守护隐藏」复核条' },
];

function getPath(obj, path) {
  return path.reduce((acc, k) => (acc ? acc[k] : undefined), obj);
}
function setPath(obj, path, val) {
  let cur = obj;
  for (let i = 0; i < path.length - 1; i++) {
    cur[path[i]] = cur[path[i]] || {};
    cur = cur[path[i]];
  }
  cur[path[path.length - 1]] = val;
}

async function load() {
  const defaults = await fetch(chrome.runtime.getURL('rules/default-rules.json')).then((r) => r.json());
  const { biliGuardRules } = await chrome.storage.local.get(['biliGuardRules']);
  const rules = biliGuardRules || defaults;

  const container = document.getElementById('toggles');
  container.innerHTML = '';
  for (const item of TOGGLE_ITEMS) {
    const row = document.createElement('label');
    row.className = 'row';
    const span = document.createElement('span');
    span.textContent = item.label;
    const cb = document.createElement('input');
    cb.type = 'checkbox';
    cb.checked = !!getPath(rules, item.path);
    cb.addEventListener('change', async () => {
      setPath(rules, item.path, cb.checked);
      await chrome.storage.local.set({ biliGuardRules: rules });
    });
    row.append(span, cb);
    container.appendChild(row);
  }

  document.getElementById('open-options').addEventListener('click', () => {
    chrome.runtime.openOptionsPage();
  });

  const [tab] = await chrome.tabs.query({ active: true, currentWindow: true });
  if (tab?.id) {
    chrome.tabs.sendMessage(tab.id, { type: 'GET_PAGE_STATS' }, (res) => {
      if (chrome.runtime.lastError || !res) return;
      document.getElementById('stat-comments').textContent = String(res.comments || 0);
      document.getElementById('stat-danmaku').textContent = String(res.danmaku || 0);
    });
  }
}

load();
