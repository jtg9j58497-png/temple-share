'use strict';
const assert = require('node:assert/strict');
const fs = require('node:fs');
const vm = require('node:vm');
const html = fs.readFileSync(process.argv[2], 'utf8');
function extract(start,end) {
  const a=html.indexOf(start), b=html.indexOf(end,a);
  assert(a>=0&&b>a,start);return html.slice(a,b);
}
const source=extract('function openPhoneAlert()','const email=')+
  extract('function clearTradeLists()','function clearTradeAccount()')+
  extract('function setTradeBrowse(active)','$(\'trade-results-back\').onclick')+
  extract('async function loadFamilyTrades(','function applyPage()')+
  extract('function go(p,',"$('open-membership-settings').onclick");
const trade='trade-exchange-section', offered='trade-mine-section';
function fixture() {
  const elements=new Map(), jobs=[], reviews=[], focused=[], calls=[];
  const $=id=>{
    if(!elements.has(id)){
      const el={hidden:true,disabled:false,children:[],value:'',classList:{toggle(){}},
        setAttribute(k,v){this[k]=v;},getAttribute(k){return id+'-toggle';},
        focus(){focused.push(id);},scrollIntoView(){},replaceChildren(...xs){this.children=xs;},
        querySelector(){return $(id===trade?'trade-exchanges':'trade-mine');},querySelectorAll(){return this.children;},
        get childElementCount(){return this.children.length;},
        removeAttribute(){}};
      elements.set(id,el);
    }
    return elements.get(id);
  };
  let response;
  const target={dataset:{exchangeId:'fictional-trade',exchangeStatus:'accepted'},querySelector(){return null;},closest(){return null;},scrollIntoView(){focused.push('specific-card');}};
  const data={wards:[],my_offers:[{id:'fictional-offer'}],exchanges:[{id:'fictional-trade',status:'accepted',my_card_id:'fictional-offer'}]};
  const c=vm.createContext({$,user:{id:'fictional-user'},page:'home',recovering:false,accountSignOutPending:false,busy:false,tradeBusy:false,
    tradeLoad:0,tradeRequestLoad:0,privateAccessVersion:0,ordinanceLoad:0,alertListLoad:0,
    tradeJump:null,tradeListStale:false,alertChat:null,alertDestination:null,alertItem:null,
    alertUrl:new URL('https://test.invalid/'),history:{replaceState(){}},Option:function(label,value){this.label=label;this.value=value;},
    TempleFeedback:{clearAll(){}},cancelConfirmations(){},clearPdfLinks(){},clearShareSuccess(){},
    resetServeChoices(){},closeSettingsGroups(){},applyPage(){},focusPageHeading(){},
    refreshPrivateOfferCount(){},refreshSharedInvitationCount(){},loadSharingAccess(){},
    window:{scrollTo(){}},run(fn){jobs.push(fn());},check:x=>x,
    db:{rpc(){calls.push('load');return response||Promise.resolve(data);}},loadCardRelationships:async()=>new Map(),readCardArchivePreferences:async()=>null,
    renderTradeOffers(){ $('trade-exchanges').replaceChildren(target);$('trade-mine').replaceChildren({});c.updateTradeManagementAvailability(true);},
    syncTradeActivity(){},reviewTradeAcceptances(card){reviews.push(card?.dataset.exchangeId||'list');}
  });
  vm.runInContext(source,c);
  return {c,$,jobs,reviews,focused,calls,data,target,wait:()=>Promise.all(jobs.splice(0)),hold(){let resolve;response=new Promise(r=>resolve=r);return ()=>{response=null;resolve(data);};}};
}
function view(f,t,o){
  assert.equal(f.$(trade).hidden,!t,'My Trades visibility');
  assert.equal(f.$(offered).hidden,!o,'My Offered Cards visibility');
  assert.equal(f.$(trade+'-toggle')['aria-expanded'],String(t));
  assert.equal(f.$(offered+'-toggle')['aria-expanded'],String(o));
}
(async()=>{
  const f=fixture(),{c,$}=f;
  c.tradeJump='stale-old-alert';c.go('trade');await f.wait();view(f,false,false);
  assert.equal(f.reviews.length,0,'No acceptances acknowledged on entry');
  assert.equal($('trade-exchanges').children.length,1,'Cards loaded but hidden');
  await $(trade+'-toggle').onclick();view(f,true,false);
  await $(offered+'-toggle').onclick();view(f,false,true);
  await $(offered+'-toggle').onclick();view(f,false,false);
  await $(trade+'-toggle').onclick();c.go('home');c.go('trade');await f.wait();view(f,false,false);
  await $(trade+'-toggle').onclick();c.setTradeBrowse(true);c.setTradeBrowse(false);view(f,false,false);
  c.alertDestination='trade';c.alertItem='fictional-trade';c.openPhoneAlert();await f.wait();view(f,true,false);
  assert.equal(f.reviews.at(-1),'fictional-trade');assert(f.focused.includes('specific-card'));
  c.alertDestination='trade';c.alertItem=null;c.openPhoneAlert();await f.wait();view(f,false,false);
  c.alertDestination='trade';c.alertItem='absent-card';c.openPhoneAlert();await f.wait();view(f,false,false);
  c.tradeListStale=true;const release=f.hold();const delayed=$(trade+'-toggle').onclick();
  await $(offered+'-toggle').onclick();view(f,false,true);
  release();await delayed;view(f,false,true);
  c.tradeListStale=true;const release2=f.hold();const delayed2=$(trade+'-toggle').onclick();
  c.go('home');release2();await delayed2;view(f,false,false);
  console.log('PASS collapsed entry, exclusive choices, re-entry, browse return, exact notifications, generic/absent alerts and stale selection');
})().catch(e=>{console.error(e);process.exitCode=1;});
