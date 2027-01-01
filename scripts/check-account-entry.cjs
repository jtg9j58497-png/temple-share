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
assert.match(source, /bindPasswordReset\(db.auth,/);
assert.match(source, /\$\('signin-form'\)\.onsubmit/);
assert.match(source, /db.auth.signInWithPasskey\(\)/);
console.log('Prominent account request, existing mailto, sign-in, password recovery, passkey and install controls passed');
