const assert = require('node:assert/strict');
const fs = require('node:fs');
const vm = require('node:vm');

const page = fs.readFileSync(process.argv[2], 'utf8');
const start = page.indexOf('function resetPasswordChange()');
const end = page.indexOf("$('refresh-app').onclick", start);
assert.ok(start !== -1 && end > start, 'Locate the signed-in password change handler');

const nodes = {
  'change-password-form': { reset() { nodes['current-password'].value = nodes['changed-password'].value = ''; } },
  'change-password': { open: true },
  'change-password-status': { textContent: '' },
  'password-change-notice': { hidden: true },
  email: { focus() { this.focused = true; } },
  'save-password': { disabled: false },
  'current-password': { value: '' },
  'changed-password': { value: '' },
};
const calls = [];
let finish;
let signOuts = 0;
const context = vm.createContext({
  accountSignOutPending:false, privateAccessVersion:1,
  user: { id: 'assigned-fictional-user', email: 'assigned@example.invalid' }, page: 'settings', recovering: false, accountVersion: 1,
  $: id => nodes[id],
  TempleFeedback: {show(node, text) { node.textContent = text; node.hidden = false; }},
  db: { auth: { async signOut(options) { assert.equal(options.scope, 'local'); signOuts++; } } },
  async show(session) { assert.equal(session, null); context.user = null; context.accountVersion++; context.resetPasswordChange(); },
  check: response => { if (response.error) throw response.error; return response; },
  backendUrl: 'https://pilot.example.invalid', backendKey: 'fake-public-key',
  supabase: { createClient(url, key, options) {
    assert.equal(url, 'https://pilot.example.invalid');
    assert.equal(key, 'fake-public-key');
    assert.equal(options.auth.persistSession, false);
    return { auth: {
      signInWithPassword(values) {
        calls.push({type:'sign-in', ...values});
        if (values.password === 'Wrong fictional secret') return Promise.resolve({error:{code:'invalid_credentials'}});
        return Promise.resolve({user:{id:'assigned-fictional-user'}});
      },
      updateUser(values) {
        calls.push({type:'update', ...values});
        return new Promise(resolve => { finish = resolve; });
      },
      async signOut(options) { assert.equal(options.scope, 'local'); },
    } };
  } },
});
vm.runInContext(page.slice(start, end), context);
const submit = (current, next) => {
  nodes['current-password'].value = current;
  nodes['changed-password'].value = next;
  return nodes['change-password-form'].onsubmit({preventDefault() {}});
};

(async () => {
  await submit('Fictional initial secret', 'short');
  assert.equal(calls.length, 0);
  assert.match(nodes['change-password-status'].textContent, /at least 12 characters/);

  await submit('Wrong fictional secret', 'Fictional next secret');
  assert.equal(calls.length, 1, 'A failed sign-in must never reach password update');
  assert.match(nodes['change-password-status'].textContent, /Check your current password/);

  const successful = submit('Fictional initial secret', 'Fictional next secret');
  assert.deepEqual(calls[1], { type:'sign-in', email:'assigned@example.invalid', password:'Fictional initial secret' });
  assert.equal(nodes['changed-password'].value, '');
  assert.equal(nodes['current-password'].value, '');
  await submit('Fictional initial secret', 'Fictional duplicate secret');
  assert.equal(calls.length, 3);
  assert.deepEqual(calls[2], { type:'update', password:'Fictional next secret' });
  finish({});
  await successful;
  assert.equal(signOuts, 1);
  assert.equal(nodes['password-change-notice'].hidden, false);
  assert.equal(nodes.email.focused, true);
  assert.equal(context.user, null);
  context.user = { id: 'assigned-fictional-user', email: 'assigned@example.invalid' };
  nodes['password-change-notice'].hidden = true;

  const stale = submit('Fictional next secret', 'Different fictional secret');
  await Promise.resolve();
  context.accountVersion++;
  context.resetPasswordChange();
  finish({});
  await stale;
  assert.equal(nodes['change-password-status'].textContent, '');
  assert.equal(nodes['save-password'].disabled, false);
  assert.equal(nodes['change-password'].open, false);
  assert.equal(signOuts, 1, 'A stale password response must not sign out a different account');
  assert.equal(nodes['password-change-notice'].hidden, true);
  console.log('Assigned password change, duplicate submission and account isolation passed');
})().catch(error => { console.error(error); process.exitCode = 1; });

