// Enforces pitch-black dark theme across legal documentation pages.
(() => {
  const themeMeta = document.querySelector('meta[name="color-scheme"]');
  if (themeMeta) themeMeta.content = 'dark';
  try {
    localStorage.removeItem('color-scheme');
  } catch {}
})();
