import { assertEquals, assertStringIncludes } from "https://deno.land/std@0.224.0/assert/mod.ts";
import { createClient } from "https://esm.sh/@supabase/supabase-js@2.39.3";
import { fetchSickToday } from "./sick_today.ts";

const A = "aaaaaaaa-0000-0000-0000-000000000001";
const B = "aaaaaaaa-0000-0000-0000-000000000002";

function client(answer: (url: URL) => Response) {
  const urls: URL[] = [];
  const db = createClient("http://stub.local", "k", {
    auth: { persistSession: false, autoRefreshToken: false },
    global: {
      fetch: (input: Request | URL | string) => {
        const url = new URL(input instanceof Request ? input.url : String(input));
        urls.push(url);
        return Promise.resolve(answer(url));
      },
    },
  });
  return { db, urls };
}

Deno.test("asks for today's day that was not ended, of the users given", async () => {
  const { db, urls } = client((url) =>
    Response.json(url.searchParams.get("offset") === "0" || !url.searchParams.has("offset") ? [{ user_id: B }] : [])
  );
  assertEquals(await fetchSickToday(db, [A, B], "2026-12-29"), new Set([B]));
  const q = urls[0].searchParams;
  assertEquals(urls[0].pathname, "/rest/v1/user_sick_days");
  assertEquals(q.get("select"), "user_id");
  assertStringIncludes(q.get("user_id")!, A);
  assertEquals(q.getAll("days"), ['cs.{"2026-12-29":{}}', 'not.cs.{"2026-12-29":{"e":true}}']);
});

Deno.test("nobody given: nothing asked; a failed read mutes nobody", async () => {
  const none = client(() => Response.json([]));
  assertEquals(await fetchSickToday(none.db, [], "2026-12-29"), new Set());
  assertEquals(none.urls.length, 0);
  const down = client(() => Response.json({ message: "down" }, { status: 500 }));
  assertEquals(await fetchSickToday(down.db, [A], "2026-12-29"), new Set());
});

Deno.test("the reminders that read no schedule ask it before they send", async () => {
  // re-engagement: its own index_test.ts runs it with somebody sick.
  for (const fn of ["protein-gap-alert"]) {
    const src = await Deno.readTextFile(new URL(`../${fn}/index.ts`, import.meta.url));
    const asked = src.indexOf("await fetchSickToday(supabase,");
    const skipped = src.indexOf("if (sickToday.has(userId))");
    const claimed = src.indexOf("await shouldSendProactive(supabase, userId");
    assertEquals([asked > 0, skipped > asked, claimed > skipped], [true, true, true], fn);
  }
});
