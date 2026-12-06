// One consistent collapse control for content panels across the app.
(() => {
  const style = document.createElement('style');
  style.textContent = `
    .fold-heading{display:flex;align-items:center;justify-content:space-between;gap:10px}
    .fold-heading>.fold-toggle{margin-inline-start:auto;flex:none;border:1px solid var(--border,#dce2e8);border-radius:9px;background:var(--surface,#fff);color:var(--muted,#64748b);padding:5px 10px;cursor:pointer;font:inherit;font-size:12px;line-height:1.3}
    .fold-heading>.fold-toggle:focus-visible{outline:2px solid var(--blue,#2563eb);outline-offset:2px}
    .foldable-panel.is-collapsed>:not(.fold-heading){display:none!important}
    .foldable-panel.is-collapsed>.fold-heading{margin-bottom:0!important}
  `;
  document.head.appendChild(style);

  function init() {
    document.querySelectorAll('.section,.overview-panel,.dash-group,.pricing-card,.settings-section,.card,.hero-item').forEach((panel, index) => {
      if (panel.dataset.foldReady) return;
      panel.dataset.foldReady = '1';
      const heading = panel.firstElementChild;
      if (!heading || panel.hasAttribute('onclick') || heading.classList.contains('mv-toggle') || heading.hasAttribute('onclick') ||
          !heading.matches('.section-title,.overview-panel-head,.dash-group-title,.pricing-card-head,.settings-section-title,.card-label,.hero-label,h2,h3') &&
          !heading.querySelector('.section-title,h2,h3')) return;
      const title = (heading.querySelector('.section-title,h2,h3') || heading).textContent.trim();
      if (!title || panel.children.length < 2) return;
      const page = panel.closest('.page')?.id || panel.closest('.modal')?.id || 'household';
      const key = 'cf_panel_fold:' + location.pathname + ':' + page + ':' + title + ':' + index;
      const button = document.createElement('button');
      button.type = 'button';
      button.className = 'fold-toggle';
      heading.classList.add('fold-heading');
      panel.classList.add('foldable-panel');
      const setOpen = open => {
        panel.classList.toggle('is-collapsed', !open);
        button.setAttribute('aria-expanded', String(open));
        button.setAttribute('aria-label', (open ? 'צמצום ' : 'פתיחת ') + title);
        button.textContent = open ? 'צמצום −' : 'פתיחה +';
      };
      setOpen(localStorage.getItem(key) !== 'closed');
      button.addEventListener('click', event => {
        event.stopPropagation();
        const open = panel.classList.contains('is-collapsed');
        setOpen(open);
        localStorage.setItem(key, open ? 'open' : 'closed');
      });
      heading.appendChild(button);
    });
  }
  if (document.readyState === 'loading') document.addEventListener('DOMContentLoaded', init, {once:true});
  else init();
  new MutationObserver(() => init()).observe(document.body, {childList:true,subtree:true});
})();
