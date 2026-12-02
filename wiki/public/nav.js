(() => {
  const reducedMotion = window.matchMedia('(prefers-reduced-motion: reduce)');
  document.querySelectorAll('model-viewer[auto-rotate]').forEach((mv) => {
    mv.dataset.autoRotate = 'true';
  });
  const syncModelViewerMotion = () => {
    document.querySelectorAll('model-viewer').forEach((mv) => {
      if (reducedMotion.matches) {
        mv.removeAttribute('auto-rotate');
      } else if (mv.dataset.autoRotate === 'true') {
        mv.setAttribute('auto-rotate', '');
      }
    });
  };
  syncModelViewerMotion();
  reducedMotion.addEventListener('change', syncModelViewerMotion);

  const body = document.body;
  const toggle = document.querySelector('.nav-toggle');
  const closeBtn = document.querySelector('.nav-close');
  const backdrop = document.querySelector('.nav-backdrop');
  const sidebar = document.getElementById('wiki-nav');
  const topbar = document.querySelector('.topbar');
  const main = document.querySelector('main');
  if (!toggle || !sidebar) return;

  const mobileQuery = window.matchMedia('(max-width: 899px)');

  const setOpen = (open, { restoreFocus = true } = {}) => {
    const isMobile = mobileQuery.matches;
    const activeOpen = open && isMobile;
    const wasOpen = body.classList.contains('nav-open');

    body.classList.toggle('nav-open', activeOpen);
    toggle.setAttribute('aria-expanded', activeOpen ? 'true' : 'false');
    toggle.textContent = activeOpen ? 'Close' : 'Menu';

    if (activeOpen) {
      sidebar.inert = false;
      sidebar.setAttribute('role', 'dialog');
      sidebar.setAttribute('aria-modal', 'true');
      if (main) main.inert = true;
      if (topbar) topbar.inert = true;
      const focusTarget = closeBtn || sidebar.querySelector('a, button') || sidebar;
      if (focusTarget === sidebar && !sidebar.hasAttribute('tabindex')) {
        sidebar.setAttribute('tabindex', '-1');
      }
      focusTarget.focus();
    } else {
      sidebar.removeAttribute('role');
      sidebar.removeAttribute('aria-modal');
      sidebar.inert = isMobile;
      if (main) main.inert = false;
      if (topbar) topbar.inert = false;
      if (wasOpen && restoreFocus && isMobile) {
        toggle.focus();
      }
    }
  };

  setOpen(false, { restoreFocus: false });

  toggle.addEventListener('click', () => setOpen(!body.classList.contains('nav-open')));
  closeBtn?.addEventListener('click', () => setOpen(false));
  backdrop?.addEventListener('click', () => setOpen(false));
  sidebar.querySelectorAll('.nav a').forEach((a) => {
    a.addEventListener('click', () => {
      if (mobileQuery.matches) setOpen(false, { restoreFocus: false });
    });
  });
  document.addEventListener('keydown', (e) => {
    if (e.key === 'Escape' && body.classList.contains('nav-open')) {
      setOpen(false);
    }
  });
  mobileQuery.addEventListener('change', () => setOpen(false, { restoreFocus: false }));
})();
