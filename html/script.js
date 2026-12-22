'use strict';

const $ = selector => document.querySelector(selector);
const panel = $('#panel');
const body = $('#body');
const footer = $('footer');
const dialog = $('dialog');
const paths = {
  island:'M2 19q6-4 12 0t8 0M9 17 12 7M3 9q3-7 9-2 5-6 10 1l-10-1m0 0q7-1 7 7l-7-7Q6 7 5 13l7-6M10 6 7 3',
  camp:'m2 20 12-17M22 20 10 3M1 20h22M8 20l4-6 4 6',
  city:'M2 21h20M4 21V6l9-3v18m0-12h7v12M8 9h1m-1 4h1m-1 4h1m7-4h1m-1 4h1',
  pin:'M20 10c0 5-8 12-8 12S4 15 4 10a8 8 0 1 1 16 0ZM9 10a3 3 0 1 0 6 0 3 3 0 1 0-6 0',
  clock:'M22 12a10 10 0 1 1-20 0 10 10 0 1 1 20 0ZM12 6v6l4 2',
  users:'M1.5 21v-2a5 5 0 0 1 5-5h4a5 5 0 0 1 5 5v2M5 7a4 4 0 1 0 8 0 4 4 0 1 0-8 0m11-3a3.5 3.5 0 0 1 0 7m2 4q4 1 4 6',
  check:'m5 12 5 5 9-10',
  arrow:'M4 12h16m-7-7 7 7-7 7',
  back:'M20 12H4m7-7-7 7 7 7',
  refresh:'M20 11a8 8 0 0 0-14-5L3 9m0-6v6h6m-6 4a8 8 0 0 0 14 5l4-4m0 6v-6h-6',
  gem:'m2 9 5-6h10l5 6-10 12L2 9Zm0 0h20M9 4 7 9l5 12 5-12-2-5',
  badge:'M3 4l9-2 9 2v7q0 7-9 11-9-4-9-11V4Zm5 7 3 3 5-6',
  swap:'M4 8h16l-4-4M20 16H4l4 4',
  warning:'M12 3 1.5 21h21L12 3Zm0 6v5m0 3v.5'
};
let current;
let tick;
let prompt = '';

function node(tag,cls,...parts) {
  const el = document.createElement(tag);
  el.className = cls;
  for (const p of parts) if (p !== false && p != null) el.append(p);
  return el;
}

function icon(key) {
  const ns = 'http://www.w3.org/2000/svg';
  const svg = document.createElementNS(ns,'svg');
  const path = document.createElementNS(ns,'path');
  svg.setAttribute('viewBox','0 0 24 24');
  svg.setAttribute('aria-hidden','true');
  path.setAttribute('d',paths[key] || paths.pin);
  svg.append(path);
  return svg;
}

function button(text,kind,fn,before,after) {
  const el = node('button',kind,before && icon(before),text,after && icon(after));
  el.onclick = fn;
  return el;
}

function note(text,ok = false) {
  const status = $('#status');
  status.hidden = !text;
  status.className = ok ? 'good' : '';
  status.textContent = text || '';
}

function hint() {
  $('#prompt').textContent = prompt;
  $('#hint').hidden = !prompt || !!current;
}

async function post(route, payload) {
  const result = await fetch('https://' + GetParentResourceName() + '/' + route,{
    method:'POST',headers:{'Content-Type':'application/json'},body:JSON.stringify(payload)
  });
  if (!result.ok || !(await result.json()).ok) throw new Error(route);
}

function waitForResponse() {
  const busy = !!current.pending;
  body.inert = busy;
  footer.inert = busy;
  panel.setAttribute('aria-busy',String(busy));
  $('#close').disabled = current.pending === 'travel';
}

async function submit(action, player) {
  const data = Travel.payload(current,action,player);
  if (!data) return;
  const view = current;
  view.pending = action;
  waitForResponse();
  note('');
  try { await post('submit',data); }
  catch {
    if (view !== current || view.departing || view.pending !== action) return;
    view.pending = null;
    waitForResponse();
    note('未收到回應，請稍後重新開啟。');
  }
}

function close() {
  if (!Travel.canClose(current)) return;
  if (dialog.open) return dialog.close();
  if (current.showRoster && !current.pending) {
    current.showRoster = false;
    note('');
    render();
    return;
  }
  const view = current;
  post('close',{id:view.id}).catch(() => {
    if (current === view && Travel.canClose(view)) note('無法關閉，請再試一次。');
  });
}

function hero(name,info,tag,glyph) {
  const image = node('img','portal');
  image.src = 'portal.webp';
  image.alt = '';
  return node('section','hero',node('div','copy',
    node('h2','',name),node('p','',info),
    node('div','meta',icon('clock'),current.duration+' 秒',node('i','separator'),icon(glyph),tag)),image);
}

function heroChoice() {
  const d = current.choices[current.selected - 1];
  return hero(d.name,d.info || '確認後將開始傳送。',current.consume ? '消耗 1 件' : '可重複使用',current.consume ? 'gem' : 'refresh');
}

function select(index,focus = false) {
  if (!current || current.pending || !current.choices?.[index-1]) return;
  current.selected = index;
  for (const [i,el] of [...$('.choices').children].entries()) {
    el.setAttribute('aria-pressed',String(index === i + 1));
    if (focus && index === i+1) el.focus();
  }
  $('.hero').replaceWith(heroChoice());
}

function confirmButton() {
  return button('確認傳送','primary',() => submit('travel'),null,'arrow');
}

function portable() {
  const choices = node('div','choices');
  current.choices.forEach((d,i) => {
    const b = node('button','place',node('span','glyph '+(['island','camp','city'].includes(d.icon)?d.icon:'pin'),
      icon(d.icon)),node('span','name',d.name),node('span','radio',icon('check')));
    b.onclick = () => select(i + 1);
    b.setAttribute('aria-pressed',String(current.selected === i + 1));
    choices.append(b);
  });
  body.append(heroChoice(),node('h3','','選擇目的地'),choices);
  footer.append(current.roster ? button('島嶼名單','plain',() => submit('roster'),'users')
    : button('取消','plain',close),confirmButton());
}

function gate() {
  const r = current.route;
  const list = node('div','facts');
  if (r.random.length) {
    for (const choice of r.random) list.append(node('div','fact',icon('pin'),choice.name,node('strong','',choice.share)));
  }
  for (const entry of r.conditions) {
    list.append(node('div','fact',icon(entry.icon),entry.name,node('strong','',entry.detail)));
  }
  body.append(hero(r.name,'從' + r.origin + '出發',r.twoWay ? '雙向傳送' : '單向傳送',r.twoWay ? 'swap' : 'arrow'));
  if (list.children.length) body.append(node('h3','',r.random.length ? '抵達機率與條件' : '使用條件'),list);
  if (!r.twoWay && r.info) body.append(node('p','warning',icon('warning'),r.info));
  footer.append(button('取消','plain',close),confirmButton());
}

function confirmRemoval(player,zone) {
  $('#confirm-text').textContent = '將「' + player.name + '」送到「' + zone.name + '」的區域出口？';
  $('#eject').onclick = () => {dialog.close(); submit('eject',Number(player.id));};
  dialog.showModal();
  $('#cancel').focus();
}

function roster() {
  const admin = current.mode === 'admin';
  const zone = current.zones[current.tab];
  if (admin) {
    const select = node('select','zone-select');
    select.setAttribute('aria-label','限制區域');
    current.zones.forEach((z,i) => {
      const option = node('option','',z.name + '  (' + Travel.list(z.players).length + ')');
      option.value = String(i);
      option.selected = i === current.tab;
      select.append(option);
    });
    select.onchange = () => { current.tab = Number(select.value); render(); $('.zone-select').focus(); };
    body.append(select);
  }
  const people = Travel.list(zone?.players);
  body.append(node('h3','caption',zone?.name || '區域名單',node('span','',people.length + ' 人')));
  const list = node('div','facts');
  for (const player of people) {
    const tag = node('span','player',node('b','',player.name),node('small','',player.job));
    list.append(node('div','person',node('span','number','#' + player.id),tag,
      admin && button('移出','remove',() => confirmRemoval(player,zone))));
  }
  body.append(people.length ? list : node('div','empty',icon('users'),'目前沒有玩家在此區域'));
  footer.append(button(admin?'關閉':'返回','plain',close,admin ? null : 'back'),
    button('重新整理','primary',() => submit(admin ? 'zones' : 'roster'),'refresh'));
}

function render() {
  $('#title').textContent = current.showRoster ? '島嶼名單' : current.title;
  body.replaceChildren();
  footer.replaceChildren();
  if (current.mode === 'admin' || current.showRoster) roster();
  else if (current.mode === 'gate') gate();
  else portable();
  waitForResponse();
  body.scrollTop = 0;
}

function depart(duration) {
  clearTimeout(tick);
  const seconds = Number.isFinite(duration) ? Math.max(duration,0) : current.duration;
  const deadline = performance.now() + seconds * 1000;
  const clock = node('strong','remaining');
  const image = node('img','depart-art');
  image.src = 'portal.webp';
  image.alt = '';
  body.inert = false;
  body.scrollTop = 0;
  panel.setAttribute('aria-busy','false');
  footer.replaceChildren();
  panel.classList.add('travel');
  note('');
  if (current.crossing) {
    const loading = node('section','depart',image,node('h2','','載入目的地'),node('p','remaining','確認抵達後才會結算'));
    loading.setAttribute('role','status');
    body.replaceChildren(loading);
    return;
  }
  const fill = node('div','fill');
  const cancel = button('取消傳送','plain',close);
  cancel.append(node('kbd','','Esc'));
  body.replaceChildren(node('section','depart',image,node('h2','','準備出發'),clock,node('div','track',fill),cancel));
  const start = Math.max(0,1 - seconds / (current.duration || seconds || 1));
  fill.animate([{transform:'scaleX(' + start + ')'},{transform:'scaleX(1)'}],{duration:seconds*1000,fill:'forwards'});
  const update = () => {
    const left = Math.ceil((deadline - performance.now()) / 1000);
    clock.textContent = left > 0 ? left + ' 秒' : '確認出發中';
    if (left > 0) tick = setTimeout(update,250);
  };
  update();
}

window.addEventListener('message',({data:m}) => {
  if (m?.action === 'hint') {
    prompt = typeof m.text === 'string' ? m.text : '';
    return hint();
  }
  if (m?.action === 'hide') {
    current = null;
    if (dialog.open) dialog.close();
    clearTimeout(tick);
    panel.hidden = true;
    panel.classList.remove('travel');
    body.replaceChildren();
    footer.replaceChildren();
    note('');
    hint();
    return;
  }
  if (m?.action === 'view') {
    const next = Travel.begin(m);
    if (!next || current?.id === next.id) return;
    if (dialog.open) dialog.close();
    clearTimeout(tick);
    current = next;
    hint();
    panel.classList.remove('travel');
    render();
    note('');
    panel.hidden = false;
    if (next.pending === 'travel') return;
    post('rendered',{id:current.id}).catch(() => {
      if (current === next) note('連線失敗，請重新開啟。');
    });
  } else if (Travel.update(current,m)) {
    if (m.action === 'depart' || m.action === 'crossing') return depart(m.duration);
    render();
    note(m.message,m.ok);
  }
});

$('#close').onclick = close;
$('#cancel').onclick = () => dialog.close();
document.addEventListener('keydown', e => {
  if (!current || dialog.open || e.repeat || e.isComposing) return;
  if (e.key === 'Escape') return close();
  if (e.key !== 'ArrowDown' && e.key !== 'ArrowUp') return;
  const index = Travel.step(current,e.key === 'ArrowDown' ? 1 : -1);
  if (index) { e.preventDefault(); select(index,true); }
});

async function ready(retries = 3) {
  try { await post('ready',{}); }
  catch { if (retries) setTimeout(() => ready(retries - 1),500); }
}
if (typeof GetParentResourceName === 'function') ready();
