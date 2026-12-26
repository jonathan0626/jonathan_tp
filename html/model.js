'use strict';

// Derive display data locally. Only the server can decide where the player goes.
const Travel = (() => {
  const list = value => Array.isArray(value) ? value : [];
  const count = n => Number(n || 0).toLocaleString('en-US');
  const label = name => String(name || '未命名地點').split('｜').at(-1).trim();
  const isIndex = n => Number.isSafeInteger(n) && n > 0;

  function gateView(gate, side) {
    if (!gate || !['from', 'to'].includes(side) || (side === 'to' && !gate.twoWay)) return;
    const [start,end] = side === 'from' ? [gate.from,gate.to] : [gate.to,gate.from];
    if (!start || !end) return;
    const options = list(end.locations);
    const sum = options.reduce((n,p) => n + Number(p.chance || 0),0);
    const conditions = [];
    if (gate.requiredJob) {
      const job = gate.requiredJob;
      conditions.push({icon:'badge',name:job.jobLabel || job.name,detail:job.gradeLabel || '職級 ' + job.grade});
    }
    if (gate.requiredItem) {
      conditions.push({
        icon:'gem', name:gate.requiredItemLabel || gate.requiredItem,
        detail:(gate.removeItem ? '消耗 ' : '持有 ') + count(gate.itemCount || 1) + (gate.removeItem ? '' : ' · 不扣除')
      });
    }
    return {
      origin:label(start.name), name:label(end.name), info:start.info,
      random:options.map(p => ({name:label(p.name),share:sum ? Math.round(p.chance * 1000 / sum) / 10 + '%' : '—'})),
      conditions, twoWay:gate.twoWay === true
    };
  }

  function begin(m) {
    if (!m || !isIndex(m.id)) return;
    const view = {id:m.id, mode:m.mode, duration:Math.max(0,Number(m.duration)||0), selected:1, zones:[], tab:0};
    if (m.mode === 'gate') {
      view.route = gateView(m.gate,m.side);
      if (!view.route) return;
      view.title = '空間穿梭';
    } else if (m.mode === 'item') {
      const item = m.item;
      if (!list(item?.destinations).length) return;
      view.choices = item.destinations;
      if (m.travel === true && isIndex(m.destination) && view.choices[m.destination - 1]) {
        view.selected = m.destination;
      }
      view.roster = !!item.rosterZone;
      view.title = item.displayName || '隨身傳送器';
      view.consume = item.consumeItem === true;
      view.duration = item.teleportDuration || view.duration;
    } else if (m.mode === 'admin') {
      view.zones = list(m.zones);
      view.title = '限制區域管理';
    } else return;
    if (m.travel === true && view.mode !== 'admin') view.pending = 'travel';
    else if (['roster','zones','eject'].includes(m.pending)) view.pending = m.pending;
    return view;
  }

  function payload(view, action, player) {
    if (!view || view.pending || view.departing) return;
    const data = {id:view.id,action};
    if (action === 'travel') {
      if (view.mode === 'item' && !view.showRoster && isIndex(view.selected) &&
          view.choices[view.selected - 1]) data.destination = view.selected;
      else if (view.mode !== 'gate') return;
    } else if (action === 'roster') {
      if (view.mode !== 'item' || !view.roster) return;
    } else if (action === 'eject') {
      const zone = view.zones[view.tab];
      if (view.mode !== 'admin' || !zone || !isIndex(zone.id) || !isIndex(player) ||
          !list(zone.players).some(p => Number(p.id) === player)) return;
      data.zone = zone.id;
      data.player = player;
    } else if (action !== 'zones' || view.mode !== 'admin') return;
    return data;
  }

  function update(view,m) {
    if (!view || view.id !== m?.id || view.crossing) return false;
    if (view.departing) {
      if (m.action !== 'crossing') return false;
      view.crossing = true;
      return true;
    }
    if (m.action === 'depart' && view.pending === 'travel') {
      view.departing = true;
      view.crossing = m.crossing === true;
      return true;
    }
    if (m.action !== 'zones' || !['zones','eject','roster'].includes(view.pending)) return false;
    view.pending = null;
    if (m.ok !== false) {
      const previous = view.zones[view.tab]?.id;
      view.zones = list(m.zones);
      const tab = isIndex(previous) ? view.zones.findIndex(zone => zone?.id === previous) : -1;
      view.tab = tab < 0 ? 0 : tab;
      view.showRoster = view.mode === 'item';
    }
    return true;
  }

  function step(view, direction) {
    if (view.mode !== 'item' || view.pending || view.showRoster) return;
    const n = view.choices.length;
    view.selected = 1 + ((view.selected - 1 + direction + n) % n);
    return view.selected;
  }

  function canClose(view) {
    return !!view && (view.pending !== 'travel' || (view.departing === true && !view.crossing));
  }

  return {list,begin,payload,update,step,canClose};
})();
if (typeof module !== 'undefined') module.exports = Travel;
