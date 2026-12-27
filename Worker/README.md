# Optional personal sync Worker

**The current apps in this repo cannot sync with this Worker.** They use an `/api/todos` API (see [the sync section of the README](../README.md#sync)), while this Worker only serves `/sync` — a different path, requests and record shape.

This example provides a shared, single-user sync endpoint backed by Cloudflare Workers KV. Sync is optional; the app can continue to use local data without it. Anyone with the token can read and modify every record, so use a long random token and keep it private. Each installation should use its own KV namespace and token.

## Setup

1. Install Node.js and Wrangler, and authenticate Wrangler with your Cloudflare account. From this directory, run `npx wrangler kv namespace create SYNC_KV` and put the returned namespace ID in `wrangler.jsonc`.
2. Set a strong secret with `npx wrangler secret put SYNC_TOKEN`. Do not commit the token. For local development, put `SYNC_TOKEN=<your token>` in an untracked `.dev.vars` file.
3. Run `npx wrangler dev` for local development or `npx wrangler deploy` to publish. No deployment is performed by this example.

For details see [KV bindings](https://developers.cloudflare.com/kv/concepts/kv-bindings/) and [Worker secrets](https://developers.cloudflare.com/workers/configuration/secrets/).

## Protocol

Send `Authorization: Bearer <token>` on every request. Missing or incorrect credentials return 401; a missing server secret returns 503. Requests and successful responses use JSON. Both methods return `{ "items": [...] }` containing the records currently visible to the Worker, including tombstones.

- `GET /sync` reads all records.
- `PUT /sync` accepts `{ "items": [...] }` and merges each supplied record by `id`. A newer `updatedAt` replaces the stored record; equal timestamps keep the stored record. IDs are normalized to lowercase. Duplicate IDs in a request are resolved the same way, with the first record winning a tie. The response contains the full visible collection. Invalid input returns 400; requests over 1 MiB return 413. A request may contain at most 1,000 records. A failed request can have partially written records; retry the same data.

Each item has exactly these fields in responses:

```json
{
  "id": "a4a02a37-e287-443c-865b-7f8500147963",
  "title": "Example",
  "notes": "Details",
  "isCompleted": false,
  "kind": "todo",
  "updatedAt": "2026-11-30T12:00:00Z",
  "deleted": false
}
```

`id` is a UUID string; `kind` is `todo` or `note`; `updatedAt` is an ISO 8601 timestamp with a timezone. Changes, including deletions, must advance `updatedAt`. Send deletions as records with `deleted: true` and keep tombstones so offline devices can learn about them. Device clock differences affect which change wins.

**Consistency:** KV reads are eventually consistent and concurrent read/modify/write operations are not atomic. A stale read or simultaneous writes can overwrite a newer record, and a response may temporarily omit a recent change. Therefore this example's timestamp merge is best effort, not a guarantee of last-write-wins. For reliable multi-device conflict resolution, use a strongly consistent store or a Durable Object to serialize writes. See [how KV works](https://developers.cloudflare.com/kv/concepts/how-kv-works/) and [concurrent writes](https://developers.cloudflare.com/kv/api/write-key-value-pairs/#concurrent-writes-to-the-same-key).
