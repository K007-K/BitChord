// Syncs the color-scheme override toggle with localStorage across tabs and visits.
(() => {
  const themeMeta = document.querySelector('meta[name="color-scheme"]');
  const themeBtn = document.getElementById('theme-toggle');
  if (!themeMeta || !themeBtn) return;

  const osDarkQuery = matchMedia('(prefers-color-scheme: dark)');

  function applyThemeFromStorage() {
    try {
      const stored = localStorage.getItem('color-scheme');
      themeMeta.content = stored === 'light' || stored === 'dark' ? stored : 'light dark';
    } catch {
      themeMeta.content = 'light dark';
    }
  }

  themeBtn.addEventListener('click', () => {
    let stored = null;
    try {
      stored = localStorage.getItem('color-scheme');
    } catch {}
    const systemScheme = osDarkQuery.matches ? 'dark' : 'light';
    const currentRendered = stored === 'light' || stored === 'dark' ? stored : systemScheme;
    const target = currentRendered === 'dark' ? 'light' : 'dark';

    try {
      if (target === systemScheme) {
        localStorage.removeItem('color-scheme');
        themeMeta.content = 'light dark';
      } else {
        localStorage.setItem('color-scheme', target);
        themeMeta.content = target;
      }
    } catch {
      themeMeta.content = target;
    }
  });

  window.addEventListener('storage', (e) => {
    if (e.key === 'color-scheme') applyThemeFromStorage();
  });
})();
