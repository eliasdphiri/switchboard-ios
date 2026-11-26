// Runs inside each WhatsApp line. Fits the desktop layout to a phone (chat list or open chat, one at a time),
// tells the app which chat is open, and reads the chat list for the deck. Nothing leaves the phone.
(() => {
  if (window.__sb) return;
  window.__sb = true;

  const post = message => window.webkit?.messageHandlers?.sb?.postMessage(message);
  const css = `
    html, body { overflow-x: hidden !important; max-width: 100vw !important; }
    [data-sb-up] { min-width: 0 !important; max-width: 100vw !important; width: 100% !important; }
    [data-sb-row] { display: flex !important; width: 100vw !important; max-width: 100vw !important; min-width: 0 !important; }
    [data-sb-row] * { min-width: 0 !important; }
    [data-sb-row] > * { flex: 0 0 auto !important; max-width: 100vw !important; }
    [data-sb-row] > [data-sb-rail] { min-width: 56px !important; }
    html[data-sb-mode="list"] [data-sb-side] { flex: 1 1 auto !important; width: auto !important; }
    html[data-sb-mode="list"] [data-sb-main], html[data-sb-mode="list"] [data-sb-extra] { display: none !important; }
    html[data-sb-mode="chat"] [data-sb-rail], html[data-sb-mode="chat"] [data-sb-side] { display: none !important; }
    html[data-sb-mode="chat"] [data-sb-main] { flex: 1 1 auto !important; width: 100vw !important; }
    html[data-sb-mode="chat"] [data-sb-extra]:not(:empty) { position: fixed !important; inset: 0 !important; width: 100vw !important; z-index: 1000 !important; }
  `;
  const style = document.createElement('style');
  style.textContent = css;
  const tags = ['sbRow', 'sbUp', 'sbRail', 'sbSide', 'sbMain', 'sbExtra'];
  let mode = '', title = '', hadMain = false, lastFeed = '';

  function chatTitle() {
    const head = document.querySelector('#main header');
    return (head?.querySelector('span[dir="auto"]')?.textContent || head?.querySelector('[title]')?.getAttribute('title') || '').trim();
  }

  function setMode(next) {
    const name = next === 'chat' ? chatTitle() : '';
    if (next === mode && name === title) return;
    mode = next;
    title = name;
    document.documentElement.dataset.sbMode = next;
    post({ chat: next === 'chat', title: name });
  }

  function viewport() {
    let m = document.querySelector('meta[name="viewport"]');
    if (!m) { m = document.createElement('meta'); m.name = 'viewport'; document.head.appendChild(m); }
    const want = 'width=device-width, initial-scale=1, maximum-scale=1, user-scalable=no';
    if (m.content !== want) m.content = want;
  }

  // Finds the row of panes holding #side (the chat list) and labels each pane.
  function label() {
    const side = document.getElementById('side');
    if (!side || document.querySelector('[data-sb-side]')?.contains(side)) return;
    document.querySelectorAll('[data-sb-row],[data-sb-up],[data-sb-rail],[data-sb-side],[data-sb-main],[data-sb-extra]')
      .forEach(e => tags.forEach(t => delete e.dataset[t]));
    // The row is the first parent with another tall pane beside the chat list (the icon rail or the chat).
    const box = e => e.getBoundingClientRect();
    const beside = (s, c) => { const b = box(s); return b.width > 40 && b.height > 100 && (b.left >= c.right - 1 || b.right <= c.left + 1); };
    let col = side;
    while (col.parentElement && col.parentElement !== document.body &&
           ![...col.parentElement.children].some(s => s !== col && beside(s, box(col)))) col = col.parentElement;
    const row = col.parentElement;
    if (!row || row === document.body) return;
    row.dataset.sbRow = '';
    for (let up = row.parentElement; up && up !== document.body; up = up.parentElement) up.dataset.sbUp = '';
    let seen = 0;
    for (const c of row.children) {
      if (c === col) { c.dataset.sbSide = ''; seen = 1; }
      else if (seen === 0) c.dataset.sbRail = '';
      else if (seen === 1) { c.dataset.sbMain = ''; seen = 2; }
      else c.dataset.sbExtra = '';
    }
  }

  function update() {
    if (!document.head) return;
    if (!style.isConnected) document.head.appendChild(style);
    viewport();
    label();
    const hasMain = !!document.getElementById('main');
    if (hasMain && (!hadMain || mode === 'chat')) setMode('chat');
    if (!hasMain) setMode('list');
    hadMain = hasMain;
  }

  // Chat list rows, newest first, as WhatsApp shows them.
  function rows() {
    const side = document.getElementById('pane-side') || document.getElementById('side');
    if (!side) return [];
    const items = side.querySelectorAll('[role="listitem"]');
    return [...(items.length ? items : side.querySelectorAll('[role="row"]'))];
  }
  const nameOf = row => (row.querySelector('span[title]')?.getAttribute('title') || '').trim();

  // Reads name, time, preview and unread count from each visible row. Only works while the list is on screen.
  function scan() {
    if (mode !== 'list') return;
    const feed = rows().slice(0, 30).map(row => {
      const lines = row.innerText.split('\n').map(s => s.trim()).filter(Boolean);
      const badge = row.querySelector('[aria-label*="unread" i]');
      const tail = lines[lines.length - 1] || '';
      return {
        name: nameOf(row) || lines[0] || '',
        time: lines[1] || '',
        preview: lines.slice(2).filter(l => !/^\d+$/.test(l)).join(' ').slice(0, 140),
        unread: badge ? (parseInt(badge.textContent, 10) || 1) : (lines.length > 3 && /^\d+$/.test(tail) ? Number(tail) : 0),
        out: !!row.querySelector('[data-icon*="check"], [data-icon*="-time"]')
      };
    }).filter(item => item.name);
    const key = JSON.stringify(feed);
    if (!feed.length || key === lastFeed) return;
    lastFeed = key;
    post({ feed });
  }

  let queued = false;
  new MutationObserver(() => {
    if (queued) return;
    queued = true;
    requestAnimationFrame(() => { queued = false; update(); });
  }).observe(document.documentElement, { childList: true, subtree: true });
  setInterval(scan, 4000);

  // Tapping a chat in the list opens it, even when WhatsApp reuses the open pane.
  document.addEventListener('click', e => {
    if (!e.target.closest?.('#side [role="listitem"], #side [role="row"]')) return;
    setTimeout(() => { if (document.getElementById('main')) setMode('chat'); }, 300);
  }, true);

  // Called by the app: open the chat with this name, if it is in the list.
  window.__sbOpen = name => {
    const row = rows().find(r => nameOf(r) === name);
    if (!row) return false;
    const target = row.querySelector('[tabindex]') || row.firstElementChild || row;
    for (const type of ['mousedown', 'mouseup', 'click']) {
      target.dispatchEvent(new MouseEvent(type, { bubbles: true, cancelable: true, view: window }));
    }
    setTimeout(() => { if (document.getElementById('main')) setMode('chat'); }, 400);
    return true;
  };

  // Called by the app's back button: back to the list, and close the chat in WhatsApp too.
  window.__sbBack = () => {
    setMode('list');
    const esc = { key: 'Escape', code: 'Escape', keyCode: 27, which: 27, bubbles: true, cancelable: true };
    (document.activeElement || document.body).dispatchEvent(new KeyboardEvent('keydown', esc));
  };

  update();
})();
