import assert from "node:assert/strict";
import test from "node:test";
import { createSender } from "./transport.ts";

test("createSender coalesces intermediate upserts and delivers remove last", async () => {
  const calls = [];
  const callbacks = [];
  const sender = createSender((file, args, _options, cb) => {
    calls.push({ file, args });
    callbacks.push(cb);
  });

  sender.send({ sequence: 1, state: "working" });
  sender.send({ sequence: 2, state: "working" });
  sender.send({ sequence: 3, state: "idle" });

  assert.equal(calls.length, 1);
  assert.equal(calls[0].file, "noctalia");
  assert.deepEqual(calls[0].args.slice(0, 5), ["msg", "plugin", "local/pi-sessions:service", "all", "upsert"]);
  assert.equal(JSON.parse(calls[0].args[5]).sequence, 1);

  callbacks.shift()();
  await new Promise((r) => setImmediate(r));

  assert.equal(calls.length, 2);
  assert.equal(JSON.parse(calls[1].args[5]).sequence, 3);

  const closing = sender.close({ sequence: 4 });
  sender.send({ sequence: 5 });

  callbacks.shift()();
  await new Promise((r) => setImmediate(r));

  assert.equal(calls.length, 3);
  assert.equal(calls[2].args[4], "remove");
  assert.equal(JSON.parse(calls[2].args[5]).sequence, 4);

  callbacks.shift()();
  await closing;
  assert.equal(calls.length, 3);
});
