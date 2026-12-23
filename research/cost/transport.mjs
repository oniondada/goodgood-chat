import * as sdk from "matrix-js-sdk";
import assert from "node:assert/strict";
import { spawn } from "node:child_process";
import { createInterface } from "node:readline";
import { readFileSync, readdirSync } from "node:fs";
import { randomUUID } from "node:crypto";
import { DatabaseSync } from "node:sqlite";
const { creds, payload, probe } = JSON.parse(readFileSync(0));
const baseUrl = "http://127.0.0.1:18090";
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
const control = spawn(probe, ["control"], {
  stdio: ["pipe", "pipe", "inherit"],
});
const replies = createInterface({ input: control.stdout })[
  Symbol.asyncIterator
]();
async function check(op = "check") {
  control.stdin.write(op + "\n");
  return (await replies.next()).value;
}
function report(obj) {
  console.log("METRIC " + JSON.stringify(obj));
}
async function until(f, label) {
  for (let i = 0; i < 2000; i++) {
    if (await f()) return;
    await sleep(10);
  }
  throw Error(label);
}
let disconnected = false,
  held = 0;
async function gated(url, opts) {
  const sync = String(url).includes("/sync?");
  if (sync && disconnected) {
    held++;
    throw new TypeError("synthetic offline");
  }
  const response = await fetch(url, opts);
  if (sync && disconnected) {
    held++;
    throw new TypeError("synthetic sync interrupted");
  }
  return response;
}
async function login(user, gate = false) {
  const auth = await sdk
    .createClient({ baseUrl })
    .login("m.login.password", { user, password: creds[user] });
  const c = sdk.createClient({
    baseUrl,
    userId: auth.user_id,
    deviceId: auth.device_id,
    accessToken: auth.access_token,
    fetchFn: gate ? gated : fetch,
  });
  await c.initRustCrypto({ useIndexedDB: false });
  await c.startClient({ initialSyncLimit: 5 });
  await until(() => ["SYNCING", "PREPARED"].includes(c.getSyncState()), "sync");
  return c;
}
async function verify(c, peer) {
  const crypto = c.getCrypto(),
    user = peer.getUserId(),
    device = peer.getDeviceId();
  const expected = (await peer.getCrypto().getOwnDeviceKeys()).ed25519;
  const known = (await crypto.getUserDeviceInfo([user], true))
    .get(user)
    .get(device)
    .getFingerprint();
  // In-process comparison substitutes for the users' independent trusted channel.
  const matches = (value) => value === known;
  assert(!matches("incorrect"));
  assert(matches(expected));
  await crypto.setDeviceVerified(user, device, true);
  assert((await crypto.getDeviceVerificationStatus(user, device)).isVerified());
}
async function run() {
  assert.equal((await replies.next()).value, "READY");
  const a = await login("alice"),
    b = await login("bob"),
    x = await login("bob", true);
  const { room_id: id } = await a.createRoom({
    preset: "private_chat",
    invite: [b.getUserId()],
    initial_state: [
      {
        type: "m.room.encryption",
        state_key: "",
        content: { algorithm: "m.megolm.v1.aes-sha2" },
      },
    ],
  });
  await b.joinRoom(id);
  for (const c of [a, b, x])
    await until(() => c.getRoom(id)?.getJoinedMemberCount() === 2, "join");
  await until(async () => {
    for (const c of [a, b, x]) {
      const map = await c
        .getCrypto()
        .getUserDeviceInfo([a.getUserId(), b.getUserId()], true);
      if (
        !map.get(b.getUserId())?.has(x.getDeviceId()) ||
        !map.get(b.getUserId())?.has(b.getDeviceId()) ||
        !map.get(a.getUserId())?.has(a.getDeviceId())
      )
        return false;
    }
    return true;
  }, "devices");
  for (const [c, p] of [
    [a, b],
    [a, x],
    [b, a],
    [x, a],
    [b, x],
    [x, b],
  ])
    await verify(c, p);
  report({ ready: true });
  const sql = new DatabaseSync("homeserver.db", { readOnly: true });
  const markers = [],
    samples = [];
  const received = (c, e, body) =>
    c.getRoom(id)?.findEventById(e)?.getContent().body === body;
  async function send(from, to, body, measure = false) {
    markers.push(body);
    const txn = randomUUID(),
      start = performance.now();
    assert.equal(await check(), "ALLOW");
    const { event_id: e } = await from.sendTextMessage(id, body, txn);
    while (!to.every((c) => received(c, e, body))) {
      if (performance.now() - start > 15000) throw Error("delivery");
      await sleep(1);
    }
    if (measure) samples.push(performance.now() - start);
    const stored = JSON.parse(
      sql.prepare("select json from event_json where event_id=?").get(e).json,
    );
    assert.equal(stored.type, "m.room.encrypted");
    assert(stored.content.ciphertext && !JSON.stringify(stored).includes(body));
    return { stored, txn, e };
  }
  const events = [];
  for (const [i, body] of payload.entries())
    events.push(await send(i % 2 ? b : a, i % 2 ? [a, x] : [b, x], body, true));
  const helper =
    Number(
      readFileSync("/proc/" + control.pid + "/status", "utf8").match(
        /VmRSS:\s+(\d+)/,
      )[1],
    ) * 1024;
  report({ samples, clientRSS: process.memoryUsage().rss, helper });
  const first = events[0];
  // Retry the original encrypted PUT using the same SDK transaction ID.
  const replay = await fetch(
    baseUrl +
      "/_matrix/client/v3/rooms/" +
      encodeURIComponent(id) +
      "/send/m.room.encrypted/" +
      first.txn,
    {
      method: "PUT",
      headers: {
        Authorization: "Bearer " + a.getAccessToken(),
        "Content-Type": "application/json",
      },
      body: JSON.stringify(first.stored.content),
    },
  );
  assert.equal((await replay.json()).event_id, first.e);
  const count = () =>
    sql
      .prepare(
        "select count(*) as n from events where room_id=? and type='m.room.encrypted'",
      )
      .get(id).n;
  assert.equal(count(), payload.length);
  disconnected = true;
  const late = randomUUID();
  const pending = await send(a, [b], late);
  await until(() => held > 0, "sync gate");
  assert(!received(x, pending.e, late));
  disconnected = false;
  x.retryImmediately();
  await until(() => received(x, pending.e, late), "catchup");
  const old = x.getAccessToken();
  const headers = {
    Authorization: "Bearer " + old,
    "Content-Type": "application/json",
  };
  assert(
    (
      await fetch(baseUrl + "/_matrix/client/v3/logout", {
        method: "POST",
        headers,
        body: "{}",
      })
    ).ok,
  );
  assert.equal(
    (await fetch(baseUrl + "/_matrix/client/v3/account/whoami", { headers }))
      .status,
    401,
  );
  await until(
    async () =>
      !(await b.getDevices()).devices.some(
        (d) => d.device_id === x.getDeviceId(),
      ),
    "logout",
  );
  await sleep(2500);
  await a.getCrypto().forceDiscardSession(id);
  const next = (await send(a, [b], randomUUID())).stored;
  assert.notEqual(next.content.session_id, first.stored.content.session_id);
  const keys = await x.getCrypto().exportRoomKeys();
  assert(keys.some((k) => k.session_id === first.stored.content.session_id));
  assert(!keys.some((k) => k.session_id === next.content.session_id));
  const event = new sdk.MatrixEvent(next);
  await x.decryptEventIfNeeded(event);
  assert(event.isDecryptionFailure());
  assert.equal(await check("block"), "DENY");
  await assert.rejects(
    send(a, [b], randomUUID()),
    (e) => e.code === "ERR_ASSERTION" && e.actual === "DENY",
  );
  markers.pop();
  assert.equal(count(), payload.length + 2);
  sql.close();
  const db = Buffer.concat(
    readdirSync(".")
      .filter((s) => /^(control|homeserver)\.db/.test(s))
      .map((f) => readFileSync(f)),
  );
  for (const body of markers) assert(!db.includes(Buffer.from(body)));
  const go = new DatabaseSync("control.db", { readOnly: true });
  assert.equal(go.prepare("select count(*) as n from texts").get().n, 0);
  go.close();
  report({ verified: true, held, events: markers.length });
}
run()
  .then(() => process.exit(0))
  .catch((e) => {
    report({
      error: e.name,
      line: e.stack
        ?.split("\n")
        .find((l) => l.includes("transport.mjs"))
        ?.split("transport.mjs:")
        .at(-1),
    });
    process.exit(1);
  });
