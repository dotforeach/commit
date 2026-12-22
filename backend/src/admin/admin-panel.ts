/** Página del panel de operador. No lleva datos: pide correo, contraseña y código del autenticador; la sesión viaja en una cookie HttpOnly. */
export const ADMIN_PANEL_HTML = `<!doctype html>
<html lang="es"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<meta name="robots" content="noindex,nofollow"><title>Commit · Panel</title>
<style>
:root{color-scheme:light dark;--bg:#f6f6fb;--card:#fff;--fg:#1c1b22;--mut:#6b6a78;--pri:#5b5bd6;--line:#e3e2ec;--ok:#1a8f5a;--bad:#c93a3a}
@media(prefers-color-scheme:dark){:root{--bg:#121118;--card:#1c1b25;--fg:#ecebf4;--mut:#9a98ac;--line:#2d2c3a}}
*{box-sizing:border-box}body{margin:0;font:15px/1.45 system-ui,sans-serif;background:var(--bg);color:var(--fg)}
header{display:flex;gap:12px;align-items:center;padding:14px 20px;border-bottom:1px solid var(--line);background:var(--card);flex-wrap:wrap}
header h1{font-size:18px;margin:0;flex:1}nav button{background:none;border:0;color:var(--mut);padding:8px 12px;font:inherit;cursor:pointer;border-radius:8px}
nav button.on{background:var(--pri);color:#fff}main{max-width:1100px;margin:0 auto;padding:20px}
.grid{display:grid;grid-template-columns:repeat(auto-fit,minmax(170px,1fr));gap:12px}
.card{background:var(--card);border:1px solid var(--line);border-radius:14px;padding:14px}.card b{display:block;font-size:26px}.card span{color:var(--mut);font-size:13px}
h2{font-size:15px;margin:24px 0 10px;color:var(--mut);text-transform:uppercase;letter-spacing:.04em}
table{width:100%;border-collapse:collapse;background:var(--card);border-radius:14px;overflow:hidden;font-size:13px}th,td{text-align:left;padding:8px 10px;border-bottom:1px solid var(--line);white-space:nowrap}th{color:var(--mut);cursor:pointer}
.wrap{overflow-x:auto;border:1px solid var(--line);border-radius:14px}.bars{display:flex;align-items:flex-end;gap:3px;height:90px;background:var(--card);border:1px solid var(--line);border-radius:14px;padding:10px}
.bars i{flex:1;background:var(--pri);border-radius:3px 3px 0 0;min-height:2px}
input,textarea,button.act{font:inherit;padding:9px 12px;border-radius:10px;border:1px solid var(--line);background:var(--card);color:var(--fg)}
button.act{background:var(--pri);color:#fff;border:0;cursor:pointer}textarea{width:100%;height:60vh;font:12px/1.4 ui-monospace,monospace}
.msg{margin:10px 0;color:var(--mut)}.ok{color:var(--ok)}.bad{color:var(--bad)}.hide{display:none}.login{max-width:380px;margin:12vh auto;text-align:center}
</style></head><body>
<div id="login" class="login card"><h1>Panel de Commit</h1><p class="msg" id="lhint">Ingresa con tu cuenta de operador.</p>
<input id="em" type="email" placeholder="Correo" autocomplete="username" style="width:100%;margin-bottom:10px">
<input id="pw" type="password" placeholder="Contraseña" autocomplete="current-password" style="width:100%;margin-bottom:10px">
<div id="setup" class="hide"><p class="msg">Primera vez: agrega esta cuenta en tu app de autenticación (Google Authenticator, Authy, 1Password…) con «ingresar clave manualmente», y escribe el código que muestre.</p>
<p><code id="sec" style="user-select:all;word-break:break-all"></code></p><p><a id="uri" href="#">Abrir en la app de autenticación</a></p></div>
<input id="cd" class="hide" inputmode="numeric" maxlength="6" placeholder="Código de 6 dígitos" autocomplete="one-time-code" style="width:100%;margin-bottom:10px">
<button class="act" id="go" style="width:100%">Continuar</button><p id="lerr" class="msg bad"></p></div>
<div id="app" class="hide"><header><h1>Commit · Panel</h1><nav><button data-t="sum" class="on">Resumen</button><button data-t="usr">Usuarios</button><button data-t="lrn">Aprende</button></nav><button class="act" id="out">Salir</button></header>
<main><section id="sum"></section><section id="usr" class="hide"></section><section id="lrn" class="hide">
<p class="msg">Contenido de Aprende (JSON). Al guardar, el servidor valida todo y la app lo recoge en unos minutos.</p>
<textarea id="ta" spellcheck="false"></textarea><p><button class="act" id="save">Guardar</button> <span id="lmsg" class="msg"></span></p></section></main></div>
<script>
const $=s=>document.querySelector(s);
const fmt=d=>d?new Date(d).toLocaleString('es-PA',{dateStyle:'short',timeStyle:'short'}):'—';
const el=(t,c,x)=>{const e=document.createElement(t);if(c)e.className=c;if(x!==undefined)e.textContent=x;return e};
const card=(n,l)=>{const c=el('div','card');c.append(el('b','',n),el('span','',l));return c};
async function api(path,opt={}){const r=await fetch('/api/'+path,{...opt,headers:{...(opt.headers||{}),'content-type':'application/json'}});
 if(r.status===404)throw new Error('Sesión vencida o panel desactivado');if(!r.ok)throw new Error((await r.text()).slice(0,400));return r.json()}
function sum(s){const root=$('#sum');root.replaceChildren();const u=s.users,g=el('div','grid');
 [[u.total,'Usuarios'],[u.verified,'Con correo verificado'],[u.onboarded,'Terminaron el onboarding'],[u.new7,'Nuevos (7 días)'],[u.new30,'Nuevos (30 días)'],
 [u.active1,'Activos (24 h)'],[u.active7,'Activos (7 días)'],[u.active30,'Activos (30 días)'],[s.households.total,'Hogares'],[s.households.shared,'Hogares compartidos'],
 [s.transactions.total,'Movimientos'],[s.transactions.last30,'Movimientos (30 días)'],[s.receiptsLast30,'Facturas procesadas (30 días)'],[s.whatsappLinks,'WhatsApp vinculados'],[s.pushDevices,'Dispositivos con push'],
 [s.learning.users+' personas / '+s.learning.completions,'Aprende: usuarios / artículos completados'],[u.deleted,'Cuentas eliminadas']].forEach(([n,l])=>g.append(card(n,l)));root.append(g);
 root.append(el('h2','','Altas por día (30 días)'));const b=el('div','bars'),m=Math.max(1,...s.signupsByDay.map(x=>x.n));
 s.signupsByDay.forEach(x=>{const i=el('i');i.style.height=(x.n/m*100)+'%';i.title=x.day+': '+x.n;b.append(i)});root.append(b);
 root.append(el('h2','','Suscripciones'));const sg=el('div','grid');if(!s.subscriptions.length)sg.append(card('0','Sin suscripciones'));
 s.subscriptions.forEach(x=>sg.append(card(x.count,x.plan+' · '+x.status)));root.append(sg);root.append(el('p','msg','Actualizado '+fmt(s.generatedAt)+'. Solo cifras: nada de montos, nombres ni notas (están cifrados).'))}
let rows=[],key='createdAt',dir=-1;
function usr(){const root=$('#usr');root.replaceChildren(el('p','msg',rows.length+' cuentas (correos enmascarados; el contenido financiero está cifrado y no se ve).'));
 const cols=[['who','Cuenta'],['createdAt','Alta'],['lastLoginAt','Último ingreso'],['verified','Verificado'],['onboarded','Onboarding'],['households','Hogares'],['transactions','Movimientos'],['lessons','Lecciones'],['plan','Plan']];
 const t=el('table'),h=el('tr');cols.forEach(([k,l])=>{const th=el('th','',l+(k===key?(dir>0?' ▲':' ▼'):''));th.onclick=()=>{dir=k===key?-dir:-1;key=k;usr()};h.append(th)});t.append(h);
 [...rows].sort((a,b)=>{const x=a[key]??'',y=b[key]??'';return (x>y?1:x<y?-1:0)*dir}).forEach(r=>{const tr=el('tr');
 [r.who,fmt(r.createdAt),fmt(r.lastLoginAt),r.verified?'Sí':'No',r.onboarded?'Sí':'No',r.households,r.transactions,r.lessons,r.plan||'—'].forEach(v=>tr.append(el('td','',v)));t.append(tr)});
 const w=el('div','wrap');w.append(t);root.append(w)}
async function load(){const s=await api('admin/stats');rows=s.list;sum(s);usr();const c=await (await fetch('/api/learn/content')).json();$('#ta').value=JSON.stringify(c,null,2)}
async function enter(quiet){try{await load();$('#login').classList.add('hide');$('#app').classList.remove('hide')}catch(e){if(!quiet)$('#lerr').textContent=e.message}}
async function login(){const err=$('#lerr');err.textContent='';const body={email:$('#em').value.trim(),password:$('#pw').value};const c=$('#cd').value.trim();if(c)body.code=c;
 try{const r=await fetch('/api/admin/login',{method:'POST',headers:{'content-type':'application/json'},body:JSON.stringify(body)});
  if(r.status===401)throw new Error('Correo, contraseña o código incorrectos');if(r.status===429)throw new Error('Demasiados intentos; espera un minuto');if(!r.ok)throw new Error('No se pudo ingresar ('+r.status+')');
  const d=await r.json();
  if(d.status==='ok'){$('#pw').value='';$('#cd').value='';return enter()}
  $('#cd').classList.remove('hide');$('#cd').focus();
  if(d.status==='setup'){$('#setup').classList.remove('hide');$('#sec').textContent=d.secret;$('#uri').href=d.otpauthUri;$('#lhint').textContent='Activa la verificación en dos pasos.'}
  else $('#lhint').textContent='Escribe el código de tu app de autenticación.'}
 catch(e){err.textContent=e.message}}
$('#go').onclick=login;['em','pw','cd'].forEach(id=>$('#'+id).onkeydown=e=>{if(e.key==='Enter')login()});
$('#out').onclick=async()=>{await fetch('/api/admin/logout',{method:'POST'});location.reload()};
document.querySelectorAll('nav button').forEach(b=>b.onclick=()=>{document.querySelectorAll('nav button').forEach(x=>x.classList.toggle('on',x===b));['sum','usr','lrn'].forEach(id=>$('#'+id).classList.toggle('hide',id!==b.dataset.t))});
$('#save').onclick=async()=>{const m=$('#lmsg');try{const body=JSON.parse($('#ta').value);const r=await api('admin/learn/content',{method:'PUT',body:JSON.stringify(body)});m.className='msg ok';m.textContent='Guardado: '+r.articles+' artículos, '+r.quizzes+' quizzes'}catch(e){m.className='msg bad';m.textContent=e.message}};
enter(true);
</script></body></html>`;
