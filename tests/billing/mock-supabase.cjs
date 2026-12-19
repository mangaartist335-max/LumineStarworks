// A tiny stand-in for Supabase (Auth + PostgREST) with an in-memory
// database, just enough for BuildBrief's routes, sign-in and the phone app.
// Exposes a control API on /__test for the test script to seed and inspect
// data. Seeded users sign in with their `password` (default below).
const http = require("node:http");

const db = { subscriptions: [], generation_events: [], projects: [], profiles: [] };
const users = new Map(); // token -> user
const deletedUsers = [];
const requests = [];
const signups = []; // { email, data } for each sign-up attempt
const recoveries = []; // emails that asked for a password reset
const DEFAULT_PASSWORD = "correct-horse-battery";

function userJson(user) {
  return {
    id: user.id, email: user.email, aud: "authenticated", role: "authenticated",
    app_metadata: { provider: "email" }, user_metadata: user.metadata || {}, created_at: "2026-01-01T00:00:00Z",
  };
}

function sessionFor(user) {
  return {
    access_token: user.token, refresh_token: `refresh-${user.token}`, token_type: "bearer",
    expires_in: 3600, expires_at: Math.floor(Date.now() / 1000) + 3600, user: userJson(user),
  };
}

function parseFilters(params) {
  const filters = [];
  for (const [key, raw] of params) {
    if (["select", "on_conflict", "order", "limit", "offset", "columns"].includes(key)) continue;
    const m = /^(eq|neq|gte|lte|gt|lt|in|is)\.(.*)$/.exec(raw);
    if (!m) continue;
    filters.push({ key, op: m[1], value: m[2] });
  }
  return filters;
}

function matches(row, filters) {
  return filters.every(({ key, op, value }) => {
    const v = row[key];
    switch (op) {
      case "eq": return String(v) === decodeURIComponent(value);
      case "neq": return String(v) !== decodeURIComponent(value);
      case "in": return value.replace(/^\(|\)$/g, "").split(",").map((s) => s.replace(/^"|"$/g, "")).includes(String(v));
      case "gte": return String(v) >= decodeURIComponent(value);
      case "lte": return String(v) <= decodeURIComponent(value);
      case "is": return value === "null" ? v == null : String(v) === value;
      default: return true;
    }
  });
}

function project(row, select) {
  if (!select || select === "*") return row;
  const out = {};
  for (const col of select.split(",").map((c) => c.trim())) {
    const [name] = col.split(":");
    out[name] = row[name] ?? null;
  }
  return out;
}

function send(res, status, body, headers = {}) {
  res.writeHead(status, { "content-type": "application/json", ...headers });
  res.end(body === undefined ? "" : JSON.stringify(body));
}

const server = http.createServer((req, res) => {
  let raw = "";
  req.on("data", (c) => (raw += c));
  req.on("end", () => {
    const url = new URL(req.url, "http://x");
    requests.push({ method: req.method, path: url.pathname, query: url.search });

    // ---- test control
    if (url.pathname === "/__test/state") return send(res, 200, { db, deletedUsers, requests, signups, recoveries });
    if (url.pathname === "/__test/seed") {
      const body = JSON.parse(raw || "{}");
      deletedUsers.length = 0;
      signups.length = 0;
      recoveries.length = 0;
      for (const [table, rows] of Object.entries(body.tables || {})) db[table] = rows;
      for (const u of body.users || []) users.set(u.token, u);
      return send(res, 200, { ok: true });
    }

    // ---- auth
    const token = (req.headers.authorization || "").replace(/^Bearer\s+/i, "");
    if (url.pathname === "/auth/v1/user") {
      const user = users.get(token);
      if (!user) return send(res, 401, { code: 401, msg: "invalid JWT" });
      return send(res, 200, userJson(user));
    }
    if (url.pathname === "/auth/v1/token" && req.method === "POST") {
      const body = JSON.parse(raw || "{}");
      const grant = url.searchParams.get("grant_type");
      let user;
      if (grant === "password") {
        user = [...users.values()].find((u) => u.email === body.email);
        if (!user || body.password !== (user.password || DEFAULT_PASSWORD)) {
          return send(res, 400, { code: 400, error_code: "invalid_credentials", msg: "Invalid login credentials" });
        }
      } else if (grant === "refresh_token") {
        user = [...users.values()].find((u) => `refresh-${u.token}` === body.refresh_token);
        if (!user) return send(res, 400, { code: 400, error_code: "refresh_token_not_found", msg: "Invalid Refresh Token: Refresh Token Not Found" });
      } else {
        return send(res, 400, { code: 400, msg: "unsupported grant type" });
      }
      return send(res, 200, sessionFor(user));
    }
    if (url.pathname === "/auth/v1/signup" && req.method === "POST") {
      // Email confirmation is on (as in production), so no session yet.
      const body = JSON.parse(raw || "{}");
      signups.push({ email: body.email, data: body.data || {} });
      const now = new Date().toISOString();
      return send(res, 200, {
        id: `new-${signups.length}`, email: body.email, aud: "authenticated", role: "",
        user_metadata: body.data || {}, identities: [{ provider: "email" }], created_at: now, confirmation_sent_at: now,
      });
    }
    if (url.pathname === "/auth/v1/recover" && req.method === "POST") {
      recoveries.push(JSON.parse(raw || "{}").email);
      return send(res, 200, {});
    }
    if (url.pathname === "/auth/v1/logout") return send(res, 204);
    const adminDelete = /^\/auth\/v1\/admin\/users\/([^/]+)$/.exec(url.pathname);
    if (adminDelete && req.method === "DELETE") {
      if (token !== "service-key") return send(res, 403, { msg: "not admin" });
      deletedUsers.push(adminDelete[1]);
      for (const t of Object.keys(db)) db[t] = db[t].filter((r) => r.user_id !== adminDelete[1] && r.id !== adminDelete[1]);
      return send(res, 200, {});
    }

    // ---- PostgREST
    const rest = /^\/rest\/v1\/(\w+)$/.exec(url.pathname);
    if (!rest) return send(res, 404, { message: "not found" });
    const table = rest[1];
    if (!db[table]) return send(res, 404, { code: "PGRST205", message: `no table ${table}` });
    const isService = token === "service-key";
    const caller = users.get(token);
    // Row level security, roughly: users only see and touch their own rows.
    const visible = (row) => isService || (caller && (row.user_id === caller.id || row.id === caller.id));
    const filters = parseFilters(url.searchParams);
    const prefer = req.headers.prefer || "";

    if (req.method === "GET" || req.method === "HEAD") {
      const rows = db[table].filter(visible).filter((r) => matches(r, filters));
      const headers = /count=exact/.test(prefer) ? { "content-range": `*/${rows.length}` } : {};
      if (req.method === "HEAD") { res.writeHead(200, headers); return res.end(); }
      return send(res, 200, rows.map((r) => project(r, url.searchParams.get("select"))), headers);
    }
    if (req.method === "POST") {
      const body = JSON.parse(raw);
      const items = Array.isArray(body) ? body : [body];
      for (const item of items) {
        if (table === "subscriptions" && !isService) return send(res, 403, { code: "42501", message: "permission denied" });
        if (!isService && item.user_id !== caller?.id) return send(res, 403, { code: "42501", message: "row-level security" });
        if (table === "subscriptions" && deletedUsers.includes(item.user_id)) {
          return send(res, 409, { code: "23503", message: "violates foreign key constraint" });
        }
        const conflict = url.searchParams.get("on_conflict");
        const existing = conflict ? db[table].find((r) => r[conflict] === item[conflict]) : null;
        if (existing && /merge-duplicates/.test(prefer)) Object.assign(existing, item);
        else db[table].push({ id: item.id ?? `${table}-${db[table].length + 1}`, created_at: new Date().toISOString(), ...item });
      }
      return send(res, 201, /return=representation/.test(prefer) ? items : undefined);
    }
    if (req.method === "PATCH") {
      const body = JSON.parse(raw);
      if (table === "subscriptions" && !isService) return send(res, 403, { code: "42501", message: "permission denied" });
      for (const row of db[table].filter(visible).filter((r) => matches(r, filters))) Object.assign(row, body);
      return send(res, 204);
    }
    return send(res, 405, { message: "method" });
  });
});

server.listen(Number(process.env.PORT || 54321), () => console.log("mock supabase ready"));
