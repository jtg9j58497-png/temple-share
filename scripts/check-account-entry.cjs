const assert = require('node:assert/strict');
const fs = require('node:fs');
const source = fs.readFileSync(process.argv[2], 'utf8');
const login = source.match(/<section class="panel" id="login">([\s\S]*?)<\/section>/)[1];
const request = login.match(/<a class="btn" href="([^"]+)">Request an Account<\/a>/);
assert.ok(request, 'Account request is a clearly styled link');
const href = new URL(request[1].replaceAll('&amp;', '&'));
assert.equal(href.protocol, 'mailto:');
assert.equal(href.pathname, 'templenameshare@gmail.com');
assert.equal(href.searchParams.get('subject'), 'Temple Name SHARE — Account Request');
for (const field of ['Full name:', 'Email address to use for sign-in:', 'Ward:', 'Stake:']) {
  assert.ok(href.searchParams.get('body').includes(field));
}
assert.ok(login.indexOf('Request an Account') < login.indexOf('id="signin-form"'));
assert.ok(login.indexOf('Already have an account?') < login.indexOf('id="signin-form"'));
assert.match(login, /The pilot organizer will review your request/);
assert.match(login, /<form id="signin-form" method="post">/);
assert.match(login, /id="email" type="email" autocomplete="username" required/);
assert.match(login, /id="password" type="password" autocomplete="current-password" required/);
assert.match(login, /<button id="signin" type="submit">Sign in<\/button>/);
assert.match(login, /<button id="reset" type="button">Forgot Password<\/button>/);
assert.match(source, /#login #reset \{[^}]*background: transparent;[^}]*text-decoration: underline;/);
assert.match(login, /<div id="passkey-signin" hidden><button id="use-passkey" type="button" class="secondary">Sign in with a passkey/);
assert.ok(login.indexOf('data-open-phone-install') > login.indexOf('id="use-passkey"'));
assert.ok(login.indexOf('login-independence-notice') > login.indexOf('data-open-phone-install'));
assert.match(login, /login-independence-notice">Temple Name SHARE operates independently of FamilySearch\.<\/p>$/);
assert.match(source, /bindPasswordReset\(db.auth,/);
assert.match(source, /\$\('signin-form'\)\.onsubmit/);
assert.match(source, /db.auth.signInWithPasskey\(\)/);
assert.doesNotMatch(source, /login-guidance|Sign in to open/);
assert.match(source, /#login \.login-account-request h3, #login \.login-signin-heading \{[^}]*font-family: var\(--sans\);[^}]*font-size: 1\.3rem;/);
assert.match(source, /#login :is\(\.login-account-request \.hint, \.login-independence-notice\) \{[^}]*font-family: var\(--sans\);[^}]*font-size: 1rem;/);
const vm = require('node:vm');
const nav = source.slice(source.indexOf("  if (!user && !recovering && p !== 'home')"), source.indexOf("  if (user && !recovering) {", source.indexOf("function go(")));
for (const p of ['share','serve','trade','activity','service','messages','settings','home']) {
  let focused = 0, scrolled = 0;
  const title = {focus(){focused++;}, getBoundingClientRect(){return {top:200}}};
  const context = {p,user:null,recovering:false,$:id=>{assert.equal(id,'login-title');return title},document:{querySelector:()=>({offsetHeight:50})},getComputedStyle:()=>({position:'sticky'}),window:{scrollY:10,scrollTo(x,y){scrolled++;assert.equal(y,148)}}};
  vm.runInNewContext('(function(){'+nav+'})()',context);
  assert.equal(focused,p==='home'?0:1);
  assert.equal(scrolled,p==='home'?0:1);
}
console.log('Account typography, signed-out navigation without redundant messages, and account controls passed');
