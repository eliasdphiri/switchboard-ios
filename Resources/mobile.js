// Runs inside each WhatsApp line. Fits the desktop layout to a phone (chat list or open chat, one at a time),
// tells the app which chat is open, and reads the chat list for the deck. Nothing leaves the phone.
(() => {
  if (window.__sb) return;
  window.__sb = true;

  const post = message => window.webkit?.messageHandlers?.sb?.postMessage(message);
  const root = document.documentElement;
  const css = `
    html[data-sb-linked], html[data-sb-linked] body { overflow-x: hidden !important; max-width: 100vw !important; height: 100% !important; min-height: 0 !important; }
    [data-sb-up] { min-width: 0 !important; max-width: 100vw !important; width: 100% !important; min-height: 0 !important; }
    [data-sb-row] { display: flex !important; width: 100vw !important; max-width: 100vw !important; min-width: 0 !important; min-height: 0 !important; }
    [data-sb-low] { min-height: 0 !important; }
    [data-sb-narrow] { width: 100vw !important; min-width: 0 !important; max-width: 100vw !important; box-sizing: border-box !important; }
    html[data-sb-cloak] #main .message-in:not([data-sb-seen]), html[data-sb-cloak] #main .message-out:not([data-sb-seen]) { filter: blur(9px) !important; }
    html[data-sb-mode="chat"] #main header, [data-sb-extra][data-sb-open] header { padding-left: 46px !important; }
    [data-sb-row] > * { flex: 0 0 auto !important; min-width: 0 !important; max-width: 100vw !important; }
    [data-sb-row] > [data-sb-rail] { min-width: 56px !important; }
    [data-sb-fit] { min-width: 0 !important; }
    html[data-sb-mode="list"] [data-sb-side] { flex: 1 1 auto !important; width: auto !important; }
    html[data-sb-mode="list"] [data-sb-main], html[data-sb-mode="list"] [data-sb-extra] { display: none !important; }
    html[data-sb-mode="chat"] [data-sb-rail], html[data-sb-mode="chat"] [data-sb-side] { display: none !important; }
    html[data-sb-mode="chat"] [data-sb-main] { flex: 1 1 auto !important; width: 100vw !important; }
    html[data-sb-mode="chat"] [data-sb-extra]:not([data-sb-open]) { display: none !important; }
    html[data-sb-mode="chat"] [data-sb-extra][data-sb-open] { position: fixed !important; inset: 0 !important; width: 100vw !important; z-index: 1000 !important; }
    [role="dialog"], [data-animate-modal-popup], [data-animate-modal-body] { max-width: 100vw !important; }
    #main .message-in, #main .message-out, #side [role="listitem"], #side [role="row"] { -webkit-touch-callout: none !important; -webkit-user-select: none !important; user-select: none !important; }
  `;
  const style = document.createElement('style');
  style.textContent = css;
  const flag = (e, name, on) => { if (on !== (name in e.dataset)) on ? e.dataset[name] = '' : delete e.dataset[name]; };
  const count = e => e.querySelectorAll('*').length;
  let mode = '', title = '', hadMain = false, linked = null, fitted = null, pairWidth = 0, lastCode = '', lastFeed = '', lastSeen = '', webVersion = '';

  function chatTitle() {
    const head = document.querySelector('#main header');
    return (head?.querySelector('span[dir="auto"]')?.textContent || head?.querySelector('[title]')?.getAttribute('title') || '').trim();
  }

  function setMode(next) {
    const name = next === 'chat' ? chatTitle() : '';
    if (next === mode && name === title) return;
    mode = next;
    title = name;
    root.dataset.sbMode = next;
    const head = next === 'chat' && document.querySelector('#main header');
    post({ chat: next === 'chat', title: name, bar: head ? getComputedStyle(head).backgroundColor : '' });
  }

  // Linked: lock the page to the phone's width. Pairing page: leave zoom free, and tell the app how wide the page runs so it can scale it to fit.
  function viewport(side) {
    let m = document.querySelector('meta[name="viewport"]');
    if (!m) { m = document.createElement('meta'); m.name = 'viewport'; document.head.appendChild(m); }
    const want = side ? 'width=device-width, initial-scale=1, maximum-scale=1, user-scalable=no' : 'width=device-width, initial-scale=1';
    if (m.content !== want) m.content = want;
    if (!side && linked === false && root.scrollWidth > innerWidth + 8 && root.scrollWidth > pairWidth) post({ wide: pairWidth = root.scrollWidth });
  }

  // Pairing page: hands the pairing code picture to the app, which shows it full size. Runs again whenever WhatsApp renews the code.
  function pairingCode() {
    if (linked !== false) return;
    const code = [...document.querySelectorAll('canvas')].find(c => c.width >= 100 && c.width === c.height);
    const ctx = code?.getContext('2d');
    if (!ctx) return;
    const px = ctx.getImageData(0, 0, code.width, code.height).data;
    let dark = 0;
    for (let i = 0; i < px.length; i += 16) if (px[i + 3] > 128 && px[i] < 128) dark++;
    if (dark < px.length / 16 / 10) return;   // not drawn yet
    const qr = code.toDataURL('image/png');
    if (qr !== lastCode) post({ qr: lastCode = qr });
  }
  setInterval(pairingCode, 1500);

  // WhatsApp offers its App Store app first on a phone. Skip that page once and go on to the pairing code.
  function skipDownloadPage() {
    const go = [...document.querySelectorAll('a, button, [role="button"]')].find(e => /whatsapp web/i.test(e.textContent) && e.textContent.length < 60);
    if (go && !('sbDone' in go.dataset)) {
      go.dataset.sbDone = '';
      let tries = 0;
      try { tries = Number(sessionStorage.sbSkip || 0); sessionStorage.sbSkip = tries + 1; } catch {}
      if (tries < 2) go.click();
    }
    return !!go;
  }

  // Lifts large fixed minimum widths and heights on the wrappers just inside a pane, and nowhere else.
  function fit(pane, depth = 0) {
    for (const c of pane.children) {
      const s = getComputedStyle(c);
      if (parseFloat(s.minWidth) > 200) c.dataset.sbFit = '';
      if (parseFloat(s.minHeight) > 300) c.dataset.sbLow = '';
      if (depth < 3 && c.children.length < 12) fit(c, depth + 1);
    }
  }

  // Finds the row of panes holding #side (the chat list) and labels each pane: icon rail, chat list, open chat, drawers.
  function label(side) {
    let row = document.querySelector('[data-sb-row]');
    if (!row || !row.contains(side)) {
      document.querySelectorAll('[data-sb-row],[data-sb-up]').forEach(e => { delete e.dataset.sbRow; delete e.dataset.sbUp; });
      // The row is the first parent with another tall pane beside the chat list (the icon rail or the chat).
      const box = e => e.getBoundingClientRect();
      const beside = (s, c) => { const b = box(s); return b.width > 40 && b.height > 100 && (b.left >= c.right - 1 || b.right <= c.left + 1); };
      let col = side;
      while (col.parentElement && col.parentElement !== document.body &&
             ![...col.parentElement.children].some(s => s !== col && beside(s, box(col)))) col = col.parentElement;
      row = col.parentElement;
      if (!row || row === document.body) return;
      row.dataset.sbRow = '';
      for (let up = row.parentElement; up && up !== document.body; up = up.parentElement) up.dataset.sbUp = '';
      fitted = null;
    }
    const main = document.getElementById('main');
    let before = true;
    for (const c of row.children) {
      const isSide = c.contains(side), isMain = !!main && c.contains(main);
      const isRail = before && !isSide;
      if (isSide) before = false;
      flag(c, 'sbSide', isSide);
      flag(c, 'sbMain', isMain);
      flag(c, 'sbRail', isRail);
      flag(c, 'sbExtra', !isSide && !isMain && !isRail);
      // A drawer (contact info, search) counts as open only once WhatsApp has put real content in it.
      flag(c, 'sbOpen', !isSide && !isMain && !isRail && count(c) > 8);
      if (isSide && fitted === null) fit(c);
      if (isMain && fitted !== main) fit(c);
    }
    fitted = main || false;
  }

  // Keeps WhatsApp's floating layers on the screen: pickers, menus and dialogs it places for a wide desktop window.
  // A layer partly off the left or right edge is narrowed to the screen if it is too wide, then moved back in.
  // Content that a container clips on purpose (a sideways strip) is left alone unless it floats above the page.
  function fitLayers(first) {
    const row = document.querySelector('[data-sb-row]');
    if (!row) return;
    const roots = [];
    for (let up = row; up.parentElement && up !== document.body; up = up.parentElement) roots.push(...[...up.parentElement.children].filter(s => s !== up));
    for (const pane of row.querySelectorAll(':scope > [data-sb-main], :scope > [data-sb-side]')) roots.push(...pane.children);
    let seen = 0, moved = false;
    const visit = (e, depth, clipped) => {
      if (++seen > 600 || depth > 10 || e.localName === 'script' || e.localName === 'style') return;
      const s = getComputedStyle(e);
      if (s.display === 'none') return;
      let r = e.getBoundingClientRect();
      const was = e.__sbShift || 0, floats = s.position === 'absolute' || s.position === 'fixed';
      const partlyOn = r.width > 40 && r.height > 40 && r.right > 40 && r.left < innerWidth - 40 && s.visibility !== 'hidden';
      if (partlyOn && (!clipped || floats) && ('sbNarrow' in e.dataset || was || r.left < -1 || r.right > innerWidth + 1)) {
        if (r.width > innerWidth + 1) { e.dataset.sbNarrow = ''; r = e.getBoundingClientRect(); }
        const left = r.left - was, right = r.right - was;
        const shift = Math.round(left < 0 ? -left : right > innerWidth ? Math.max(innerWidth - right, -left) : 0);
        if (shift !== was) e.style.setProperty('translate', shift ? shift + 'px 0' : '');
        e.__sbShift = shift;
        if (shift || 'sbNarrow' in e.dataset) moved = true;
        clipped = false;   // what sits inside a layer I resized may need the same help
      } else if (s.overflowX !== 'visible') clipped = true;
      if (e.childElementCount <= 24) for (const c of e.children) visit(c, depth + 1, clipped);
    };
    for (const e of roots) visit(e, 0, false);
    // Layers slide and fade in. Look again once they have settled.
    if (first && moved) for (const wait of [400, 1200]) setTimeout(fitLayers, wait);
  }

  function update() {
    if (!document.head) return;
    if (!style.isConnected) document.head.appendChild(style);
    const side = document.getElementById('side');
    const state = side ? true : (skipDownloadPage() || document.querySelector('canvas, a[href], button, [role="button"]')) ? false : null;
    if (state !== null && state !== linked) { linked = state; post({ linked }); }
    flag(root, 'sbLinked', !!side);
    if (side) pairWidth = 0;
    viewport(side);
    if (!side) return;
    const version = String(window.Debug?.VERSION || '');
    if (version && version !== webVersion) post({ version: webVersion = version });
    label(side);
    const hasMain = !!document.getElementById('main');
    if (hasMain && (!hadMain || mode === 'chat')) setMode('chat');
    if (!hasMain) setMode('list');
    hadMain = hasMain;
    fitLayers(true);
  }

  // Chat list rows, newest first, as WhatsApp shows them.
  function rows() {
    const side = document.getElementById('pane-side') || document.getElementById('side');
    if (!side) return [];
    const items = side.querySelectorAll('[role="listitem"]');
    return [...(items.length ? items : side.querySelectorAll('[role="row"]'))];
  }
  const nameOf = row => (row.querySelector('span[title]')?.getAttribute('title') || '').trim();

  // True when the row's last message is mine: WhatsApp puts a tick or clock mark in front of it.
  const mark = /check|tick|done|deliver|\bsent\b|\bread\b|pending|clock|-time\b/;
  const sent = row => [...row.querySelectorAll('[data-icon], svg title, [aria-label]')].some(e => {
    const label = e.getAttribute('aria-label') || '';
    return mark.test((e.getAttribute('data-icon') || (e.localName === 'title' ? e.textContent : label.length < 15 ? label : '')).toLowerCase());
  });

  // Turns the list's time text ("14:02", "Yesterday", "Monday", "18/11/2026") into times.
  // Day-first or month-first is settled across the whole list: no month 13, nothing in the future, newest on top.
  function stamps(texts) {
    const lang = root.lang || navigator.language || 'en', now = new Date();
    const noon = back => new Date(now.getFullYear(), now.getMonth(), now.getDate() - back, 12).getTime();
    const words = {};
    let dayFirst = true;
    try {
      words[new Intl.RelativeTimeFormat(lang, { numeric: 'auto' }).format(-1, 'day').toLowerCase()] = 1;
      for (let i = 1; i <= 7; i++) words[new Intl.DateTimeFormat(lang, { weekday: 'long' }).format(noon(i)).toLowerCase()] = i;
      const parts = new Intl.DateTimeFormat(lang).formatToParts(now).map(p => p.type);
      dayFirst = parts.indexOf('day') < parts.indexOf('month');
    } catch {}
    const date = ([a, b, y], first) => {
      if (a > 31) return new Date(a, b - 1, y, 12).getTime();
      const [d, m] = first ? [a, b] : [b, a];
      return m > 12 ? NaN : new Date(y < 100 ? y + 2000 : y, m - 1, d, 12).getTime();
    };
    const clean = texts.map(t => t.toLowerCase().replace(/[^a-z0-9À-￿:\/.\- ]/g, '').replace(/[‎‏‪-‮]/g, '').trim());
    const nums = clean.map(t => (t.match(/\d+/g) || []).map(Number));
    const dated = nums.filter((n, i) => n.length === 3 && !clean[i].includes(':'));
    const faults = first => {
      let last = Infinity, n = 0;
      for (const x of dated) { const t = date(x, first); if (!(t <= now.getTime() + 864e5)) n += 10; else { if (t > last) n++; last = t; } }
      return n;
    };
    if (faults(true) !== faults(false)) dayFirst = faults(true) < faults(false);
    return clean.map((t, i) => {
      const n = nums[i];
      if (t.includes(':') && n.length >= 2) {
        // Letters only, so "2:15 p.m." and "2:15 p. m." read the same as "2:15 pm".
        const half = t.replace(/[^a-z]/g, '');
        const h = n[0] % 12 + (half.includes('pm') ? 12 : half.includes('am') ? 0 : n[0] >= 12 ? 12 : 0);
        const at = new Date(now.getFullYear(), now.getMonth(), now.getDate(), h, n[1]).getTime();
        return at > now.getTime() + 12e4 ? at - 864e5 : at;
      }
      if (words[t]) return noon(words[t]);
      return n.length === 3 ? date(n, dayFirst) || 0 : 0;
    });
  }

  // List on screen: reads name, time, preview, unread count and whose turn it is from each row.
  // Chat on screen: reads whether the last message in it is mine.
  function scan() {
    if (mode === 'chat') {
      const all = document.querySelectorAll('#main .message-in, #main .message-out');
      const out = all.length ? all[all.length - 1].classList.contains('message-out') : null;
      const key = title + '|' + out;
      if (out !== null && title && key !== lastSeen) { lastSeen = key; post({ last: { name: title, out } }); }
      return;
    }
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
        out: sent(row)
      };
    }).filter(item => item.name);
    stamps(feed.map(f => f.time)).forEach((s, i) => { feed[i].stamp = s; });
    const key = JSON.stringify(feed);
    if (!feed.length || key === lastFeed) return;
    lastFeed = key;
    // ticks: at least one row carries a sent mark, so "no mark" can be trusted to mean the other side spoke last.
    post({ feed, ticks: feed.some(f => f.out) });
  }

  // A timer, not an animation frame: frames stop while the page is off screen, and a missed update could leave a closed drawer in the way.
  let queued = false;
  new MutationObserver(() => {
    if (queued) return;
    queued = true;
    setTimeout(() => { queued = false; update(); }, 50);
  }).observe(root, { childList: true, subtree: true });
  setInterval(() => { update(); scan(); }, 4000);

  document.addEventListener('click', e => {
    // Cloak on: tapping a blurred message shows it for eight seconds.
    const hidden = 'sbCloak' in root.dataset && e.target.closest?.('#main .message-in, #main .message-out');
    if (hidden && !('sbSeen' in hidden.dataset)) { hidden.dataset.sbSeen = ''; setTimeout(() => delete hidden.dataset.sbSeen, 8000); }
    // Tapping a chat in the list opens it, even when WhatsApp reuses the open pane.
    if (e.target.closest?.('#side [role="listitem"], #side [role="row"]')) {
      setTimeout(() => { if (document.getElementById('main')) setMode('chat'); }, 300);
    }
    // Tapping the bar around the message box puts the cursor in the box, so the keyboard comes up.
    const bar = e.target.closest?.('#main footer');
    if (bar && !e.target.closest('button, [role="button"], [contenteditable="true"], input')) bar.querySelector('[contenteditable="true"]')?.focus();
  }, true);

  // Holding a message or a chat opens WhatsApp's own menu for it (reply, react, forward, archive and the rest),
  // the menu a right-click opens on a computer. The finger must stay still; lifting it does not close the menu again.
  let hold = 0, held = false, from = null;
  document.addEventListener('touchstart', e => {
    clearTimeout(hold);
    held = false;
    const target = e.touches.length === 1 && e.target.closest?.('#main .message-in, #main .message-out, #side [role="listitem"], #side [role="row"]') ? e.target : null;
    if (!target) return;
    const { clientX, clientY } = from = e.touches[0];
    hold = setTimeout(() => {
      held = true;
      target.dispatchEvent(new MouseEvent('contextmenu', { bubbles: true, cancelable: true, view: window, button: 2, buttons: 2, clientX, clientY }));
    }, 480);
  }, { capture: true, passive: true });
  document.addEventListener('touchmove', e => {
    const t = e.touches[0];
    if (from && t && Math.hypot(t.clientX - from.clientX, t.clientY - from.clientY) > 10) clearTimeout(hold);
  }, { capture: true, passive: true });
  for (const type of ['touchend', 'touchcancel']) document.addEventListener(type, e => {
    clearTimeout(hold);
    if (held && e.cancelable) e.preventDefault();
    held = false;
  }, { capture: true, passive: false });

  // Keyboard up or down: the page should fit the room that is left. If it still runs long, keep the message box in view.
  function settle() {
    if (linked !== true) return;
    const bar = document.querySelector('#main footer');
    if (root.scrollHeight > innerHeight + 4 && bar?.contains(document.activeElement)) bar.scrollIntoView({ block: 'end' });
    else if (scrollY && root.scrollHeight <= innerHeight + 4) scrollTo(0, 0);
  }
  addEventListener('resize', () => setTimeout(settle, 350));
  document.addEventListener('focusin', () => setTimeout(settle, 350));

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

  // Called by the app's back button: closes an open drawer first, otherwise goes back to the list and closes the chat in WhatsApp too.
  window.__sbBack = () => {
    if (!document.querySelector('[data-sb-open]')) setMode('list');
    const esc = { key: 'Escape', code: 'Escape', keyCode: 27, which: 27, bubbles: true, cancelable: true };
    (document.activeElement || document.body).dispatchEvent(new KeyboardEvent('keydown', esc));
  };

  // Called by Translate when nothing is selected: the last message received in the open chat.
  window.__sbLastIn = () => {
    const all = document.querySelectorAll('#main .message-in .selectable-text');
    return (all[all.length - 1]?.innerText || '').trim();
  };

  // Called by the app's tools. Cloak blurs the messages in a chat until tapped.
  window.__sbCloak = on => flag(root, 'sbCloak', !!on);
  const draftBox = () => document.querySelector('#main footer [contenteditable="true"]');
  window.__sbDraft = () => (draftBox()?.innerText || '').trim();
  window.__sbSetDraft = text => {
    const box = draftBox();
    if (!box) return false;
    box.focus();
    document.execCommand('selectAll');
    return document.execCommand('insertText', false, text);
  };
  // Wraps the selected part of the draft, or all of it, in WhatsApp's marks: * bold, _ italic, ~ strike, ` plain type.
  window.__sbWrap = mark => {
    const box = draftBox();
    if (!box) return false;
    box.focus();
    if (!String(getSelection())) document.execCommand('selectAll');
    const text = String(getSelection());
    return !!text && document.execCommand('insertText', false, mark + text + mark);
  };
  // The messages loaded in the open chat, as plain lines with WhatsApp's own time and name in front.
  window.__sbTranscript = () => [...document.querySelectorAll('#main .message-in, #main .message-out')].map(m => {
    const text = (m.querySelector('.selectable-text')?.innerText || '').trim();
    const head = m.querySelector('[data-pre-plain-text]')?.getAttribute('data-pre-plain-text') || (m.classList.contains('message-out') ? 'Me: ' : title + ': ');
    return text ? head + text : '';
  }).filter(Boolean).join('\n');

  // Called by the screen report: layout facts for fixing screen problems. Sizes, tags and icon names only, no names or message text.
  window.__sbReport = () => {
    const box = e => {
      const r = e.getBoundingClientRect(), s = getComputedStyle(e);
      return [e.localName + (e.id ? '#' + e.id : ''), Object.keys(e.dataset).filter(k => k.startsWith('sb')).join('+'), e.getAttribute('role') || '',
        [r.x, r.y, r.width, r.height].map(Math.round).join(' '), s.display, s.position, s.flex, s.minWidth + '/' + s.minHeight, s.webkitUserSelect || s.userSelect, s.pointerEvents, e.childElementCount].join('|');
    };
    const icons = where => [...new Set([...document.querySelectorAll(where + ' [data-icon], ' + where + ' svg title')]
      .map(e => (e.getAttribute('data-icon') || e.textContent).slice(0, 30)))].slice(0, 40);
    const paneRow = document.querySelector('[data-sb-row]'), first = rows()[0];
    const edit = document.querySelector('#main footer [contenteditable="true"]');
    const chain = [];
    for (let e = edit; e && e.id !== 'main' && chain.length < 9; e = e.parentElement) chain.push(box(e));
    const r = edit?.getBoundingClientRect();
    return JSON.stringify({
      build: 8, mode, linked, web: webVersion, lang: [root.lang, navigator.language], platform: navigator.platform, touch: navigator.maxTouchPoints,
      view: [innerWidth, innerHeight, screen.width, root.scrollWidth, root.scrollHeight, Math.round(scrollY), devicePixelRatio],
      above: [...document.querySelectorAll('[data-sb-up]')].map(box),
      viewport: document.querySelector('meta[name="viewport"]')?.content, focus: document.activeElement?.localName,
      panes: paneRow ? [...paneRow.children].map(box) : [], rows: rows().length,
      firstRow: first ? [...first.querySelectorAll('*')].slice(0, 14).map(box) : [],
      listIcons: icons('#side'), boxIcons: icons('#main footer'), messageBox: chain,
      moved: [...document.querySelectorAll('[data-sb-narrow], [style*="translate"]')].slice(0, 12).map(box),
      onTopOfBox: r ? document.elementsFromPoint(r.x + r.width / 2, r.y + r.height / 2).slice(0, 5).map(box) : []
    });
  };

  update();
})();
