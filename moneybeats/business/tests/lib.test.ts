// Unit tests for MoneyBeats Business helpers:  npm test
import assert from "node:assert/strict";
import { test } from "node:test";
import { checkDraft, emptyDraft, fromCampaign, toInput } from "../lib/campaign";
import { readConfig } from "../lib/config";
import { csvCell, toCsv } from "../lib/csv";
import { blockerText, friendlyError } from "../lib/errors";
import { formatMoney, formatPercent, minorToInput, parseMoney } from "../lib/format";
import { simulate } from "../lib/simulator";

const jwt = (payload: object) =>
  ["e30", Buffer.from(JSON.stringify(payload)).toString("base64url"), "sig"].join(".");

test("money is formatted from integer cents", () => {
  assert.equal(formatMoney(200000), "$2,000.00");
  assert.equal(formatMoney(750), "$7.50");
  assert.equal(formatMoney(5), "$0.05");
  assert.equal(formatMoney(-1234), "-$12.34");
  assert.equal(formatMoney(100, "EUR"), "€1.00");
  assert.equal(formatMoney(null), "$0.00");
  assert.equal(formatPercent(5000), "50%");
  assert.equal(formatPercent(6250), "62.50%");
});

test("typed amounts become exact cents", () => {
  assert.equal(parseMoney("7.50"), 750);
  assert.equal(parseMoney("7.5"), 750);
  assert.equal(parseMoney("$10"), 1000);
  assert.equal(parseMoney("0.07"), 7);
  assert.equal(parseMoney("1.234"), null);
  assert.equal(parseMoney("-5"), null);
  assert.equal(parseMoney("abc"), null);
  assert.equal(minorToInput(750), "7.50");
});

test("only the public client key is accepted", () => {
  assert.deepEqual(readConfig("https://abc.supabase.co", "sb_publishable_xyz"), { ok: true, url: "https://abc.supabase.co", key: "sb_publishable_xyz" });
  assert.equal(readConfig("http://127.0.0.1:54321/", jwt({ role: "anon" })).ok, true);
  assert.deepEqual(readConfig("https://abc.supabase.co", "sb_secret_xyz"), { ok: false, reason: "privileged_key" });
  assert.deepEqual(readConfig("https://abc.supabase.co", jwt({ role: "service_role" })), { ok: false, reason: "privileged_key" });
  assert.deepEqual(readConfig("https://abc.supabase.co", "random-string"), { ok: false, reason: "privileged_key" });
  assert.deepEqual(readConfig("http://abc.example.com", "sb_publishable_xyz"), { ok: false, reason: "insecure_url" });
  assert.deepEqual(readConfig(undefined, undefined), { ok: false, reason: "missing" });
});

test("CSV export escapes quotes and neutralises spreadsheet formulas", () => {
  assert.equal(csvCell('He said "hi", twice'), '"He said ""hi"", twice"');
  assert.equal(csvCell("=HYPERLINK(\"x\")"), "\"'=HYPERLINK(\"\"x\"\")\"");
  assert.equal(csvCell("+cmd"), "'+cmd");
  assert.equal(csvCell("-12.50"), "-12.50");
  assert.equal(csvCell(null), "");
  assert.equal(
    toCsv([{ a: 1, b: "x,y" }], [{ header: "A", value: (r) => r.a }, { header: "B", value: (r) => r.b }]),
    'A,B\r\n1,"x,y"\r\n',
  );
});

test("the simulator matches the server's pricing rule", () => {
  assert.deepEqual(simulate({ rewardMinor: 1000, participants: 100, campaignsPerMonth: 10, listenerAllocationBps: 5000 }), {
    pricePerCampaignMinor: 200000,
    monthlyGrossMinor: 2000000,
    listenerRewardsMinor: 1000000,
    moneyBeatsRetainsMinor: 1000000,
  });
  // 60% to listeners: the service share rounds up to the next cent, like the database.
  assert.equal(simulate({ rewardMinor: 1000, participants: 100, campaignsPerMonth: 1, listenerAllocationBps: 6000 }).pricePerCampaignMinor, 166667);
  assert.equal(simulate({ rewardMinor: 333, participants: 7, campaignsPerMonth: 1, listenerAllocationBps: 5000 }).moneyBeatsRetainsMinor, 2331);
});

test("campaign drafts map to the database input and back", () => {
  const draft = {
    ...emptyDraft(new Date("2026-12-01T10:00:00Z")),
    campaignType: "artist_discovery",
    name: "New single feedback",
    description: "Hear our new single and tell us honestly what you think.",
    countries: "us, ca",
    reward: "7.50",
    participants: "40",
    purpose: "Honest feedback before release.",
    trackTitle: "Morning Walk",
    trackArtist: "Sunny Hills",
    rightsHolder: "Olive Records",
    rightsConfirmed: true,
    questions: [{ id: "q1", kind: "single_choice" as const, prompt: "Would you play it again?", options: "Yes\nMaybe\nNo", scaleMax: 5, required: true }],
  };
  assert.deepEqual(checkDraft(draft), []);
  const input = toInput(draft);
  assert.equal(input.reward_per_completion_minor, 750);
  assert.deepEqual(input.available_countries, ["US", "CA"]);
  assert.deepEqual((input.track as { rights_confirmed: boolean }).rights_confirmed, true);
  assert.deepEqual((input.feedback_questions as { options: string[] }[])[0].options, ["Yes", "Maybe", "No"]);
  const back = fromCampaign({ ...input, campaign_type: "artist_discovery", reward_per_completion_minor: 750, maximum_participants: 40,
    consent: input.consent, track: input.track, feedback_questions: input.feedback_questions, starts_at: input.starts_at, ends_at: input.ends_at });
  assert.equal(back.reward, "7.50");
  assert.equal(back.trackTitle, "Morning Walk");
  assert.equal(back.questions[0].options, "Yes\nMaybe\nNo");
});

test("drafts with problems are explained before saving", () => {
  const problems = checkDraft({ ...emptyDraft(), campaignType: "commercial_research", reward: "abc", countries: "USA" }).map((p) => p.field);
  for (const field of ["name", "description", "reward", "purpose", "countries", "questions"]) assert.ok(problems.includes(field as never), field);
});

test("database error codes become friendly sentences", () => {
  assert.equal(friendlyError({ message: "forbidden" }).message, "Your role in this organisation doesn't allow that.");
  assert.match(friendlyError({ message: "activation_blocked", details: "production_campaigns_disabled" }).message, /aren't switched on yet/);
  assert.equal(friendlyError({ message: "invalid_field", details: "campaign_window" }).message, "Please check: campaign window.");
  assert.equal(friendlyError({ message: "weird" }).code, "weird");
  assert.match(blockerText("funding_insufficient"), /Verified funding/);
});
