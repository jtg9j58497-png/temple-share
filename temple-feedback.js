/* Temple Name Share: confirmed action feedback. No account or network access. */
(function () {
  'use strict';
  const active = new Map();
  let globalNotice;
  function clear(node, removeText = true) {
    if (!node) return;
    active.delete(node);
    delete node.dataset.templeFeedback;
    delete node.dataset.feedbackCompact;
    if (removeText) node.textContent = '';
    if (node === globalNotice) node.hidden = true;
  }
  function clearAll() { for (const node of [...active.keys()]) clear(node); }
  function show(node, message, kind = 'info', options = {}) {
    if (!node) return;
    clear(node, false);
    if (!message || kind === 'info') { node.textContent = message || ''; return; }
    if (!['success', 'warning', 'error'].includes(kind)) throw new Error('Unknown feedback type');
    node.dataset.templeFeedback = kind;
    if (options.compact) node.dataset.feedbackCompact = 'true';
    if (!node.hasAttribute('role')) node.setAttribute('role', 'status');
    node.hidden = false;
    node.textContent = message;
    if (options.dismiss) {
      const dismiss = document.createElement('button');
      dismiss.type = 'button'; dismiss.className = 'secondary';
      dismiss.textContent = 'Dismiss';
      dismiss.addEventListener('click', () => { clear(node); options.dismiss(); });
      node.append(dismiss);
    }
    active.set(node, node.textContent);
    if (options.scroll !== false && !options.compact) requestAnimationFrame(() => {
      if (!active.has(node) || !node.isConnected || !node.getClientRects().length) return;
      const rect = node.getBoundingClientRect();
      const header = document.querySelector('header');
      const top = header && getComputedStyle(header).position === 'sticky' ? header.getBoundingClientRect().bottom : 0;
      if (rect.top < top + 12 || rect.bottom > window.innerHeight - 12) {
        node.style.scrollMarginTop = Math.max(16, top + 16) + 'px';
        node.scrollIntoView({block:'nearest',behavior:matchMedia('(prefers-reduced-motion: reduce)').matches?'instant':'smooth'});
      }
    });
  }
  function announce(message, kind, options) {
    if (!globalNotice || !globalNotice.isConnected) {
      globalNotice = document.createElement('p');
      globalNotice.id = 'temple-action-feedback';
      globalNotice.setAttribute('role', 'status');
      (document.querySelector('main') || document.body).prepend(globalNotice);
    }
    show(globalNotice, message, kind, options);
  }
  // Preserve legacy status updates: remove a stale presentation as soon as
  // another handler changes the underlying status text or removes the node.
  function reconcile() {
    for (const [node, message] of active) {
      if (!node.isConnected || node.textContent !== message) clear(node, false);
    }
  }
  new MutationObserver(reconcile).observe(document.documentElement, {childList:true,subtree:true,characterData:true});
  document.addEventListener('click', event => {
    const button = event.target.closest?.('button, [role="button"], input[type="submit"]');
    if (button && !button.disabled && !button.closest('[data-temple-feedback]')) clearAll();
  }, true);
  document.addEventListener('submit', clearAll, true);
  window.TempleFeedback = {show, announce, clear, clearAll};
})();
