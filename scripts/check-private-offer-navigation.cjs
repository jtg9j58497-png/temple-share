const assert = require('node:assert/strict');
const fs = require('node:fs');
const vm = require('node:vm');
const html = fs.readFileSync(process.argv[2], 'utf8');
const extract = (start, end) => html.slice(html.indexOf(start), html.indexOf(end, html.indexOf(start)));
const source = extract('function openPhoneAlert()', 'const email=') +
  extract('function go(p,', "$('open-membership-settings').onclick") +
  extract("$('serve-private-offers').onclick =", "$('serve-ward-choice').onchange");
function fixture(offers) {
  const events = [], elements = new Map(), tasks = [];
  const $ = id => {
    if (!elements.has(id)) elements.set(id, {
      hidden: id === 'serve-load-error' || (id === 'private-offers-banner' && !offers),
      replaceChildren(){}, focus(){events.push('focus:'+id);},
      scrollIntoView(){events.push('scroll:'+id);}, querySelector(){return $('results-title');}
    });
    return elements.get(id);
  };
  const c = vm.createContext({
    $, page:'home', user:{id:'recipient'}, recovering:false, busy:false, tradeBusy:false,
    ordinanceLoad:0, tradeLoad:0, alertListLoad:0, alertChat:null, alertDestination:'private-offers',
    alertItem:null, servePool:'', serveMode:'', servePoolWard:'', randomServeCard:'',
    serveChoicesLoading:false, TempleFeedback:{clearAll(){}}, cancelConfirmations(){},
    clearPdfLinks(){}, clearTradeLists(){}, setTradeBrowse(){}, applyPage(){},
    resetServeChoices(){c.servePool=''; c.serveMode='';},
    focusPageHeading(){}, refreshPrivateOfferCount(){}, refreshSharedInvitationCount(){},
    loadSharingAccess(){}, loadOrdinances(){c.ordinanceLoad++;return Promise.resolve();},
    run(fn){const task=fn(); tasks.push(task); return task;},
    acknowledgePrivateOffers(){events.push('ack');}, renderServeResults(){},
    window:{scrollTo(){events.push('top');}}, matchMedia(){return {matches:true};},
    alertUrl:new URL('https://example.com/?alert=private-offers'), history:{replaceState(){}},
  });
  vm.runInContext(source,c);
  return {c,events,tasks,$};
}
(async()=>{
  for (const entry of ['push','nav']) {
    const {c,events,tasks,$}=fixture(true);
    if(entry==='push') c.openPhoneAlert(); else c.go('serve');
    await Promise.all(tasks);
    assert.equal(c.page,'serve');
    assert.equal(c.servePool,'');
    assert.equal(c.serveMode,'');
    assert.deepEqual(events,['top','focus:serve-private-offers','scroll:serve-private-offers']);
    await $('serve-private-offers').onclick();
    assert.equal(c.servePool,'private');
    assert.equal(c.serveMode,'browse');
    assert.deepEqual(events.slice(-3),['ack','focus:results-title','scroll:results-title']);
  }
  const {c,events,tasks}=fixture(false);
  c.openPhoneAlert(); await Promise.all(tasks);
  assert.deepEqual(events,['top']);
  const stale=fixture(true); stale.c.openPhoneAlert(); stale.c.go('home'); await Promise.all(stale.tasks);
  assert(!stale.events.includes('scroll:serve-private-offers'));
  console.log('PASS private offer banner is shown before review, from menu and phone notification');
})().catch(error=>{console.error(error);process.exitCode=1;});
