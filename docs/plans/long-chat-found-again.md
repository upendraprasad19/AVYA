# A chat message over 500 characters is found again in the cloud (OI-755)

Branch `long-chat-found-again` · tier L (sync) · execution mode: inline · diagnose `docs/diagnoses/2026-12-26-long-chat-message-goes-up-twice-8d40ea.md`

## 1. What is wrong, for a person

A message to the coach may have up to 5,000 characters. The server stores it whole. When the phone lost the answer that carries the message's id, it later looks the message up by its text. It compares the first 500 characters with the whole stored text, so a longer message is never found and goes up a second time.

Who meets it: only a turn whose row in the cloud carries no key of the phone (sent before OI-503, or under a key of an old form). A keyed turn is found by its key first. So it is rare, and the harm is a second row in the cloud: whoever reads the cloud's history finds the exchange twice.

## 2. Facts (read 2026-12-26, `main` at c8f5f34fc)

| # | Fact | Where |
|---|---|---|
| F1 | Two look-ups by text: step 1 in a window around the turn's own instant, step 2 in the last five minutes. Both cut the text at 500 and ask with `eq` | `sync_coach.dart` `_lookupCoachTurnWindowRow`, `_syncCoachInteractions` |
| F2 | The server stores a chat message as it was sent, up to 5,000 characters; the 500 belong to the text of a food entry. Its row carries no key of the phone either, and the old look-up linked a meal typed to the coach to it (F6-4), a long one too, because both sides cut at 500 | `ai-proxy/index.ts` |
| F3 | The text travels in the address of the request. 5,000 Hindi characters make an address of 45,015 characters; the live interface takes 17,000 and refuses 33,000 | measured, read only |
| F4 | A PostgREST `like` with `%`, `_` and the backslash escaped matches every row that begins with the text; `*` is read as `%` too, so it can match more rows, never fewer | tried on PostgREST 12.2 and Postgres 17 with Hindi, quotes, commas, a line break and each of these signs, 2026-12-26 |

## 3. The change

One private reader for both look-ups, `_coachRowsByText`:

- up to 500 characters: both requests are what they were, sign for sign (`eq` with the text; step 1 the ten oldest, step 2 one row without an order);
- longer: `like` with the first 500 characters (`coachLikePrefix`: no half emoji, the three signs escaped), the text is read with the row, and the phone keeps the rows that hold the whole message, and those that hold exactly its first 500 characters, as the old look-up did (the food entry of a long meal text). Where both rows of one turn are there, step 1 takes the nearer, step 2 the older, as for a short text. Step 2 leaves out rows with another turn's key and prefers one no other local turn holds. The ten oldest rows that begin so are read, in step 1 and in step 2.

The address stays about as long as today's longest one: 500 Hindi letters take 4,500 characters, the pattern and the one or two columns more add about twenty. No server change, no key and no stored row changes.

**Weighed and not taken**

| Instead | Why not |
|---|---|
| Asking with the whole text | F3: the server refuses the address of a long Hindi message, then the turn does not go up at all |
| Reading the window without a text filter, comparing on the phone | It reads every message of the window, up to 5,000 characters each, for a filter the server can do |
| Letting the server store 500 characters | The person's message would be cut in their own history |

**What this does not do**

- The server's own look-up of a message sent twice has the same weakness for very long Hindi messages: OI-757, for the next deploy of `ai-proxy`.
- Rows that already stand twice in the cloud stay. None is known: every account is a test account.
- Ten rows are read before the phone compares. Eleven messages of over 500 characters that begin alike within a quarter of an hour would push the right one out, and it would go up again, as today. The day's limit is 7 messages, 20 with PRO. The food entry of a long meal text can be pushed out the same way.
- The text is compared without the blanks around it. A stored short text with a blank at its end is not found, as today; the input bar sends none.
- A photo's caption: the phone's `[Photo] text` and the server's `[Photo: …] text` are compared as before: they never match, short or long (OI-192).

## 4. Tests

`test/sync/coach_late_link_test.dart`, group "a long message", against the stub that filters as PostgREST does (it has learned `like`, and gives back only the columns it was asked for): the escaped beginning; step 1 takes the right row, not a nearer one that only begins the same; step 2 the same; a longer one that begins with the whole of it is left; of two rows with the same long text the older one, and none from before the five minutes; in both steps the food entry of a long meal text; both look-ups fail: the message waits; only the other one is there: the message goes up whole; 500 characters are asked with `eq`, without the text in the answer; step 2 asks for a short text with one row and no order. The other tests of the two look-ups stay as they are.

## 5. For whom, from when

App code only: in the web app at the merge, on a phone with the next build. `disable_coach_turn_time_window` still turns step 1 off.

**No new switch (CLAUDE.md §4.6).** The way for a text of up to 500 characters is the old one, unchanged and pinned by two tests. For a longer text the new way finds what the old one found (the rows that hold exactly the first 500 characters; but for the ten-row limit in section 3) and the whole message besides, so there is nothing the old way could bring back. It only reads. When it finds nothing, the message goes up, as today; when both look-ups fail, it waits for the next pass, as today.

## 6. Way back

Revert the merge.
