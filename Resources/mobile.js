// Fits WhatsApp Web's desktop layout to a phone: chat list or open chat, one at a time, full width.
// Layout only; it reads and sends nothing.
(() => {
  if (window.__sb) return;
  window.__sb = true;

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
  let mode = '';
  let hadMain = false;

  function setMode(next) {
    if (next === mode) return;
    mode = next;
    document.documentElement.dataset.sbMode = next;
    window.webkit?.messageHandlers?.sb?.postMessage({ chat: next === 'chat' });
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
    if (hasMain && !hadMain) setMode('chat');
    if (!hasMain) setMode('list');
    hadMain = hasMain;
  }

  let queued = false;
  new MutationObserver(() => {
    if (queued) return;
    queued = true;
    requestAnimationFrame(() => { queued = false; update(); });
  }).observe(document.documentElement, { childList: true, subtree: true });

  // Tapping a chat in the list opens it, even when WhatsApp reuses the open pane.
  document.addEventListener('click', e => {
    if (!e.target.closest?.('#side [role="listitem"], #side [role="row"]')) return;
    setTimeout(() => { if (document.getElementById('main')) setMode('chat'); }, 300);
  }, true);

  // Called by the app's back button: back to the list, and close the chat in WhatsApp too.
  window.__sbBack = () => {
    setMode('list');
    const esc = { key: 'Escape', code: 'Escape', keyCode: 27, which: 27, bubbles: true, cancelable: true };
    (document.activeElement || document.body).dispatchEvent(new KeyboardEvent('keydown', esc));
  };

  update();
})();
