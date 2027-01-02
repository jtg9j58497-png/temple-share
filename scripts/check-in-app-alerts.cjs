const assert = require('node:assert/strict');
const fs = require('node:fs');
const vm = require('node:vm');

const html = fs.readFileSync(process.argv[2], 'utf8');
const badges = [];
const inboxControls = [];
const source = html.slice(html.indexOf('const unreadCardChats ='), html.indexOf('function cardDetails(')) + html.slice(html.indexOf('let alertsLoad ='), html.indexOf('let tradeLoad =')) + html.slice(html.indexOf('async function loadCardPartners('), html.indexOf('function addTradeReviewHint('));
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
    insertBefore(child, before) { this.children = this.children.filter(item => item !== child); const i = this.children.indexOf(before); this.children.splice(i < 0 ? this.children.length : i, 0, child); child.parent = this; },
    prepend(child) {
      this.children = [child, ...this.children.filter(item => item !== child)];
      child.parent = this;
    },
    replaceChildren(...children) { this.children = children; },
    querySelectorAll() { return []; },
    querySelector(selector) {
      if (selector === 'details.claim-chat') return this.details || null;
      if (selector === 'summary') return this.summary || null;
      return this.open ? this : null;
    },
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
  accountSignOutPending:false, privateAccessVersion:1,
  $, accountVersion: 1, user: {id:'fixture'}, recovering: false, page: 'messages',
  alertChat:null, syncCompletedBadge(){},
  document: {querySelectorAll: s => s === ".card-chat-badge" ? badges : s === '.chat-inbox-control' ? inboxControls : [], createElement: element, addEventListener() {}},
  setInterval() {},
  check: result => result,
  db: {rpc: (name, args) => {
    if (name === 'list_card_partner_labels') {
      assert.equal(args.p_card_ids[0], 'fixture-card');
      return Promise.resolve([{card_id:'fixture-card',partner_name:'Fictional partner',partner_ward:'Fictional Ward'}]);
    }
    assert.equal(name, 'get_temple_share_alerts');
    return new Promise(resolve => pending.push(resolve));
  }},
  addClaimChat(card, entry, userId, badgeContainer) {
    assert.equal(badgeContainer, card.children[0], 'The inbox badge belongs in the heading, not inside the chat');
    card.thread = {id:entry.id, userId};
    card.details = element();
    card.details.open = false;
    card.details.summary = {focus(){this.focused=true;},scrollIntoView(){this.scrolled=true;}};
  },
});
vm.runInContext(source, context);

for (const id of ['fictional-thread','another-thread','fictional-thread']) {
  context.addChatBadge({append: badge => badges.push(badge)}, {dataset:{cardChat:id}});
}
function checkBadges(expected) {
  assert.deepEqual(badges.map(badge => !badge.hidden), expected);
  for (const badge of badges) assert.equal(badge.textContent, 'New Message');
}
const unread = {id:'fictional-thread', partner_name:'Fictional partner', partner_ward:'Fictional Ward'};
const control = {dataset:{inboxChat:unread.id},children:[{textContent:''}],classList:{toggle(name,active){assert.equal(name,'chat-unread');control.unread=active;}}};
inboxControls.push(control);
context.syncInboxChatControl(control);
assert.equal(control.children[0].textContent,'Chat');
(async () => {
  const labels = await context.loadCardPartners(['fixture-card']);
  assert.equal((await context.loadCardPartners([])).size, 0);
  const fixture = element();
  context.showCardPartner(fixture, 'Shared by', labels.get('fixture-card'));
  assert.equal(fixture.children[0].children[0].textContent, 'Shared by Fictional partner');
  assert.equal(fixture.children[0].children[1].textContent, 'Fictional Ward');
  assert.equal(fixture.children[0].children[1].hidden, false);
  const relationshipCard = element();
  context.showCardRelationship(relationshipCard, '  aunt  ', 'Doug D.’s');
  assert.equal(relationshipCard.children[0].textContent, 'Doug D.’s Aunt');
  assert.equal(relationshipCard.children[0].className, 'card-relationship');
  context.showCardRelationship(relationshipCard, 'my great-grandfather');
  assert.equal(relationshipCard.children[1].textContent, 'Your Great-grandfather');
  for (const missing of ['', '  ', null, undefined]) context.showCardRelationship(relationshipCard, missing);
  assert.equal(relationshipCard.children.length, 2, 'Do not render an empty relationship');
  context.showCardPartner(fixture, 'Accepted by', null);
  assert.equal(fixture.children[1].children[1].hidden, true);
  checkBadges([false,false,false]);
  context.alertChat = unread.id;
  const both = context.refreshAlerts();
  pending.shift()({membership_requests:0,unread_chats:[{id:'another-thread'},unread]});
  await both;
  checkBadges([true,true,true]);
  assert.equal($('chat-alert-count').textContent, '2');
  assert.equal(control.children[0].textContent,'Read New Message');
  assert.equal(control.unread,true);
  const notified = $('chat-alert-list').children[0];
  assert.equal(notified.thread.id, 'another-thread', 'The newest unread chat stays first');
  const target = $('chat-alert-list').children.find(card=>card.thread.id===unread.id);
  assert.equal(target.details.open, false, 'A notification must not open the conversation');
  assert.equal(target.details.summary.focused, true);
  assert.equal(target.details.summary.scrolled, true);
  assert.equal(context.alertChat, null);
  const opening = $('refresh-chat-alerts').onclick();
  pending.shift()({membership_requests: 2, unread_chats: [unread]});
  await opening;
  checkBadges([true,false,true]);
  assert.equal($('membership-alert-count').textContent, '2');
  assert.equal($('chat-alert-count').textContent, '1');
  assert.equal($('settings-alert-button').getAttribute('aria-label'), 'Settings, 2 pending membership requests');
  assert.equal($('chat-alert-button').getAttribute('aria-label'), 'My Chats, 1 chat with new messages');
  assert.match($('site-alert-announcement').textContent, /2 pending membership requests\. 1 chat with new messages/);
  const [card] = $('chat-alert-list').children;
  assert.equal(card.children[0].children[0].textContent, 'Chat with Fictional partner');
  assert.equal(card.children[1].textContent, 'Fictional Ward');
  assert.equal(card.children[1].hidden, false);
  assert.deepEqual(card.thread, {id:'fictional-thread', userId:'fixture'});
  card.open = true;

  const reading = context.refreshAlerts();
  pending.shift()({membership_requests: 2, unread_chats: []});
  await reading;
  checkBadges([false,false,false]);
  assert.equal($('chat-alert-count').hidden, true);
  assert.equal(control.children[0].textContent,'Chat');
  assert.equal(control.unread,false);
  assert.equal($('chat-alert-button').getAttribute('aria-label'), null);
  assert.equal($('chat-alert-list').children[0], card, 'A read alert must leave the open conversation in place');

  const another = {id:'another-thread', partner_name:'Second fictional partner'};
  const polling = context.refreshAlerts();
  pending.shift()({membership_requests: 2, unread_chats: [another]});
  await polling;
  checkBadges([false,true,false]);
  assert.equal($('chat-alert-list').children.length, 2, 'A poll must add newly unread conversations');
  assert.equal($('chat-alert-list').children[0].children[1].hidden, true);
  assert.equal($('chat-alert-list').children[1], card);
  const updated = $('refresh-chat-alerts').onclick();
  pending.shift()({membership_requests: 2, unread_chats: [another]});
  await updated;
  assert.equal($('chat-alert-list').children[1], card, 'A manual refresh must preserve an open conversation');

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
  checkBadges([false,false,false]);
  assert.equal($('membership-alert-count').hidden, true);
  assert.equal($('settings-alert-button').getAttribute('aria-label'), null);
  assert.equal($('chat-alert-count').hidden, true);
  assert.equal($('chat-alert-list').children.length, 0);
  assert.equal($('site-alert-announcement').textContent, '');
  console.log('In-app alert counts, chat opening and account isolation passed');
})().catch(error => { console.error(error); process.exitCode = 1; });

