const assert = require('node:assert/strict');
const fs = require('node:fs');
const vm = require('node:vm');

const html = fs.readFileSync(process.argv[2], 'utf8');
const source = html.slice(html.indexOf('let alertsLoad ='), html.indexOf('let tradeLoad ='));
assert.match(html, /id="membership-alert-count" aria-hidden="true"/);
assert.match(html, /id="chat-alert-count" aria-hidden="true"/);
assert.match(html, /id="site-alert-announcement" role="status"/);

function element() {
  const attributes = new Map();
  return {
    textContent: '', children: [], dataset: {},
    getAttribute(name) { return attributes.get(name) ?? null; },
    setAttribute(name, value) { attributes.set(name, value); },
    removeAttribute(name) { attributes.delete(name); },
    append(...children) {
      children.forEach(child => { child.parent = this; });
      this.children.push(...children);
    },
    replaceChildren(...children) { this.children = children; },
    querySelector() { return this.open ? this : null; },
    contains(child) { return child === this; },
    remove() { this.parent.children = this.parent.children.filter(child => child !== this); },
  };
}

const elements = new Map();
const $ = id => {
  if (!elements.has(id)) elements.set(id, element());
  return elements.get(id);
};
const pending = [];
const context = vm.createContext({
  $, accountVersion: 1, user: {id:'fixture'}, recovering: false, page: 'messages',
  document: {createElement: element, addEventListener() {}},
  setInterval() {},
  check: result => result,
  db: {rpc: name => {
    assert.equal(name, 'get_temple_share_alerts');
    return new Promise(resolve => pending.push(resolve));
  }},
  addClaimChat(card, entry, userId) { card.thread = {id:entry.id, userId}; },
});
vm.runInContext(source, context);

const unread = {id:'fictional-thread', partner_name:'Fictional partner'};
(async () => {
  const opening = $('refresh-chat-alerts').onclick();
  pending.shift()({membership_requests: 2, unread_chats: [unread]});
  await opening;
  assert.equal($('membership-alert-count').textContent, '2');
  assert.equal($('chat-alert-count').textContent, '1');
  assert.equal($('settings-alert-button').getAttribute('aria-label'), 'Settings, 2 pending membership requests');
  assert.equal($('chat-alert-button').getAttribute('aria-label'), 'Private chats, 1 chat with new messages');
  assert.match($('site-alert-announcement').textContent, /2 pending membership requests\. 1 chat with new messages/);
  const [card] = $('chat-alert-list').children;
  assert.equal(card.children[0].textContent, 'Chat with Fictional partner');
  assert.deepEqual(card.thread, {id:'fictional-thread', userId:'fixture'});
  card.open = true;

  const reading = context.refreshAlerts();
  pending.shift()({membership_requests: 2, unread_chats: []});
  await reading;
  assert.equal($('chat-alert-count').hidden, true);
  assert.equal($('chat-alert-button').getAttribute('aria-label'), null);
  assert.equal($('chat-alert-list').children[0], card, 'A read alert must leave the open conversation in place');

  const another = {id:'another-thread', partner_name:'Second fictional partner'};
  const polling = context.refreshAlerts();
  pending.shift()({membership_requests: 2, unread_chats: [another]});
  await polling;
  assert.equal($('chat-alert-list').children.length, 2, 'A poll must add newly unread conversations');
  assert.equal($('chat-alert-list').children[0], card);
  const updated = $('refresh-chat-alerts').onclick();
  pending.shift()({membership_requests: 2, unread_chats: [another]});
  await updated;
  assert.equal($('chat-alert-list').children[0], card, 'A manual refresh must preserve an open conversation');

  card.open = false;
  const afterClosing = context.refreshAlerts();
  pending.shift()({membership_requests: 2, unread_chats: [another]});
  await afterClosing;
  assert.deepEqual($('chat-alert-list').children.map(child=>child.thread.id), ['another-thread']);

  const stale = $('refresh-chat-alerts').onclick();
  context.accountVersion++;
  context.clearAlerts();
  pending.shift()({membership_requests: 2, unread_chats: [unread]});
  await stale;
  assert.equal($('membership-alert-count').hidden, true);
  assert.equal($('settings-alert-button').getAttribute('aria-label'), null);
  assert.equal($('chat-alert-count').hidden, true);
  assert.equal($('chat-alert-list').children.length, 0);
  assert.equal($('site-alert-announcement').textContent, '');
  console.log('In-app alert counts, chat opening and account isolation passed');
})().catch(error => { console.error(error); process.exitCode = 1; });
