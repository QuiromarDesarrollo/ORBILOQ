import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import vm from 'node:vm';

const source=readFileSync('web/flutter_bootstrap.js','utf8').replace(/\{\{flutter_\w+\}\}/g,'');
for(const base of ['http://127.0.0.1:8085/','https://quiromardesarrollo.github.io/ORBILOQ/']) {
  let options;
  const events=[];
  const status={textContent:''};
  vm.runInNewContext(source,{URL,Event,console:{info(){},error(){}},
    document:{baseURI:base,getElementById:()=>status},
    window:{dispatchEvent:event=>events.push(event.type)},
    _flutter:{loader:{load:opts=>{options=opts;return Promise.resolve();}}}});
  assert.equal(options.config.canvasKitBaseUrl,base+'canvaskit/');
  assert.equal(options.serviceWorkerSettings,undefined);
  let started=0;
  await options.onEntrypointLoaded({initializeEngine:async config=>{
    assert.equal(config,options.config);return {runApp:async()=>{started++;}};
  }});
  assert.equal(started,1);
  assert.equal(events.length,0);
  await options.onEntrypointLoaded({initializeEngine:async()=>{throw Error('red');}});
  assert.deepEqual(events,['orbiloq-startup-error']);
  await options.onEntrypointLoaded({initializeEngine:async()=>({runApp:async()=>{throw Error('inicio');}})});
  assert.equal(events.length,2);
}
console.log('Arranque OK: base raiz/subruta, CanvasKit local, configuracion coherente, inicio y errores recuperables.');
