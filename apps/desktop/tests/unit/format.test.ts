import assert from "node:assert/strict";
import { test } from "node:test";
import { connectionMessage, formatBytes, formatWhen, percent, retryDelay } from "../../src/lib/format.ts";

test("file sizes read naturally", () => {
  assert.equal(formatBytes(0), "0 B");
  assert.equal(formatBytes(900), "900 B");
  assert.equal(formatBytes(2048), "2.0 KB");
  assert.equal(formatBytes(5_575_168), "5.3 MB");
  assert.equal(formatBytes(null), "");
  assert.equal(formatBytes(-1), "");
});

test("export times are friendly", () => {
  const now = Date.UTC(2026, 11, 12, 12, 0, 0);
  const at = (secondsAgo: number) => now / 1000 - secondsAgo;
  assert.equal(formatWhen(at(10), now), "just now");
  assert.equal(formatWhen(at(60), now), "1 minute ago");
  assert.equal(formatWhen(at(5 * 60), now), "5 minutes ago");
  assert.equal(formatWhen(at(3 * 3600), now), "3 hours ago");
  assert.equal(formatWhen(at(30 * 3600), now), "yesterday");
  assert.equal(formatWhen(at(3 * 86400), now), "3 days ago");
  assert.match(formatWhen(at(40 * 86400), now), /2026/);
});

test("connection problems get a clear, kind message", () => {
  assert.equal(connectionMessage({ state: "online", millis: 80 }), null);
  assert.equal(connectionMessage({ state: "offline", reason: "x" })?.title, "You're offline");
  const trouble = connectionMessage({ state: "serverTrouble", status: 503 });
  assert.match(trouble?.body ?? "", /503/);
  assert.match(trouble?.body ?? "", /projects are safe/);
});

test("automatic retries slow down but never stop", () => {
  assert.deepEqual([0, 1, 2, 3, 4, 10].map(retryDelay), [10, 20, 30, 60, 60, 60]);
});

test("progress only shows a percentage when the size is known", () => {
  assert.equal(percent(50, 200), 25);
  assert.equal(percent(300, 200), 100);
  assert.equal(percent(10, null), null);
  assert.equal(percent(10, 0), null);
});
