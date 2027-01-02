'use strict';
const assert = require('node:assert/strict');
const fs = require('node:fs');
const vm = require('node:vm');
const html = fs.readFileSync(process.argv[2], 'utf8');
function section(from, to) {
  const start = html.indexOf(from);
  const end = html.indexOf(to, start);
  assert.ok(start >= 0 && end > start, from);
  return html.slice(start, end);
}

const elements = new Map();
function $(id) {
  if (!elements.has(id)) elements.set(id, {
    hidden:true, children:[], focus(){}, scrollIntoView(){}, querySelector(){return null;}, querySelectorAll(){return this.children;},
    setAttribute(name, value){this[name]=value;}, getAttribute(){return id+'-toggle';}
  });
  return elements.get(id);
}
const storage = new Map();
const context = vm.createContext({
  $, user:{id:'first'}, tradeJump:null, page:'trade', accountSignOutPending:false,
  localStorage:{getItem:key=>storage.get(key), setItem:(key,value)=>storage.set(key,value)}
});
vm.runInContext(section('let tradeActivity =', 'function clearTradeRequestCount') +
  section('let tradeSectionIntent =', 'function applyPage()') +
  section('function exchangeBanner(', 'function cardStatus('), context);

function count(expected) {
  for (const id of ['trade-request-count','my-trades-count']) {
    assert.equal($(id).hidden, !expected);
    assert.equal($(id).textContent, expected ? String(expected) : '');
  }
}
const sync = rows => context.syncTradeActivity(context.user.id, rows);
const old = {id:'old',status:'accepted',sent_by_me:true};
const incoming = {id:'request',status:'pending',can_accept:true};
const next = {...old,id:'next'};
const second = {...old,id:'other'};
(async () => {
  sync([old,{...next,status:'pending'}]);
  count(0);
  sync([old,next,second,incoming]);
  count(3);
  const offers = $('trade-mine-section-toggle');
  const trades = $('trade-exchange-section-toggle');
  await offers.onclick();
  count(3);
  const cards = [next,second].map(e=>({dataset:{exchangeId:e.id,exchangeStatus:e.status},closest(){return null;}}));
  $('trade-exchanges').children = cards;
  context.reviewTradeAcceptances(cards[0]);
  count(2);
  await trades.onclick();
  count(1);
  assert.equal(trades['aria-expanded'],'true');
  assert.equal(offers['aria-expanded'],'false');
  await trades.onclick();
  assert.equal(trades['aria-expanded'],'false');
  sync([next,second,{...incoming,status:'accepted',can_accept:false}]);
  count(0);
  context.user.id='other';
  sync([old]);
  count(0);
  assert.equal(storage.size,2);
  context.showTradeRequestCount(12);
  count(12);
  assert.equal(context.exchangeBanner({...next,my_status:'awaiting_invitation'}),'action');
  assert.equal(context.exchangeBanner({...next,other_status:'invitation_sent'}),'action');
  assert.equal(context.exchangeBanner({...next,assigned_card_id:'pdf',other_status:'ready_to_perform'}),'ready');
  assert.match(html,/class="trade-method"><option value="familysearch" selected>/);
  assert.match(html,/id="method-familysearch" value="familysearch" checked/);
  console.log('Trade counts, review, account isolation, invitation steps and PDF readiness passed');
})().catch(error=>{ console.error(error); process.exitCode=1; });

vm.runInContext(section('function describeCardTrade(', 'function syncCompletedBadge('),context);
for (const other_ordinance of ['Endowment','Initiatory']) {
  const pair={my_ordinance:'Endowment',other_ordinance};
  assert.equal(context.describeCardTrade({...pair,status:'accepted'}),'');
  assert.match(context.describeCardTrade({...pair,status:'pending'}),/Trade requested/);
}

