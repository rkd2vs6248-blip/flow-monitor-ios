const {JSDOM, VirtualConsole} = require('jsdom');
const fs = require('fs');
const html = fs.readFileSync('index.html','utf8');
const vc = new VirtualConsole();
vc.on('jsdomError', e => console.log('JSDOM ERROR:', String(e.message).slice(0,400)));
vc.on('error', (...a) => console.log('console.error:', String(a[0]).slice(0,200)));
const dom = new JSDOM(html, {runScripts:'dangerously', url:'http://localhost:8000/', virtualConsole: vc, pretendToBeVisual:true});
setTimeout(()=>{
  try{
    const d = dom.window.document;
    console.log('body data-op =', d.body.dataset.op);
    console.log('me 可见 =', !d.getElementById('page-me').classList.contains('hide'));
    console.log('home/me/cfg 存在 =', !!d.getElementById('page-home'), !!d.getElementById('page-me'), !!d.getElementById('page-cfg'));
    console.log('meAcc =', d.getElementById('meAcc').textContent);
    console.log('tabbar 项 =', [...d.querySelectorAll('.tabbar a')].map(a=>a.dataset.p).join(','));
  }catch(e){ console.log('CHECK ERR', e.message); }
},600);
setTimeout(()=>process.exit(0), 1500);
