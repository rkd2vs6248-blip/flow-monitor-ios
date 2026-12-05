const {JSDOM, VirtualConsole} = require('jsdom');
const fs = require('fs');
const vc = new VirtualConsole();
vc.on('jsdomError', e=>{const m=String(e.message); if(!/scroll|Not implemented/.test(m)) console.log('JS错误:', m.slice(0,300));});
const dom = new JSDOM(fs.readFileSync('index.html','utf8'), {runScripts:'dangerously', url:'http://localhost:8000/', virtualConsole: vc, pretendToBeVisual:true});
const w=dom.window,d=w.document;
setTimeout(()=>{
  console.log('页面加载完成，当前页:', [...d.querySelectorAll('.tabbar a.on')].map(a=>a.dataset.p).join(''));
  console.log('me 可见:', !d.getElementById('page-me').classList.contains('hide'));
  console.log('标题:', d.title);
  // 模拟已有账号
  w.localStorage.setItem('accounts', JSON.stringify([{id:'x1',platform:'unicom',mobile:'13031037952',pwd:'123456',cookie:'',token:''}]));
  w.localStorage.setItem('currentId','"x1"');
  console.log('账号已写入 localStorage');
  process.exit(0);
}, 700);
