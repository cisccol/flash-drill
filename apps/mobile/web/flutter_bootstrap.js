{{flutter_js}}
{{flutter_build_config}}

if ('serviceWorker' in navigator) {
  navigator.serviceWorker.register('pwa-worker.js').then(async () => {
    // Keep fallback fonts that began loading before the worker took control.
    const { active } = await navigator.serviceWorker.ready;
    const urls = performance.getEntriesByType('resource').map(({ name }) => name);
    active?.postMessage({ type: 'cache-fallback-fonts', urls });
  }).catch((error) => console.warn('Offline setup failed:', error));
}

_flutter.loader.load({
  config: { canvasKitBaseUrl: new URL('canvaskit/', document.baseURI).href },
});
