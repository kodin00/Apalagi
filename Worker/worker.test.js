import test from "node:test";
import assert from "node:assert/strict";
import { webcrypto, timingSafeEqual } from "node:crypto";
import worker from "./src/index.js";

Object.defineProperty(globalThis, "crypto", { value: webcrypto, configurable: true });
webcrypto.subtle.timingSafeEqual = (a, b) => timingSafeEqual(a, b);

function namespace() {
    const entries = new Map();
    return {
        async get(key) { return entries.has(key) ? JSON.parse(entries.get(key)) : null; },
        async put(key, value) { entries.set(key, value); },
        async list() { return { keys: [...entries.keys()].map(name => ({ name })), list_complete: true }; }
    };
}

const item = { id: "a4a02a37-e287-443c-865b-7f8500147963", title: "First", notes: "", isCompleted: false, kind: "todo", updatedAt: "2026-11-30T12:00:00Z", deleted: false };
function request(method, body, token = "secret") {
    return new Request("https://example.test/sync", { method, headers: { Authorization: `Bearer ${token}` }, ...(body === undefined ? {} : { body: JSON.stringify(body) }) });
}

test("authenticates and merges records including tombstones", async () => {
    const env = { SYNC_TOKEN: "secret", SYNC_KV: namespace() };
    assert.equal((await worker.fetch(request("GET", undefined, "wrong"), env)).status, 401);
    assert.equal((await worker.fetch(request("PUT", { items: [item] }), env)).status, 200);
    const older = { ...item, title: "Older", updatedAt: "2026-11-29T12:00:00Z" };
    let result = await (await worker.fetch(request("PUT", { items: [older] }), env)).json();
    assert.equal(result.items[0].title, "First");
    const deleted = { ...item, deleted: true, updatedAt: "2026-12-01T12:00:00Z" };
    result = await (await worker.fetch(request("PUT", { items: [deleted] }), env)).json();
    assert.equal(result.items[0].deleted, true);
    assert.equal((await (await worker.fetch(request("GET"), env)).json()).items.length, 1);
    assert.equal((await worker.fetch(request("PUT", { items: [{ ...item, kind: "bad" }] }), env)).status, 400);
    assert.equal((await worker.fetch(request("GET"), { SYNC_KV: env.SYNC_KV })).status, 503);
});
