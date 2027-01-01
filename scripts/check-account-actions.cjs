const assert = require('node:assert/strict');
const fs = require('node:fs');
const vm = require('node:vm');

const html = fs.readFileSync(process.argv[2], 'utf8');
const handlers = html.slice(html.indexOf("$('request').onclick"), html.indexOf('function addClaimChat'));
const claimStart = html.search(/^if\s*\(!own\s*&&\s*!assigned\s*&&\s*r\.status\s*===\s*'available'/m);
const cardGuard = html.indexOf('const isCurrentCard', claimStart);
const claimEnd = cardGuard >= 0 ? cardGuard : html.indexOf("if(own&&r.sharing_method==='familysearch'", claimStart);
assert.ok(claimStart >= 0 && claimEnd > claimStart, 'Could not locate the rendered Claim action');
const claim = html.slice(claimStart, claimEnd);
const emailAction = html.match(/box\.append\(familySearchTools\(r\.id, [^;]+;/)[0];
const pdfStart = html.indexOf('if (showVolunteerDownload(r, own, assigned, page))');
const pdfAction = html.slice(pdfStart, html.indexOf("if (own && r.sharing_method === 'card' && r.status === 'draft')",pdfStart));
const tradeStart = html.indexOf("const request = document.createElement('button');",html.indexOf("function renderTradeOffers("));
const tradeAction = html.slice(tradeStart, html.indexOf('    addNew.onclick',tradeStart));
const deferred = () => {
  let resolve;
  const promise = new Promise(done => { resolve = done; });
  return {promise, resolve};
};

function prepare() {
  const status = [];
  const calls = [];
  const errors = [];
  const tabs = [], revoked = [];
  const nodes = {request: {disabled:false, hidden:false}, wardchoice: {value:'test-ward'}, refresh:{}};
  let refreshes = 0;
  const context = vm.createContext({
  accountSignOutPending:false, privateAccessVersion:1,
    page:'service', partners:new Map([['fictional-card',{partner_name:'Hope Shines'}]]), navigator:{}, Blob, saveNameCard(){calls.push({name:'save'});},
    window:{open(){const tab={closed:false,opener:{},document:{body:{}},location:{replace(url){tab.url=url;}},close(){tab.closed=true;}};tabs.push(tab);return tab;}}, TempleFeedback:{show(node,text){node.textContent=text;}},
    user:{id:'fictional'}, firstWardRequest:false, accountVersion:1, ordinanceLoad:1, pdfAccessVersion:1, $:id=>nodes[id],
    db:{rpc:(name,args)=>{calls.push({name,args}); return context.api();}},
    check:r=>{if (r.error) throw Error(r.error); return r;},
    ask:()=>context.confirm(), say:message=>status.push(message),
    run:async fn=>{try{await fn();}catch(error){errors.push(error.message);}},
    loadMembership:async()=>{refreshes++;}, loadOrdinances:async()=>{refreshes++;},
    loadFamilyTrades:async()=>{refreshes++;}, downloadCard:()=>{calls.push({name:'download'}); return context.api();},
    URL:{createObjectURL:()=> 'blob:fictional',revokeObjectURL(url){revoked.push(url);}}, setTimeout(){},
    document:{createTextNode:text=>text,createElement:(tag)=>{const node={style:{},dataset:{},classList:{add(){}},isConnected:true,alerts:[],children:[],
      focus(){},select(){},setAttribute(){},querySelector(){},append(...children){this.children.push(...children);},
      after(message){this.alerts.push(message);}}; if(tag==='input') context.latestConsent=node; return node;}},
    api:async()=>({}), confirm:async()=>true,
  });
  vm.runInContext(handlers + html.slice(html.indexOf('async function isPlausiblePdf('),html.indexOf('async function uploadCard(')) + html.slice(html.indexOf('const activeCardUrls ='),html.indexOf('function saveNameCard(')) + html.slice(html.indexOf('function familySearchTools('),html.indexOf('function ordinanceBanner(')), context);
  function action() {
    let button;
    context.action({append:value=>{button=value;}}, 'Approve', 'review_membership', {}, context.loadMembership, 'Confirm?');
    return button;
  }
  function claimAction(sharingMethod) {
    const render = vm.runInContext('(r, box, own, assigned) => {const methodLabel=document.createElement("p");' + claim + '}', context);
    const box = context.document.createElement('div');
    context.latestConsent = undefined;
    render({id:'fictional-card', status:'available', sharing_method:sharingMethod}, box, false, false);
    const last=box.children.at(-1); const button=typeof last.onclick==='function'?last:last.children.at(-1); return {button, consent:context.latestConsent};
  }
  function privateAction(kind) {
    const source = kind === 'pdf' ? pdfAction : emailAction;
    const render = vm.runInContext(`(r,box,own,assigned,uid,request) => {
      ${cardGuard >= 0 ? "const isCurrentCard = () => user?.id === uid && request === ordinanceLoad && box.isConnected;" : ''}
      ${source}
    }`, context);
    const box = context.document.createElement('div');
    const r = kind === 'pdf' ? {sharing_method:'card', status:'ready_to_perform'} :
      {sharing_method:'familysearch', status:'awaiting_invitation'};
    render({...r,id:'fictional-card',deceased_name:'Fictional name'}, box, kind==='email', kind==='pdf', 'fictional', 1);
    if(kind==='email') {
      const [title,note,first,button,output,second,open,guide,last] = box.children[0].children;
      const [summary,directions] = guide.children;
      const [list,help] = directions.children;
      assert.equal(title.textContent,'Share with Hope Shines');
      assert.match(note.textContent,/Do not select a real name or send an invitation/);
      assert.match(first.textContent,/Copy/);
      assert.match(second.textContent,/Share the name/);
      assert.match(last.textContent,/Return here/);
      assert.equal(summary.textContent,'How do I share a name?');
      assert.match(list.children[0].textContent,/My Reservations/);
      assert.match(list.children[2].textContent,/Share with Individual/);
      assert.match(list.children[3].textContent,/tap Send/);
      assert.doesNotMatch([first,second,last,...list.children].map(el=>el.textContent).join(' '),/pilot|test name|simulat|stop before/i);
      assert.equal(open.href,'https://www.familysearch.org/en/temple/reservations');
      assert.equal(help.textContent,'FamilySearch help');
      return {button,output};
    }
    return {box, button:box.children[0].children[0], view:box.children[0].children[1]};
  }
  function requestTrade() {
    const render = vm.runInContext('(box, label, select, offer) => {const needConsent=true;' + tradeAction + 'return request;}', context);
    const box = context.document.createElement('div');
    return render(box, {}, {value:'my-card'}, {id:'other-card'});
  }
  return {context, nodes, status, calls, errors, tabs, revoked, action, claimAction, privateAction, requestTrade, refreshes:()=>refreshes};
}

(async()=>{
  let fixture = prepare();
  let pending = deferred();
  fixture.context.confirm = ()=>pending.promise;
  let button = fixture.action();
  let click = button.onclick();
  fixture.context.accountVersion++;
  pending.resolve(true);
  await click;
  assert.equal(fixture.calls.length, 0, 'A confirmation from an old account must not send a write');

  fixture = prepare();
  pending = deferred();
  fixture.context.confirm = ()=>pending.promise;
  button = fixture.action();
  click = button.onclick();
  button.isConnected = false;
  pending.resolve(true);
  await click;
  assert.equal(fixture.calls.length, 0, 'A removed action must not send a write');

  for (const response of [{}, {error:'old account failure'}]) {
    for (const name of ['request','action']) {
      fixture = prepare();
      pending = deferred();
      fixture.context.api = ()=>pending.promise;
      button = name==='request' ? fixture.nodes.request : fixture.action();
      click = button.onclick();
      await new Promise(setImmediate);
      assert.equal(fixture.calls.length, 1);
      fixture.context.accountVersion++;
      pending.resolve(response);
      await click;
      assert.equal(fixture.refreshes(), 0);
      assert.deepEqual(fixture.status, []);
      assert.deepEqual(fixture.errors, []);
    }
  }

  fixture = prepare();
  await fixture.nodes.request.onclick();
  await fixture.action().onclick();
  assert.deepEqual(fixture.status, ['Membership requested.', 'Approve — successful.']);
  assert.equal(fixture.refreshes(), 2);
  fixture.context.api = async()=>({error:'Current action failed'});
  button = fixture.action();
  await button.onclick();
  assert.deepEqual(button.alerts.map(alert=>alert.textContent), ['Current action failed']);
  assert.equal(button.disabled, false);
  assert.deepEqual(fixture.errors, ['Current action failed']);

  fixture = prepare();
  pending = deferred();
  let renderedClaim = fixture.claimAction('familysearch');
  fixture.context.accountVersion++;
  await renderedClaim.button.onclick();
  assert.equal(fixture.calls.length, 0, 'A Claim action from an old account must not write');

  fixture = prepare();
  for (const [method, consent] of [['familysearch',true], ['familysearch',false], ['card',false]]) {
    renderedClaim = fixture.claimAction(method);
    if (method === 'familysearch') assert.ok(renderedClaim.consent, 'FamilySearch claim exposes a consent control');
    if (renderedClaim.consent) renderedClaim.consent.checked = consent;
    await renderedClaim.button.onclick();
    assert.equal(fixture.calls.at(-1).name, 'claim_ordinance');
    assert.equal(fixture.calls.at(-1).args.p_contact_consent, consent);
  }
  assert.equal(fixture.refreshes(), 3);

  for (const kind of ['email','pdf']) {
    fixture = prepare();
    let read = fixture.privateAction(kind);
    fixture.context.ordinanceLoad++;
    await read.button.onclick();
    assert.equal(fixture.calls.length, 0, 'A private read from a replaced list must not start');

    fixture = prepare();
    pending = deferred();
    fixture.context.api = ()=>pending.promise;
    read = fixture.privateAction(kind);
    click = read.button.onclick();
    fixture.context.ordinanceLoad++;
    pending.resolve(kind==='pdf' ? null : {error:'Stale email request'});
    await click;
    assert.deepEqual(fixture.errors, []);
    assert.deepEqual(fixture.status, []);
  }

  fixture = prepare();
  fixture.context.api = async()=> 'member@example.invalid';
  const email = fixture.privateAction('email');
  assert.equal(email.button.textContent, 'Copy Email Address');
  await email.button.onclick();
  assert.equal(email.output.children[0].value,'member@example.invalid');
  fixture.context.api = async()=> new Blob(['%PDF-1.4\nfixture'],{type:'application/pdf'});
  await fixture.privateAction('pdf').button.onclick();
  assert.match(fixture.status.at(-1), /Download requested/);

  fixture = prepare();
  fixture.context.api = async()=>new Blob(['%PDF-1.4\nfictional PDF'],{type:'application/pdf'});
  let pdf = fixture.privateAction('pdf');
  assert.equal(pdf.button.textContent,'Download Card');
  assert.equal(pdf.view.textContent,'View / Print Card');
  await pdf.view.onclick();
  assert.equal(fixture.tabs.length,1);
  assert.equal(fixture.tabs[0].opener,null);
  assert.equal(fixture.tabs[0].url,'blob:fictional');
  assert.deepEqual(fixture.calls.map(c=>c.name),['download','save']);
  assert.match(fixture.status.at(-1),/Download requested.*Card opened/);
  fixture.context.clearPdfLinks();
  assert.equal(fixture.tabs[0].closed,true);
  assert.deepEqual(fixture.revoked,['blob:fictional']);

  fixture = prepare();
  fixture.context.window.open = ()=>null;
  fixture.context.api = async()=>new Blob(['%PDF-1.4\nfictional PDF'],{type:'application/pdf'});
  await fixture.privateAction('pdf').view.onclick();
  assert.match(fixture.status.at(-1),/Download requested.*blocked the preview/);
  assert.deepEqual(fixture.calls.map(c=>c.name),['download','save']);
  assert.deepEqual(fixture.errors,[]);

  fixture = prepare();
  pending = deferred();
  fixture.context.api = ()=>pending.promise;
  pdf = fixture.privateAction('pdf');
  click = pdf.view.onclick();
  assert.equal(fixture.tabs.length,1,'Preview opens before asynchronous request');
  fixture.context.clearPdfLinks();
  pending.resolve(new Blob(['%PDF-1.4\nfictional PDF'],{type:'application/pdf'}));
  await click;
  assert.equal(fixture.tabs[0].closed,true);
  assert.equal(fixture.tabs[0].url,undefined);
  assert.deepEqual(fixture.errors,[]);
  assert.deepEqual(fixture.status,[]);

  fixture = prepare();
  fixture.context.api = async()=>null;
  await fixture.privateAction('pdf').view.onclick();
  assert.match(fixture.errors[0],/no longer available/);
  assert.equal(fixture.tabs[0].closed,true);


  fixture = prepare();
  pending = deferred();
  fixture.context.api = ()=>pending.promise;
  click = fixture.requestTrade().onclick();
  await new Promise(setImmediate);
  assert.equal(fixture.calls[0].name,'request_name_exchange');
  fixture.context.accountVersion++;
  pending.resolve({error:'Stale trade response'});
  await click;
  assert.deepEqual(fixture.errors, []);
  assert.equal(fixture.refreshes(),0);
  const staleTrade = fixture.requestTrade();
  fixture.context.accountVersion++;
  await staleTrade.onclick();
  assert.equal(fixture.calls.length,1);
  console.log('Same-account actions, stale confirmations and results, and current errors passed');
})().catch(error=>{console.error(error);process.exitCode=1;});


