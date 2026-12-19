import assert from "node:assert/strict";
import { test } from "node:test";
import { detectPlatform } from "../../lib/platform.ts";

const UA = {
  windows: "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0 Safari/537.36",
  mac: "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Safari/605.1.15",
  android: "Mozilla/5.0 (Linux; Android 14; SM-S921B) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0 Mobile Safari/537.36",
  iphone: "Mozilla/5.0 (iPhone; CPU iPhone OS 18_1 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.1 Mobile/15E148 Safari/604.1",
  ipadOld: "Mozilla/5.0 (iPad; CPU OS 16_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/16.0 Mobile/15E148 Safari/604.1",
  linux: "Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0 Safari/537.36",
  chromebook: "Mozilla/5.0 (X11; CrOS x86_64 14541.0.0) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0 Safari/537.36",
};

test("common devices are recognised", () => {
  assert.equal(detectPlatform({ userAgent: UA.windows }), "windows");
  assert.equal(detectPlatform({ userAgent: UA.mac }), "macos");
  assert.equal(detectPlatform({ userAgent: UA.android }), "android");
  assert.equal(detectPlatform({ userAgent: UA.iphone }), "ios");
  assert.equal(detectPlatform({ userAgent: UA.ipadOld }), "ios");
});

test("iPads asking for the desktop site are still iPads", () => {
  assert.equal(detectPlatform({ userAgent: UA.mac, maxTouchPoints: 5 }), "ios");
});

test("Client Hints win when the browser provides them", () => {
  assert.equal(detectPlatform({ userAgent: UA.linux, uaDataPlatform: "Windows" }), "windows");
  assert.equal(detectPlatform({ userAgent: "", uaDataPlatform: "Android" }), "android");
});

test("anything else gets the web app", () => {
  assert.equal(detectPlatform({ userAgent: UA.linux }), "web");
  assert.equal(detectPlatform({ userAgent: UA.chromebook }), "web");
  assert.equal(detectPlatform({ userAgent: "" }), "web");
});
