'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const Travel = require('../html/model.js');

const gate = {
  twoWay: true,
  from: { name: '協會｜主營地', info: '去程' },
  to: { name: '協會｜市區營地', info: '回程' },
  requiredItem: 'transport_item', requiredItemLabel: '異域能量', itemCount: 10, removeItem: true
};
const gateView = (side = 'from', route = gate) =>
  Travel.begin({ mode: 'gate', id: 8, gate: route, side, duration: 3 });

function portable(options = {}) {
  const item = {
    destinations: [{ name: '新手島' }, { name: '主營地' }, { name: '市區營地' }],
    displayName: '指導員傳送器', teleportDuration: 5, ...options
  };
  return Travel.begin({ mode: 'item', id: 14, duration: 3, item });
}

function admin() {
  return Travel.begin({ mode: 'admin', id: 18, zones: [
    { id: 4, players: [{ id: 12 }] },
    { id: 9, players: [{ id: '31' }] }
  ] });
}

const invalidIds = [undefined, null, false, 0, -1, 1.5, '1', NaN, Infinity, Number.MAX_SAFE_INTEGER + 1];

test('rejects missing sessions, unknown modes, invalid gate sides and empty portable lists', () => {
  assert.equal(Travel.begin(null), undefined);
  for (const id of invalidIds) assert.equal(Travel.begin({ mode: 'admin', id }), undefined);
  assert.equal(Travel.begin({ mode: 'other', id: 8 }), undefined);
  assert.equal(gateView('forged'), undefined);
  assert.equal(gateView('from', { from: gate.from }), undefined);
  assert.equal(gateView('to', { ...gate, twoWay: false }), undefined);
  for (const destinations of [undefined, {}, [], 'camp']) {
    assert.equal(portable({ destinations }), undefined);
  }
});

test('a two-way gate reverses both the labels and the departure instructions', () => {
  const out = gateView().route;
  const back = gateView('to').route;
  assert.equal(out.twoWay, true);
  assert.deepEqual([out.origin, out.name, out.info], ['主營地', '市區營地', '去程']);
  assert.deepEqual([back.origin, back.name, back.info], ['市區營地', '主營地', '回程']);
  assert.deepEqual(back.conditions, [{ icon: 'gem', name: '異域能量', detail: '消耗 10' }]);
  assert.deepEqual(out.conditions, back.conditions);
  assert.deepEqual(out.random, []);
});

test('a one-way gate distinguishes a balance check from a fee and displays exact job labels', () => {
  const view = gateView('from', {
    from: { name: '新手島', info: '離開後結束新手保護' },
    to: { name: '隨機營地', locations: [
      { name: '協會｜主營地', chance: 60 }, { name: '協會｜市區營地', chance: 40 }
    ] },
    requiredJob: { name: 'unemployed', grade: 0, jobLabel: '協會', gradeLabel: '新手期' },
    requiredItem: 'money', requiredItemLabel: '生存點數', itemCount: 3000
  });
  assert.equal(view.route.twoWay, false);
  assert.deepEqual(view.route.conditions, [
    { icon: 'badge', name: '協會', detail: '新手期' },
    { icon: 'gem', name: '生存點數', detail: '持有 3,000 · 不扣除' }
  ]);
  assert.deepEqual(view.route.random, [
    { name: '主營地', share: '60%' }, { name: '市區營地', share: '40%' }
  ]);
  view.selected = 2;
  assert.deepEqual(Travel.payload(view, 'travel'), { id: 8, action: 'travel' });
});

test('normalizes relative weights to one decimal place and handles an empty total', () => {
  const shares = weights => gateView('from', {
    from: gate.from,
    to: { name: 'Camps', locations: weights.map(chance => ({ name: 'Camp', chance })) }
  }).route.random.map(row => row.share);
  assert.deepEqual(shares([1, 2, 0]), ['33.3%', '66.7%', '0%']);
  assert.deepEqual(shares([0, 0]), ['—', '—']);
});

test('raw job and item keys remain usable without optional display labels', () => {
  const view = gateView('from', {
    from: gate.from, to: gate.to, requiredJob: { name: 'ranger', grade: 0 },
    requiredItem: 'ticket', removeItem: true
  });
  assert.deepEqual(view.route.conditions.map(row => [row.name, row.detail]), [
    ['ranger', '職級 0'], ['ticket', '消耗 1']
  ]);
});

test('portable keyboard selection wraps and submits only a one-based choice', () => {
  const view = portable();
  assert.equal(view.title, '指導員傳送器');
  assert.equal(view.duration, 5);
  assert.equal(view.consume, false);
  assert.equal(view.selected, 1);
  assert.equal(Travel.step(view, -1), 3);
  assert.deepEqual(Travel.payload(view, 'travel'), { id: 14, action: 'travel', destination: 3 });
  assert.equal(Travel.step(view, 1), 1);
  assert.equal(Travel.step(view, 1), 2);
  const ticket = portable({ consumeItem: true, destinations: [{ name: 'A' }] });
  assert.equal(ticket.consume, true);
  assert.equal(Travel.step(ticket, -1), 1);
});

test('invalid or missing portable destinations never produce a travel request', () => {
  const view = portable();
  for (const value of [...invalidIds, 4, 99]) {
    view.selected = value;
    assert.equal(Travel.payload(view, 'travel'), undefined);
  }
});

test('travel requests omit coordinates, job overrides and route metadata', () => {
  const view = portable({ destinations: [{ name: 'Camp', coords: [1, 2, 3], changeJob: {} }] });
  view.origin = 'other';
  view.index = 9;
  assert.deepEqual(Travel.payload(view, 'travel', 2), { id: 14, action: 'travel', destination: 1 });
  assert.deepEqual(Travel.payload(gateView('to'), 'travel', 2), { id: 8, action: 'travel' });
});

test('instructor access is opt-in and the island list is read-only', () => {
  assert.equal(Travel.payload(portable(), 'roster'), undefined);
  const view = portable({ rosterZone: 1 });
  assert.deepEqual(Travel.payload(view, 'roster'), { id: 14, action: 'roster' });
  view.pending = 'roster';
  assert.equal(Travel.update(view, { id: 14, action: 'zones', zones: admin().zones }), true);
  assert.equal(view.showRoster, true);
  assert.equal(Travel.step(view, 1), undefined);
  for (const action of ['eject', 'zones', 'travel']) {
    assert.equal(Travel.payload(view, action, 12), undefined);
  }
  view.showRoster = false;
  assert.equal(Travel.payload(view, 'travel').destination, 1);
});

test('an admin can eject only a player listed in the selected zone', () => {
  const view = admin();
  assert.deepEqual(Travel.payload(view, 'zones'), { id: 18, action: 'zones' });
  assert.equal(Travel.payload(view, 'eject', 31), undefined);
  view.tab = 1;
  assert.equal(Travel.payload(view, 'eject', 12), undefined);
  assert.deepEqual(Travel.payload(view, 'eject', 31), { id: 18, action: 'eject', zone: 9, player: 31 });
  for (const id of [...invalidIds, '31']) assert.equal(Travel.payload(view, 'eject', id), undefined);
  view.zones[1].id = 0;
  assert.equal(Travel.payload(view, 'eject', 31), undefined);
  view.tab = 7;
  assert.equal(Travel.payload(view, 'eject', 31), undefined);
});

test('actions are scoped to the current view mode', () => {
  assert.equal(Travel.payload(null, 'travel'), undefined);
  for (const action of ['zones', 'roster', 'eject', 'other']) {
    assert.equal(Travel.payload(gateView(), action, 12), undefined);
  }
  for (const action of ['travel', 'roster', 'other']) {
    assert.equal(Travel.payload(admin(), action), undefined);
  }
});

test('an unanswered travel request freezes its selection and ignores unrelated responses', () => {
  const view = portable({ rosterZone: 1 });
  assert.equal(Travel.update(view, { action: 'depart', id: 14 }), false);
  view.pending = 'travel';
  assert.equal(Travel.step(view, 1), undefined);
  assert.equal(view.selected, 1);
  assert.equal(Travel.payload(view, 'travel'), undefined);
  assert.equal(Travel.payload(view, 'roster'), undefined);
  assert.equal(Travel.update(view, { action: 'zones', id: 14 }), false);
  assert.equal(Travel.update(view, { action: 'depart', id: 13 }), false);
  assert.equal(Travel.update(view, { action: 'depart', id: 14 }), true);
  assert.equal(view.departing, true);
  assert.equal(Travel.update(view, { action: 'depart', id: 14 }), false);
  assert.equal(Travel.payload(view, 'travel'), undefined);
});

test('roster failures allow a retry without opening the list', () => {
  const view = portable({ rosterZone: 1 });
  view.pending = 'roster';
  assert.equal(Travel.update(view, { action: 'zones', id: 14, ok: false }), true);
  assert.equal(view.pending, null);
  assert.equal(Boolean(view.showRoster), false);
  assert.deepEqual(Travel.payload(view, 'roster'), { id: 14, action: 'roster' });
});

test('only the active countdown allows cancellation, including after a panel reload', () => {
  const view = portable();
  assert.equal(Travel.canClose(view), true);
  view.pending = 'travel';
  assert.equal(Travel.canClose(view), false);
  assert.equal(Travel.update(view, {action:'crossing', id:14}), false);
  assert.equal(Travel.update(view, {action:'depart', id:14}), true);
  assert.equal(Travel.canClose(view), true);
  assert.equal(Travel.update(view, {action:'crossing', id:10}), false);
  assert.equal(Travel.update(view, {action:'crossing', id:14}), true);
  assert.equal(Travel.canClose(view), false);
  assert.equal(Travel.update(view, {action:'depart', id:14}), false);
  const reload = Travel.begin({id:14, mode:'gate', gate, side:'from', travel:true});
  assert.equal(Travel.update(reload, {action:'depart', id:14, crossing:true}), true);
  assert.equal(Travel.canClose(reload), false);
});

test('reloading a travel view during confirmation preserves the pending lock', () => {
  const view = Travel.begin({ mode: 'gate', gate, side: 'from', id: 30, travel: true });
  assert.equal(view.pending, 'travel');
  assert.equal(Travel.payload(view, 'travel'), undefined);
  assert.equal(Travel.update(view, { action: 'depart', id: 30 }), true);
  assert.equal(view.departing, true);
  const fresh = Travel.begin({ mode: 'gate', gate, side: 'from', id: 31 });
  assert.deepEqual(Travel.payload(fresh, 'travel'), { id: 31, action: 'travel' });
});

test('reloading a paid trip shows the submitted destination without permitting another choice', () => {
  const item = {destinations: portable().choices};
  const snapshot = {id: 52, mode: 'item', item, travel: true, destination: 3};
  const view = Travel.begin(snapshot);
  assert.equal(view.choices[view.selected - 1].name, '市區營地');
  assert.equal(Travel.step(view, 1), undefined);
  assert.equal(Travel.payload(view, 'travel'), undefined);
  for (const destination of [...invalidIds, 4]) {
    assert.equal(Travel.begin({...snapshot, destination}).selected, 1);
  }
  assert.equal(Travel.begin({...snapshot, travel: false}).selected, 1);
});

test('refreshing a reordered roster keeps the same zone and verifies its current players', () => {
  const view = admin();
  view.tab = 1;
  view.pending = 'zones';
  const zones = [view.zones[1], view.zones[0]];
  assert.equal(Travel.update(view, {id: view.id, action: 'zones', zones}), true);
  assert.equal(view.tab, 0);
  assert.equal(Travel.payload(view, 'eject', 31).zone, 9);
  assert.equal(Travel.payload(view, 'eject', 12), undefined);
});

test('a restored zone or instructor request accepts only the matching response', () => {
  const item = { destinations: [{ name: 'Island' }], rosterZone: 1 };
  for (const pending of ['zones', 'eject', 'roster']) {
    const mode = pending === 'roster' ? 'item' : 'admin';
    const view = Travel.begin({ id: 42, mode, item, pending });
    assert.equal(view.pending, pending);
    assert.equal(Travel.update(view, { action: 'depart', id: 42 }), false);
    assert.equal(Travel.update(view, { action: 'zones', id: 42, zones: [] }), true);
    assert.equal(view.pending, null);
    assert.equal(view.showRoster, mode === 'item');
  }
});

test('a late refresh never unlocks a new session or restores an ejected player', () => {
  const view = admin();
  view.pending = 'eject';
  view.tab = 1;
  const late = { action: 'zones', id: 17, zones: [] };
  assert.equal(Travel.update(null, late), false);
  assert.equal(Travel.update(view, late), false);
  assert.equal(view.pending, 'eject');
  assert.equal(Travel.payload(view, 'zones'), undefined);
  const current = { action: 'zones', id: 18, zones: [{ id: 4, players: [] }] };
  assert.equal(Travel.update(view, current), true);
  assert.equal(view.tab, 0);
  assert.equal(view.pending, null);
  assert.equal(Travel.update(view, { ...current, zones: admin().zones }), false);
  assert.equal(Travel.payload(view, 'eject', 12), undefined);
  assert.equal(Travel.payload(view, 'eject', 31), undefined);
});
