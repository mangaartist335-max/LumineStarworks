// Accounts in a real browser (Chromium) against a LOCAL Supabase stack:
// create an account, confirm the email from the local inbox (Mailpit),
// see the profile, edit it, check connected devices and privacy settings,
// sign out, sign back in, and reload to check the session is kept.
//
// Needs a web build made with the local stack's settings, served at
// http://127.0.0.1:8090/moneybeats/ (see moneybeats/README.md, "Testing
// accounts in a browser").
//
//   node moneybeats/tool/web_account_e2e.js [url] [mailpit] [shots]
const fs = require('fs');
const os = require('os');
const path = require('path');
const { chromium } = require('playwright');

const URL = process.argv[2] || 'http://127.0.0.1:8090/moneybeats/';
const MAILPIT = process.argv[3] || 'http://127.0.0.1:54324';
const SHOTS = process.argv[4] || fs.mkdtempSync(path.join(os.tmpdir(), 'moneybeats-account-shots-'));
const run = Date.now().toString(36);
const email = `ana.web.${run}@example.test`;
const password = 'Listen2Music!';

let failures = 0;
const check = (ok, what, detail = '') => {
  console.log(`${ok ? 'PASS' : 'FAIL'}  ${what}${detail ? '  (' + detail + ')' : ''}`);
  if (!ok) failures++;
};
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));

async function texts(page) {
  return page.evaluate(() => {
    const out = [];
    for (const e of document.querySelectorAll('flt-semantics')) {
      const label = (e.getAttribute('aria-label') || '').trim();
      if (label) out.push(label);
      const own = Array.from(e.childNodes).filter((n) => n.nodeType === 3).map((n) => n.textContent).join('').trim();
      if (own) out.push(own);
    }
    for (const i of document.querySelectorAll('input, textarea')) {
      const label = (i.getAttribute('aria-label') || '').trim();
      if (label) out.push(label);
    }
    const host = document.querySelector('flt-semantics-host');
    if (host) out.push(...host.innerText.split('\n').map((t) => t.trim()).filter(Boolean));
    return out;
  });
}
async function semantics(page) {
  await page.evaluate(() => document.querySelector('flt-semantics-placeholder')?.click());
  await sleep(700);
}
async function find(page, re, bottomMargin = 0) {
  return page.evaluate(([source, margin]) => {
    const re = new RegExp(source);
    let found = null;
    for (const e of document.querySelectorAll('flt-semantics, input, textarea')) {
      const label = (e.getAttribute('aria-label') || '').trim();
      const own = Array.from(e.childNodes).filter((n) => n.nodeType === 3).map((n) => n.textContent).join('').trim();
      const first = (e.innerText || '').split('\n')[0].trim();
      if (re.test(label) || re.test(own) || re.test(first)) {
        const r = e.getBoundingClientRect();
        const area = r.width * r.height;
        const visible = r.width > 0 && r.height > 0 && r.top >= 0 && r.top + r.height / 2 < innerHeight - margin;
        if (visible && (!found || area < found.area)) found = { x: r.left + r.width / 2, y: r.top + r.height / 2, area };
      }
    }
    return found;
  }, [re.source, bottomMargin]);
}
async function tap(page, re, { scroll = true } = {}) {
  for (let attempt = 0; attempt < 30; attempt++) {
    const point = await find(page, re, 90);
    if (point) {
      await page.mouse.click(point.x, point.y);
      await sleep(700);
      return;
    }
    if (scroll && attempt % 3 === 2) {
      await page.mouse.move(210, 400);
      await page.mouse.wheel(0, 250);
    }
    await sleep(250);
  }
  throw new Error('Nothing on screen matches ' + re);
}
async function type(page, label, value) {
  await tap(page, new RegExp('^' + label));
  await page.keyboard.press('Control+A');
  await page.keyboard.type(value, { delay: 15 });
  await sleep(200);
}
async function waitFor(page, re, ms = 15000) {
  const end = Date.now() + ms;
  while (Date.now() < end) {
    if ((await texts(page)).some((t) => re.test(t))) return true;
    await sleep(300);
  }
  return false;
}
async function confirmationLink() {
  for (let i = 0; i < 60; i++) {
    const search = await (await fetch(`${MAILPIT}/api/v1/search?query=${encodeURIComponent('to:' + email)}`)).json();
    const message = (search.messages || []).find((m) => /confirm/i.test(m.Subject));
    if (message) {
      const full = await (await fetch(`${MAILPIT}/api/v1/message/${message.ID}`)).json();
      const link = /(https?:\/\/\S+\/auth\/v1\/verify\S+)/.exec(full.Text || '');
      if (link) return link[1].replace(/&amp;/g, '&');
    }
    await sleep(250);
  }
  throw new Error('No confirmation email arrived');
}
const shot = (page, name) => page.screenshot({ path: path.join(SHOTS, name + '.png') });

(async () => {
  const browser = await chromium.launch();
  const context = await browser.newContext({ viewport: { width: 420, height: 900 }, deviceScaleFactor: 2 });
  const page = await context.newPage();
  const errors = [];
  page.on('pageerror', (e) => errors.push(e.message));

  await page.goto(URL);
  await sleep(5000);
  await semantics(page);
  await tap(page, /^Your profile$/);
  check(await waitFor(page, /Listening as a guest/), 'a new visitor is a guest, with music fully working');
  await shot(page, '01_profile_guest');

  // Create an account.
  await tap(page, /^Create account$/);
  check(await waitFor(page, /Your music, everywhere you are/), 'the welcome screen opens');
  await shot(page, '02_welcome');
  await tap(page, /^Create account$/);
  check(await waitFor(page, /Create your account/), 'the registration form opens');
  await type(page, 'Your name', 'Ana Beats');
  await type(page, 'Username', `ana_${run}`);
  await type(page, 'Email', email);
  await type(page, 'Password', password);
  await type(page, 'Confirm password', password);
  await shot(page, '03_register');
  await tap(page, /^Create account$/);
  check(await waitFor(page, /Check your inbox/), 'after signing up, the app asks to confirm the email');
  await shot(page, '04_check_inbox');

  // Confirm from the inbox: the link brings the browser back to the app,
  // which finishes signing in by itself.
  await page.goto(await confirmationLink());
  await sleep(6000);
  console.log('After the email link: ' + page.url().replace(/code=[^&]+/, 'code=...'));
  await shot(page, '04b_after_link');
  await semantics(page);
  await tap(page, /^Your profile$/);
  check(await waitFor(page, /^Your profile$/), 'opening the email link signs in');
  check(await waitFor(page, /Email verified/), 'the profile shows the email as verified');
  check(await waitFor(page, /Ana Beats/), 'the profile uses the name chosen at sign-up');
  check(await waitFor(page, new RegExp(`@ana_${run}`)), 'and the chosen username');
  check(await waitFor(page, /All records synchronized|waiting to sync|Syncing/), 'cloud sync status is shown', (await texts(page)).find((t) => /synchron|sync/i.test(t)));
  check((await texts(page)).some((t) => /Available cash balance: \$0\.00/.test(t)), 'the balance is $0.00');
  await shot(page, '05_profile_signed_in');

  // Personal information.
  await tap(page, /^Personal information$/);
  check(await waitFor(page, /Member since/), 'personal information opens');
  await type(page, 'Display name', 'Ana B.');
  await tap(page, /^Save changes$/);
  check(await waitFor(page, /Profile saved/), 'the display name is saved on the server');
  await shot(page, '06_personal_info');
  await sleep(4500); // let the "saved" notice pass
  await tap(page, /^Back$/);

  // Connected devices.
  await tap(page, /^Connected devices$/);
  check(await waitFor(page, /This device/), 'this browser is listed as a connected device');
  check(await waitFor(page, /Web browser/), 'it is named plainly');
  await shot(page, '07_devices');
  await tap(page, /^Back$/);

  // Privacy and data.
  await tap(page, /^Privacy and data$/);
  check(await waitFor(page, /What MoneyBeats keeps/), 'privacy and data explains what is kept');
  check(await waitFor(page, /Delete my account/), 'account deletion is reachable');
  await shot(page, '08_privacy');
  await tap(page, /^Back$/);

  // Reload: the session is kept.
  await page.reload();
  await sleep(6000);
  await semantics(page);
  await tap(page, /^Your profile$/);
  check(await waitFor(page, /Ana B\./), 'the session survives a reload');

  // Sign out, then sign in with the form.
  await tap(page, /^Sign out$/);
  await tap(page, /^Sign out$/);
  check(await waitFor(page, /Listening as a guest/), 'signing out returns to guest mode');
  await tap(page, /^I already have an account$/);
  await type(page, 'Email', email);
  await type(page, 'Password', 'WrongPass1');
  await tap(page, /^Sign in$/);
  check(await waitFor(page, /don't match/), 'a wrong password gets a kind message');
  await shot(page, '09_login_error');
  await type(page, 'Password', password);
  await tap(page, /^Sign in$/);
  check(await waitFor(page, /^Your profile$/), 'signing in with the form works');

  check(errors.length === 0, 'no page errors', errors.join(' | ').slice(0, 300));
  await browser.close();
  console.log(failures === 0 ? 'ALL ACCOUNT CHECKS PASSED' : `${failures} CHECK(S) FAILED`);
  console.log('Screenshots: ' + SHOTS);
  process.exit(failures === 0 ? 0 : 1);
})().catch((e) => {
  console.error(e);
  process.exit(1);
});
