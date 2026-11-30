// Guarda el aviso de instalación de Chrome/Android antes de que cargue la app (puede llegar
// antes que Angular). La app lo usa para el botón "Instalar Commit".
window.addEventListener('beforeinstallprompt', function (e) {
  e.preventDefault();
  window.__commitInstallPrompt = e;
  window.dispatchEvent(new Event('commit-install-available'));
});
