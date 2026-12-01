const assert = require('node:assert/strict');
const fs = require('node:fs');
const vm = require('node:vm');

const html = fs.readFileSync(process.argv[2], 'utf8');
const handlers = html.slice(html.indexOf("$('request').onclick"), html.indexOf('function addClaimChat'));
const deferred = () => {
  let resolve;
  const promise = new Promise(done => { resolve = done; });
  return {promise, resolve};
};

function prepare() {
  const status = [];
  const calls = [];
  const errors = [];
  const nodes = {request: {disabled:false, hidden:false}, wardchoice: {value:'test-ward'}, refresh:{}};
  let refreshes = 0;
  const context = vm.createContext({
    user:{id:'fictional'}, accountVersion:1, $:id=>nodes[id],
    db:{rpc:(name,args)=>{calls.push({name,args}); return context.api();}},
    check:r=>{if (r.error) throw Error(r.error); return r;},
    ask:()=>context.confirm(), say:message=>status.push(message),
    run:async fn=>{try{await fn();}catch(error){errors.push(error.message);}},
    loadMembership:async()=>{refreshes++;},
    document:{createElement:()=>({style:{},isConnected:true,alerts:[],setAttribute(){},
      after(message){this.alerts.push(message.textContent);}})},
    api:async()=>({}), confirm:async()=>true,
  });
  vm.runInContext(handlers, context);
  function action() {
    let button;
    context.action({append:value=>{button=value;}}, 'Approve', 'review_membership', {}, context.loadMembership, 'Confirm?');
    return button;
  }
  return {context, nodes, status, calls, errors, action, refreshes:()=>refreshes};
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
  assert.deepEqual(button.alerts, ['Current action failed']);
  assert.equal(button.disabled, false);
  assert.deepEqual(fixture.errors, ['Current action failed']);
  console.log('Same-account actions, stale confirmations and results, and current errors passed');
})().catch(error=>{console.error(error);process.exitCode=1;});
