const assert = require('node:assert/strict');
const fs = require('node:fs');
const vm = require('node:vm');

const html = fs.readFileSync(process.argv[2], 'utf8');
const source = html.slice(html.indexOf('const unreadCardChats ='), html.indexOf('function cardDetails(')) + html.slice(html.indexOf('function addClaimChat('), html.indexOf('const confirmCardReturn'));

class Element {
  constructor() {
    this.dataset = {}; this.style = {}; this.children = [];
    this.scrollTop = 0;
    this.clientHeight = 100;
    this.isConnected = true;
    this.listeners = {}; this.classList = {add(){},remove(){}};
  }
  get scrollHeight() { return this.children.length * 64; }
  closest() { return null; }
  querySelector() { return null; }
  focus() {}
  scrollIntoView() {}
  setAttribute(name, value) { (this.attributes ||= {})[name] = value; }
  addEventListener(name, listener) { this.listeners[name] = listener; }
  append(...children) { this.children.push(...children); }
  replaceChildren(...children) { this.children = children; }
}

const message = id => ({id, mine:false, is_gratitude:false, created_at:'2026-11-30T23:00:00Z', message:'Fictional ' + id});
const conversation = (...messages) => ({claim_id:'fictional-thread', partner_name:'Fictional member', partner_ward:'Fictional Ward', can_write:true,
  can_thank:false, messages:messages.map(message)});
let result = conversation(1, 2, 3);
let send = async () => ({});
let poll;
const readCalls = [];
const context = vm.createContext({
  accountSignOutPending:false, privateAccessVersion:1,
  crypto:require("node:crypto").webcrypto, setTimeout(){},
  user:{id:'fixture'}, db:{rpc:async (name,args)=>{
    if(name==='send_claim_chat_once') return send(args);
    if(name==='mark_temple_share_chat_read') {
      readCalls.push([...args.p_message_ids]);
      return {};
    }
    return result;
  }},
  check:response=>{if(response?.error) throw Error(response.error); return response;},
  syncCompletedBadge(){},
  document:{querySelectorAll:sel=>sel==='.card-chat-badge'?[badge]:[],createElement:()=>new Element(), createTextNode:text=>text}, setInterval(fn, ms){ assert.equal(ms,5000); poll=fn; return 1; }, clearInterval(){poll=null;}, refreshAlerts(){},
});
vm.runInContext(source, context);
const card = new Element();
card.dataset.conversationId = 'fictional-card';
context.addClaimChat(card, {id:'fictional-card'}, 'fixture');
const details = card.children[0];
const history = details.children.find(child=>child.className==='chat-history');
const refresh = (details.children.find(child=>child.className==='chat-controls')?.children || details.children).find(child=>/^Retry$/i.test(child.textContent));
const badge = details.children[0].children.find(child=>child.className==='card-chat-badge');
assert.equal(badge.textContent, 'New Message');
assert.equal(badge.hidden, true);
context.syncCardChatAlerts([{id:'fictional-card'}]);
assert.equal(badge.hidden, false, 'An unread chat shows a badge in the closed inbox card');
assert.deepEqual(readCalls, [], 'Listing a chat must not mark messages read');
details.open = true;

(async () => {
  details.ontoggle();
  await new Promise(setImmediate);
  assert.equal(refresh.hidden, true);
  const recipientHeader = details.children.find(child=>child.className==='conversation-header');
  const chatForms = details.children.filter(child=>typeof child.onsubmit==='function');
  const thankYouInput = chatForms[0].children[0].children[0];
  const messageInput = chatForms[1].children[0].children[0];
  assert.equal(recipientHeader.children[0].children[0].textContent, "You're chatting with Fictional member");
  assert.equal(recipientHeader.children[0].children[1].textContent, "Fictional Ward");
  assert.equal(recipientHeader.children[0].children[1].hidden, false);
  assert.equal(messageInput.placeholder, 'Type a message to Fictional member…');
  assert.equal(messageInput.attributes['aria-label'], 'Message to Fictional member');
  assert.equal(thankYouInput.placeholder, 'Write a thank-you to Fictional member…');
  assert.equal(history.scrollTop, history.scrollHeight, 'An opened conversation starts at the latest message');
  assert.deepEqual(readCalls, [[1, 2, 3]]);
  context.syncCardChatAlerts([]);
  assert.equal(badge.hidden, true, 'A confirmed read clears the badge');
  context.syncCardChatAlerts([{id:'other'}]);
  assert.equal(badge.hidden, true, 'A different conversation stays independent');
  const firstMessage = history.children[0];
  history.scrollTop = 8;
  result = conversation(1, 2, 3, 4);
  poll();
  await new Promise(setImmediate);
  assert.equal(history.scrollTop, 8, 'New messages must respect the reading position');
  assert.equal(history.children[0], firstMessage, 'Previously rendered messages must stay in place');
  assert.equal(history.children.at(-1).children[1].textContent, 'Fictional 4');
  assert.deepEqual(readCalls, [[1, 2, 3]], 'New messages remain unread while older messages are in view');

  history.scrollTop = history.scrollHeight - history.clientHeight;
  result = conversation(1, 2, 3, 4, 5);
  await refresh.onclick();
  assert.equal(history.scrollTop, history.scrollHeight, 'At the bottom, follow the latest reply');
  assert.equal(history.children[0], firstMessage);
  assert.deepEqual(readCalls, [[1, 2, 3], [4, 5]]);

  context.document.hidden = true;
  result = conversation(1, 2, 3, 4, 5, 6);
  await refresh.onclick();
  await history.listeners.scroll();
  assert.deepEqual(readCalls, [[1, 2, 3], [4, 5]], 'A hidden tab leaves a new message unread');
  context.document.hidden = false;
  await refresh.onclick();
  assert.deepEqual(readCalls, [[1, 2, 3], [4, 5], [6]]);

  result = conversation(4, 5);
  await refresh.onclick();
  assert.equal(history.children.length, 2, 'Replaced history must remove old messages');
  assert.equal(history.children[0].children[1].textContent, 'Fictional 4');
  result = null;
  await refresh.onclick();
  assert.equal(history.children.length, 0, 'Unavailable chat must clear previously visible messages');
  assert.equal(recipientHeader.children[0].children[0].textContent, 'Conversation');
  assert.equal(recipientHeader.children[0].children[1].textContent, '');
  assert.equal(recipientHeader.children[0].children[1].hidden, true);
  assert.equal(messageInput.placeholder, 'Type a message…', 'Unavailable chat must not retain the previous recipient');
  assert.equal(messageInput.attributes['aria-label'], 'Message');

  result = {...conversation(5),can_thank:true};
  await refresh.onclick();
  assert.equal(messageInput.placeholder, 'Type a message to Fictional member…');
  const forms = details.children.filter(child=>typeof child.onsubmit==='function');
  const [thankYouForm, messageForm] = forms;
  const composer = form=>({input:form.children[0].children[0],submit:()=>form.onsubmit({preventDefault(){}})});
  const regular = composer(messageForm);
  const thankYou = composer(thankYouForm);
  let resolveSend;
  send = args=>{
    assert.equal(args.p_message,'Fictional first draft');
    return new Promise(resolve=>{resolveSend=resolve;});
  };
  regular.input.value = '  Fictional first draft  ';
  const sending = regular.submit();
  regular.input.value = 'Fictional follow-up';
  resolveSend({});
  await sending;
  assert.equal(regular.input.value, 'Fictional follow-up', 'A completed send must keep new text');

  send = args=>{
    assert.equal(args.p_is_gratitude,true);
    return new Promise(resolve=>{resolveSend=resolve;});
  };
  thankYou.input.value = 'Fictional thank-you';
  const mode = details.children.find(child=>child.className==='chat-thanks').children[0];
  mode.checked = true;
  mode.onchange();
  assert.equal(messageForm.hidden, true);
  assert.equal(thankYouForm.hidden, false);
  const sendingThanks = thankYou.submit();
  details.open = false;
  resolveSend({});
  await sendingThanks;
  assert.equal(thankYou.input.value, '', 'A sent draft must clear even when its conversation is closed');

  details.open = true;
  send = async()=>({error:'Fictional service failure'});
  thankYou.input.value = 'Fictional retry';
  await thankYou.submit();
  assert.equal(thankYou.input.value,'Fictional retry', 'A failed send must keep the draft');
  const header = details.children.find(child=>child.className==='conversation-header');
  const close = header.children.find(child=>child.className==='chat-close-top');
  assert.equal(close.textContent, '×');
  close.onclick();
  assert.equal(details.open, false);
  assert.equal(poll, null);
  assert.equal(details.children[0].children[0].textContent, 'Chat');
  console.log('Chat reading position, inaccessible history and draft handling passed');
})().catch(error=>{console.error(error);process.exitCode=1;});


