const assert = require('node:assert/strict');
const fs = require('node:fs');
const vm = require('node:vm');

const html = fs.readFileSync(process.argv[2], 'utf8');
const source = html.slice(html.indexOf('function addClaimChat('), html.indexOf('const confirmCardReturn'));

class Element {
  constructor() {
    this.children = [];
    this.scrollTop = 0;
    this.clientHeight = 100;
    this.isConnected = true;
  }
  get scrollHeight() { return this.children.length * 64; }
  setAttribute() {}
  append(...children) { this.children.push(...children); }
  replaceChildren(...children) { this.children = children; }
}

const message = id => ({id, mine:false, is_gratitude:false, created_at:'2026-11-30T23:00:00Z', message:'Fictional ' + id});
const conversation = (...messages) => ({claim_id:'fictional-thread', partner_name:'Fictional member', can_write:true,
  can_thank:false, messages:messages.map(message)});
let result = conversation(1, 2, 3);
const context = vm.createContext({
  user:{id:'fixture'}, db:{rpc:async()=>result}, check:response=>response,
  document:{createElement:()=>new Element(), createTextNode:text=>text}, setInterval(){}, clearInterval(){},
});
vm.runInContext(source, context);
const card = new Element();
context.addClaimChat(card, {id:'fictional-card'}, 'fixture');
const details = card.children[0];
const history = details.children.find(child=>child.className==='chat-history');
const refresh = details.children.find(child=>child.textContent==='Refresh chat');
details.open = true;

(async () => {
  await refresh.onclick();
  assert.equal(history.scrollTop, history.scrollHeight, 'An opened conversation starts at the latest message');
  const firstMessage = history.children[0];
  history.scrollTop = 8;
  result = conversation(1, 2, 3, 4);
  await refresh.onclick();
  assert.equal(history.scrollTop, 8, 'New messages must respect the reading position');
  assert.equal(history.children[0], firstMessage, 'Previously rendered messages must stay in place');
  assert.equal(history.children.at(-1).children[1].textContent, 'Fictional 4');

  history.scrollTop = history.scrollHeight - history.clientHeight;
  result = conversation(1, 2, 3, 4, 5);
  await refresh.onclick();
  assert.equal(history.scrollTop, history.scrollHeight, 'At the bottom, follow the latest reply');
  assert.equal(history.children[0], firstMessage);

  result = conversation(4, 5);
  await refresh.onclick();
  assert.equal(history.children.length, 2, 'Replaced history must remove old messages');
  assert.equal(history.children[0].children[1].textContent, 'Fictional 4');
  result = null;
  await refresh.onclick();
  assert.equal(history.children.length, 0, 'Unavailable chat must clear previously visible messages');
  console.log('Private chat preserves reading position, follows replies at the bottom, and clears inaccessible history');
})().catch(error=>{console.error(error);process.exitCode=1;});
