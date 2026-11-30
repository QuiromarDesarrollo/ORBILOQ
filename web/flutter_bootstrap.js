{{flutter_js}}
{{flutter_build_config}}

(function () {
  // Los recursos de esta misma compilacion ya se distribuyen con la app.
  // Evita depender de un CDN externo para poder dibujar el primer frame.
  var config = {
    canvasKitBaseUrl: new URL('canvaskit/', document.baseURI).href
  };
  function stage(message) {
    var status = document.getElementById('orbiloq-start-status');
    if (status) status.textContent = message;
  }
  function failed() {
    console.error('ORBILOQ: no se pudo completar el arranque.');
    window.dispatchEvent(new Event('orbiloq-startup-error'));
  }
  _flutter.loader.load({
    config: config,
    onEntrypointLoaded: async function (engine) {
      stage('Preparando la aplicación…');
      console.info('ORBILOQ: preparando componentes locales.');
      try {
        var runner = await engine.initializeEngine(config);
        stage('Iniciando ORBILOQ…');
        console.info('ORBILOQ: componentes listos.');
        await runner.runApp();
      } catch (_) {
        failed();
      }
    }
  }).catch(failed);
})();
