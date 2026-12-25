const assert = require('node:assert/strict');
const fs = require('node:fs');
const vm = require('node:vm');

const html = fs.readFileSync(process.argv[2], 'utf8');
const confirmations = html.slice(html.indexOf('function cancelConfirmations') >= 0
  ? html.indexOf('function cancelConfirmations') : html.indexOf('function ask('), html.indexOf('let alertsLoad ='));
const go = html.slice(html.indexOf('function go('), html.indexOf("$('open-membership-settings').onclick"));
const show = html.slice(html.indexOf('async function show('), html.includes('const phoneAlerts = setupTemplePhoneAlerts') ? html.indexOf('const phoneAlerts = setupTemplePhoneAlerts') : html.indexOf('const email=()'));

let focused;
class Element extends EventTarget {
  constructor() {
    super();
    this.children = [];
    this.disabled = false;
    this.isConnected = true;
  }
  reset() {}
  setAttribute() {}
  removeAttribute() {}
  focus() { focused = this; }
  querySelectorAll() {
    return this.children.flatMap(child => [
      ...(child.className === 'inlineconfirm' ? [child] : []), ...child.querySelectorAll(),
    ]);
  }
  querySelector() { return this.querySelectorAll()[0]; }
  append(...children) {
    for (const child of children) child.parentElement = this;
    this.children.push(...children);
  }
  replaceChildren() {
    for (const child of this.children.slice()) child.remove();
  }
  after(element) {
    const parent = this.parentElement;
    element.parentElement = parent;
    parent.children.splice(parent.children.indexOf(this) + 1, 0, element);
  }
  remove() {
    this.parentElement.children = this.parentElement.children.filter(child => child !== this);
    this.isConnected = false;
  }
}

const document = new Element();
document.createElement = () => new Element();
const elements = new Map();
const $ = id => {
  if (!elements.has(id)) elements.set(id, new Element());
  return elements.get(id);
};
const context = vm.createContext({ document, Event, $, TempleFeedback:{clearAll(){}}, clearShareSuccess(){}, busy:false, tradeBusy:false, page:'share',
  recovering:false, user:{id:'fictional'}, accountVersion:1, ordinanceLoad:0, tradeLoad:0,
  refreshSharedInvitationCount(){}, refreshPrivateOfferCount(){}, clearPrivateOfferCount(){}, clearSharedInvitationCount(){},
  closeSettingsGroups(){}, say(){}, clearPdfLinks(){}, clearTradeLists(){}, applyPage(){}, focusPageHeading(){},
  clearBatchForAccountChange(){}, clearTradeAccount(){}, clearMembershipLists(){},
  completedArchiveState:new Map([['fictional:service',{open:false}]]), clearAlerts(){}, resetPasswordChange(){}, resetEmailChange(){}, resetServeChoices(){}, setTradeBrowse(){}, alertChat:null, alertListLoad:0,
  window:{scrollTo(){}},
});
vm.runInContext(confirmations + go + show, context);

function fixture() {
  const section = new Element();
  const button = new Element();
  document.append(section);
  section.append(button);
  const decision = context.ask(button, 'Fictional action?');
  const prompt = section.querySelector();
  assert.equal(button.disabled, true);
  assert.equal(focused, prompt.children[2]);
  return {section, button, prompt, decision};
}

(async () => {
  let item = fixture();
  const destination = new Element();
  destination.focus();
  context.go('home');
  assert.equal(item.section.querySelector(), undefined, 'Navigation must dismiss the old confirmation');
  assert.equal(await item.decision, false);
  assert.equal(item.button.disabled, false);
  assert.equal(focused, destination);

  item = fixture();
  context.busy = true;
  context.go('home');
  assert.equal(item.section.querySelector(), item.prompt);
  item.prompt.children[2].onclick();
  assert.equal(await item.decision, false);
  assert.equal(focused, item.button);
  context.busy = false;

  const left = fixture();
  const right = fixture();
  context.cancelConfirmations(left.section);
  assert.equal(await left.decision, false);
  assert.equal(right.section.querySelector(), right.prompt);
  right.prompt.children[1].onclick();
  assert.equal(await right.decision, true);

  item = fixture();
  let escapePrevented = false;
  item.prompt.onkeydown({key:'Escape', preventDefault:()=>{escapePrevented = true;}});
  assert.equal(await item.decision, false);
  assert.equal(escapePrevented, true);
  assert.equal(focused, item.button);

  item = fixture();
  await context.show(null);
  assert.equal(context.completedArchiveState.size,0,'Sign out clears completion-archive session state');
  assert.equal(await item.decision, false);
  assert.equal(item.button.disabled, false);
  assert.equal(item.section.querySelector(), undefined);
  assert.equal(await context.ask({isConnected:false}, 'Removed action?'), false);
  console.log('Navigation, sign-out, scoped refresh, normal confirmation, and keyboard cancellation passed');
})().catch(error=>{console.error(error);process.exitCode=1;});

