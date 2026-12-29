{{flutter_js}}
{{flutter_build_config}}
const config = {
  hostElement: document.getElementById('host'),
  canvasKitBaseUrl: 'canvaskit/',
  fontFallbackBaseUrl: new URL('assets/fonts/fallback/', document.baseURI).href,
};
_flutter.loader.load({
  config,
  onEntrypointLoaded: async (initializer) => {
    try {
      const runner = await initializer.initializeEngine(config);
      await runner.runApp();
    } catch (error) {
      console.error(error);
      window.convertHost.failed();
    }
  },
}).catch(window.convertHost.failed);
