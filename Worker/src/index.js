const PREFIX = "item:";
const MAX_BODY_BYTES = 1024 * 1024;
const MAX_ITEMS = 1000;
const encoder = new TextEncoder();

function response(body, status = 200) {
    return Response.json(body, { status, headers: { "Cache-Control": "no-store" } });
}

function authorized(request, secret) {
    if (typeof secret !== "string" || !secret) return false;
    const header = request.headers.get("Authorization") || "";
    const supplied = header.startsWith("Bearer ") ? header.slice(7) : "";
    const expectedBytes = encoder.encode(secret);
    const suppliedBytes = encoder.encode(supplied);
    return expectedBytes.length === suppliedBytes.length &&
        crypto.subtle.timingSafeEqual(expectedBytes, suppliedBytes);
}

function validItem(item) {
    return item && typeof item === "object" && !Array.isArray(item) &&
        typeof item.id === "string" && /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(item.id) &&
        typeof item.title === "string" && typeof item.notes === "string" &&
        typeof item.isCompleted === "boolean" && (item.kind === "todo" || item.kind === "note") &&
        typeof item.updatedAt === "string" && /^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}(?:\.\d+)?(?:Z|[+-]\d{2}:\d{2})$/.test(item.updatedAt) &&
        Number.isFinite(Date.parse(item.updatedAt)) && typeof item.deleted === "boolean";
}

async function readBody(request) {
    if (!request.body) return null;
    const reader = request.body.getReader();
    const chunks = [];
    let size = 0;
    while (true) {
        const { done, value } = await reader.read();
        if (done) break;
        size += value.byteLength;
        if (size > MAX_BODY_BYTES) {
            await reader.cancel();
            throw new RangeError("Request body too large");
        }
        chunks.push(value);
    }
    const data = new Uint8Array(size);
    let offset = 0;
    for (const chunk of chunks) {
        data.set(chunk, offset);
        offset += chunk.byteLength;
    }
    return JSON.parse(new TextDecoder().decode(data));
}

async function allItems(namespace) {
    const items = [];
    let cursor;
    do {
        const page = await namespace.list({ prefix: PREFIX, cursor });
        const values = await Promise.all(page.keys.map(key => namespace.get(key.name, "json")));
        items.push(...values.filter(value => value !== null));
        cursor = page.list_complete ? undefined : page.cursor;
    } while (cursor);
    return items;
}

export default {
    async fetch(request, env) {
        if (!env.SYNC_TOKEN) return response({ error: "Server authentication is not configured" }, 503);
        if (!authorized(request, env.SYNC_TOKEN)) return response({ error: "Unauthorized" }, 401);
        if (new URL(request.url).pathname !== "/sync") return response({ error: "Not found" }, 404);
        if (request.method !== "GET" && request.method !== "PUT") {
            return response({ error: "Method not allowed" }, 405);
        }
        try {
            if (request.method === "PUT") {
                let body;
                try {
                    body = await readBody(request);
                } catch (error) {
                    return response({ error: error instanceof RangeError ? "Request body too large" : "Invalid JSON" }, error instanceof RangeError ? 413 : 400);
                }
                if (!body || !Array.isArray(body.items) || body.items.length > MAX_ITEMS || !body.items.every(validItem)) {
                    return response({ error: "Invalid items" }, 400);
                }
                const incoming = new Map();
                for (const item of body.items) {
                    const id = item.id.toLowerCase();
                    const previous = incoming.get(id);
                    if (!previous || Date.parse(item.updatedAt) > Date.parse(previous.updatedAt)) {
                        incoming.set(id, { id, title: item.title, notes: item.notes, isCompleted: item.isCompleted, kind: item.kind, updatedAt: item.updatedAt, deleted: item.deleted });
                    }
                }
                for (const [id, item] of incoming) {
                    const key = PREFIX + id;
                    const existing = await env.SYNC_KV.get(key, "json");
                    if (!existing || Date.parse(item.updatedAt) > Date.parse(existing.updatedAt)) {
                        await env.SYNC_KV.put(key, JSON.stringify(item));
                    }
                }
            }
            return response({ items: await allItems(env.SYNC_KV) });
        } catch (error) {
            console.error(JSON.stringify({ message: "Sync storage failure", error: String(error) }));
            return response({ error: "Sync unavailable" }, 500);
        }
    }
};
