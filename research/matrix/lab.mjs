import * as sdk from "matrix-js-sdk";
import { readFileSync } from "node:fs";
import { randomUUID } from "node:crypto";
import assert from "node:assert/strict";
const creds = JSON.parse(readFileSync(0)),
  baseUrl = "http://127.0.0.1:18090";
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
async function until(f, label) {
  for (let i = 0; i < 100; i++) {
    if (await f()) return;
    await sleep(200);
  }
  throw Error(label);
}
async function login(user) {
  const auth = await sdk
    .createClient({ baseUrl })
    .login("m.login.password", { user, password: creds[user] });
  const c = sdk.createClient({
    baseUrl,
    userId: auth.user_id,
    deviceId: auth.device_id,
    accessToken: auth.access_token,
  });
  await c.initRustCrypto({ useIndexedDB: false });
  await c.startClient({ initialSyncLimit: 5 });
  await until(
    () => c.getSyncState() === "SYNCING" || c.getSyncState() === "PREPARED",
    "sync",
  );
  return c;
}
async function run() {
  const a = await login("alice"),
    b = await login("bob"),
    x = await login("bob");
  console.log("LAB ready");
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
  await sleep(3000);
  const markers = [];
  async function send(from, to) {
    const body = "synthetic-" + randomUUID();
    markers.push(body);
    const { event_id: e } = await from.sendTextMessage(id, body);
    for (const c of to)
      await until(
        () => c.getRoom(id)?.findEventById(e)?.getContent().body === body,
        "receive",
      );
    const wire = await from.fetchRoomEvent(id, e);
    const { DatabaseSync } = await import("node:sqlite");
    const sql = new DatabaseSync("homeserver.db", { readOnly: true });
    const stored = JSON.parse(
      sql.prepare("select json from event_json where event_id=?").get(e).json,
    );
    sql.close();
    assert.equal(stored.content.ciphertext, wire.content.ciphertext);
    assert(!JSON.stringify(stored).includes(body));
    assert.equal(wire.type, "m.room.encrypted");
    assert(!JSON.stringify(wire).includes(body));
    return wire;
  }
  const first = await send(a, [b, x]);
  await send(b, [a]);
  console.log("LAB encrypted both directions");
  const old = x.getAccessToken();
  const resp = await fetch(baseUrl + "/_matrix/client/v3/logout", {
    method: "POST",
    headers: {
      Authorization: "Bearer " + old,
      "Content-Type": "application/json",
    },
    body: "{}",
  });
  assert(resp.ok);
  assert.equal(
    (
      await fetch(baseUrl + "/_matrix/client/v3/account/whoami", {
        headers: { Authorization: "Bearer " + old },
      })
    ).status,
    401,
  );
  await until(
    async () =>
      !(await b.getDevices()).devices.some(
        (d) => d.device_id === x.getDeviceId(),
      ),
    "revocation",
  );
  await sleep(3000);
  await a.getCrypto().forceDiscardSession(id);
  const next = await send(a, [b]);
  assert.notEqual(first.content.session_id, next.content.session_id);
  const keys = await x.getCrypto().exportRoomKeys();
  assert(keys.some((k) => k.session_id === first.content.session_id));
  assert(!keys.some((k) => k.session_id === next.content.session_id));
  const probe = new sdk.MatrixEvent({ ...next, room_id: id });
  await x.decryptEventIfNeeded(probe);
  assert(probe.isDecryptionFailure());
  assert(!JSON.stringify(probe.getContent()).includes(markers[2]));
  console.log("LAB revoked and rotated");
  const db = Buffer.concat(
    ["homeserver.db", "homeserver.db-wal"].map((f) => readFileSync(f)),
  );
  for (const body of markers) assert(!db.includes(Buffer.from(body)));
  console.log("LAB sqlite marker absent");
}
run()
  .then(() => process.exit(0))
  .catch(() => {
    console.error("LAB FAILED");
    process.exit(1);
  });
