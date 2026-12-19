// The Earn tab in a real browser (Chromium) against a LOCAL Supabase stack.
// A sandbox business funds two clearly labelled test campaigns (through the
// same database functions MoneyBeats Business uses); a listener signs in,
// sees them on Earn, reads the consent, joins the research campaign,
// answers its questions and sees the (test) reward commitment recorded,
// while the Wallet stays at $0.00.
//
// Needs a web build made with the local stack's settings, served at
// http://127.0.0.1:8090/moneybeats/ (see moneybeats/README.md), the Edge
// Functions served, and MB_SERVICE_KEY set to the local service key.
//
//   node moneybeats/tool/web_earn_e2e.js [url] [shots]
const fs = require('fs');
const os = require('os');
const path = require('path');
const { chromium } = require('playwright');

const URL = process.argv[2] || 'http://127.0.0.1:8090/moneybeats/';
const SHOTS = process.argv[3] || fs.mkdtempSync(path.join(os.tmpdir(), 'moneybeats-earn-shots-'));
const API = process.env.MB_SUPABASE_URL || 'http://127.0.0.1:54321';
const PUBLIC_KEY = process.env.MB_PUBLISHABLE_KEY || 'sb_publishable_ACJWlzQHlZjBrEguHvfOxg_3BJgxAaH';
const SERVICE_KEY = process.env.MB_SERVICE_KEY;
if (!SERVICE_KEY) throw new Error('Set MB_SERVICE_KEY (local stack only).');
if (!/^http:\/\/(127\.0\.0\.1|localhost)/.test(API)) throw new Error('Local stack only.');

const run = Date.now().toString(36);
const password = 'Listen2Music!';
let failures = 0;
const check = (ok, what, detail = '') => {
  console.log(`${ok ? 'PASS' : 'FAIL'}  ${what}${detail ? '  (' + detail + ')' : ''}`);
  if (!ok) failures++;
};
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));

async function api(pathname, body, token) {
  const headers = { 'Content-Type': 'application/json', apikey: token ? PUBLIC_KEY : SERVICE_KEY, Authorization: `Bearer ${token || SERVICE_KEY}` };
  const res = await fetch(`${API}${pathname}`, { method: 'POST', headers, body: JSON.stringify(body) });
  const text = await res.text();
  if (!res.ok) throw new Error(`${pathname}: ${res.status} ${text}`);
  return text ? JSON.parse(text) : null;
}

async function account(name) {
  const email = `${name}.earn.${run}@example.test`;
  await api('/auth/v1/admin/users', { email, password, email_confirm: true, user_metadata: { username: `${name}_${run}`, display_name: name } });
  const session = await api('/auth/v1/token?grant_type=password', { email, password }, PUBLIC_KEY);
  return { email, token: session.access_token };
}

async function sandboxCampaign(owner, org, input) {
  const id = await api('/rest/v1/rpc/business_save_campaign', { p_org: org, p_campaign: null, p_input: input }, owner.token);
  await api('/rest/v1/rpc/dev_approve_sandbox_campaign', { p_campaign: id });
  await api('/rest/v1/rpc/business_sandbox_pay', { p_campaign: id }, owner.token);
  await api('/rest/v1/rpc/business_activate_campaign', { p_campaign: id }, owner.token);
  return id;
}

// Flutter web semantics helpers (same approach as web_account_e2e.js).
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
async function tap(page, re, { scroll = true, margin = 150 } = {}) {
  for (let attempt = 0; attempt < 40; attempt++) {
    const point = await find(page, re, margin);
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
/** Scrolls the page until something matches (lists build lazily). */
async function seek(page, re) {
  for (let i = 0; i < 30; i++) {
    if (await find(page, re)) return true;
    await page.mouse.move(210, 400);
    await page.mouse.wheel(0, 300);
    await sleep(300);
  }
  return false;
}
async function waitFor(page, re, ms = 15000) {
  const end = Date.now() + ms;
  while (Date.now() < end) {
    if ((await texts(page)).some((t) => re.test(t))) return true;
    await sleep(300);
  }
  return false;
}
const shot = (page, name) => page.screenshot({ path: path.join(SHOTS, name + '.png') });

(async () => {
  // A sandbox business funds two test campaigns.
  const owner = await account('olive');
  const listener = await account('ana');
  const org = await api('/rest/v1/rpc/business_create_organization', {
    p_name: `Olive Test Studio ${run}`, p_type: 'record_label', p_country: 'US', p_sandbox: true,
  }, owner.token);
  await api('/rest/v1/rpc/business_accept_terms', { p_org: org, p_terms_version: 'business-terms-2026-11-draft' }, owner.token);
  const now = Date.now();
  const window = { starts_at: new Date(now - 60_000).toISOString(), ends_at: new Date(now + 7 * 86400_000).toISOString() };
  await sandboxCampaign(owner, org, {
    campaign_type: 'sponsored_listening', campaign_name: 'Sunday listening session',
    campaign_description: 'Relax with one of your own favourite songs and tell us how it felt.',
    ...window, maximum_participants: 20, reward_per_completion_minor: 500,
    consent: { purpose: 'Understanding how people enjoy their own music.' },
  });
  await sandboxCampaign(owner, org, {
    campaign_type: 'commercial_research', campaign_name: 'Music mood research',
    campaign_description: 'Three quick questions about how music fits into your day.',
    ...window, maximum_participants: 20, reward_per_completion_minor: 1000, estimated_minutes: 3,
    feedback_questions: [
      { id: 'when', kind: 'single_choice', prompt: 'When do you listen most?', options: ['Mornings', 'Evenings', 'All day'] },
      { id: 'mood', kind: 'scale', prompt: 'How much does music lift your mood?', scale_max: 5 },
    ],
    consent: { purpose: 'Learning how music fits into everyday life.' },
  });

  const browser = await chromium.launch();
  const context = await browser.newContext({ viewport: { width: 420, height: 900 }, deviceScaleFactor: 2 });
  const page = await context.newPage();
  const errors = [];
  page.on('pageerror', (e) => errors.push(e.message));
  try {
    await page.goto(URL);
    await sleep(5000);
    await semantics(page);

    // Sign in.
    await tap(page, /^Your profile$/);
    await tap(page, /^I already have an account$/);
    await type(page, 'Email', listener.email);
    await type(page, 'Password', password);
    await tap(page, /^Sign in$/);
    check(await waitFor(page, /^Your profile$/), 'the listener signs in');
    await tap(page, /^Back$/).catch(() => {});

    // Earn.
    await tap(page, /^Earn$/, { scroll: false, margin: 0 });
    check(await waitFor(page, /Test campaign/), 'Earn lists funded campaigns, labelled as test campaigns');
    await shot(page, 'earn_01_list');
    check(await seek(page, /Sunday listening session/), 'including the listening session');
    check(await seek(page, /Music mood research/), 'and the research campaign');
    check((await texts(page)).some((t) => /\$10\.00/.test(t)), 'with their rewards');

    await tap(page, /^Music mood research/);
    check(await waitFor(page, /This campaign uses test money/), 'the campaign page says it is test money');
    check(await waitFor(page, /Before you join/), 'and explains the consent before joining');
    await shot(page, 'earn_02_campaign');
    await type(page, 'Country you live in', 'US');
    await tap(page, /I'm 18 or older/);
    await tap(page, /I agree to share/);
    await tap(page, /^Join and reserve my place$/);
    check(await waitFor(page, /You're in! Your place is reserved\./), 'joining reserves a funded place');
    await tap(page, /^Evenings$/);
    await tap(page, /^4$/);
    await shot(page, 'earn_03_questions');
    await tap(page, /^Submit$/);
    check(await waitFor(page, /Completed, thank you!/), 'the server accepts the completion');
    check((await texts(page)).some((t) => /\$10\.00 is recorded as a reward commitment \(test money, not real\)/.test(t)),
      'and records it as a (test) reward commitment');
    await shot(page, 'earn_04_completed');

    // The Wallet balance doesn't change.
    await tap(page, /^Back$/);
    await tap(page, /^Wallet$/, { scroll: false, margin: 0 });
    check(await waitFor(page, /Balance/), 'the Wallet opens');
    check((await texts(page)).some((t) => /\$0\.00/.test(t)), 'and still shows $0.00');
    check(await waitFor(page, /They aren't part of your balance/), 'commitments are shown apart from the balance');
    await shot(page, 'earn_05_wallet');
  } catch (e) {
    console.error(e);
    failures++;
  }
  check(errors.length === 0, 'no page errors', errors.join(' | ').slice(0, 300));
  await browser.close();
  console.log(failures === 0 ? 'ALL EARN CHECKS PASSED' : `${failures} CHECK(S) FAILED`);
  console.log('Screenshots: ' + SHOTS);
  process.exit(failures === 0 ? 0 : 1);
})();
