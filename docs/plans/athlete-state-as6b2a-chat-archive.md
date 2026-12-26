# AS6b-2a: the nightly chat summary deletes nothing it has not kept (OI-398)

Date: 2026-12-24 (v5: the always-on half of the former AS6b-2, after three independent reviews, the staged code review and two hermes seats; the summary that carries on is AS6b-2b, its own plan). Design: `docs/superpowers/specs/2026-12-19-athlete-state-personalisation-design.md`, AS6b, decision 29. OI-398, which closes when it is deployed. Tier `catastrophic` (`rolling-context` deletes chat rows): staged review and hermes pass too. One Edge Function changes; its deploy waits for the founder's own go. No migration, no app change, and no switch: each part keeps rows where today's job deletes them, so an off position would only bring the faults back.

**One sentence.** Tonight's job may delete a chat message only when that message is in the coach's memory, stores each message there once, and never replaces a good summary by a fragment.

## Today (read 2026-12-24)
`rolling-context`, 02:30 IST, for users with 50 or more rows in `ai_coach_interactions` (all channels but `app_event`, so logged foods and weekly reports too): embeds all but the newest 10 into `memory_embeddings`, has the model summarise them, stores `fitness_summary` in the day's `user_daily_snapshots` row, deletes the rows.
- **F1** The text for the summary is cut at 32,000 characters from the END (`sanitizeBlock`), the rows whose text was cut are deleted with the rest.
- **F2** The read of the day's row ignores its error (`.single()`): after a failed read the whole `snapshot_json` of that day is written back as four keys.
- **F3** Any text counts as a summary. One of the 14 live ones has 40 characters, one 54.
- **F4** `errors` goes into the HTTP body, which nobody keeps; `cron_call_log` says success.
- **F5** An insert into `memory_embeddings` that fails returns `{error}`, which nobody reads: the row counts as embedded and is deleted. The same for a row whose embedding could not be computed.
- **F6 (OI-398)** 1,527 archived rows hold 187 different texts. Until 4 October the phone sent deleted rows up again and each came back under its old id; and a chat turn is already embedded when it happens (`ai-proxy`): 60 of the 187 stand there twice for that reason alone. The coach is given its 5 nearest memories: for the tester with the most copies they are 2.3 different texts on average.

**Who it touches tonight**: nobody. The fullest user has 48 rows. The most one user wrote in a day is 7,600 characters, so a backlog that never drains (more than 28,000 a day) does not exist today; its rows would wait undeleted, not get lost.

## What changes
The body of the loop moves into an exported `archiveUser(client, userId, snapshotDate, deps)`, `deps = { embed, chat }` with the real ones as default (the chat reaches the model call under the name `geminiChatFn`, which the retry gates know); `serve` goes behind `import.meta.main`, as in `daily-snapshot`. The delete stays a literal chain in `index.ts`.
1. **Batch.** From the rows to archive, oldest first, the longest run whose text for the summary, rendered as it is sent, fits 28,000 characters together; at least one row (the longest live row has 4,238; the question is capped at 5,000). Rows of a failed reply (`model_used = 'failed'`) inside the run count nothing and go with it, as today: the reply is the hard-coded apology, and the user's question is lost with it (accepted then and now; none is live). A run of failed replies alone: nothing happens, as today. The rest waits for the next night, if the user is still at 50.
2. **Kept once.** The user's `conversation` memories since the oldest row of the batch are read (paged). A row is already kept when one of them carries its id or its text, or its whole text followed by " [" (`ai-proxy` adds a bracket for queued actions; whatever follows, that memory holds the row's words). Only the others are embedded; a text counts as kept only after its insert succeeded. A failed read: embed all, as today.
3. **Deleted only when kept.** A row whose embedding or insert failed is summarised but not deleted; the next run tries it again. A text the model refuses for its length (it reads 2,048 tokens) is embedded by its first 1,500 characters (never half a character) and kept whole, so no row can be stuck for its size. So: a deleted row is in `memory_embeddings`, or was a failed reply.
4. **The summary.** Under 200 characters it is refused: nothing stored, nothing deleted, again tomorrow with the rows that came since. When more rows wait behind the batch, tomorrow's would be the same one every night: then its kept rows go all the same (they are in the memory) and the last good summary stays. No cut at a sentence end (it would cut "72.5 kg" and lists).
5. **The store.** Read with `maybeSingle()`; an error means nothing stored and nothing deleted for this user; written through `mergeSnapshotJson`.
6. **Recorded.** Any trouble puts an `errorSummary` on the run's `cron_call_log` row, which stays `success`: counts by kind (`embed_failed 3, summary_refused 1 (5 users)`), no ids, no text. No alert reads it: it answers the question afterwards. The function's own log names an error by its code and message, never by its details (Postgres puts the refused row, a user's words, there).
7. **Dated by the day it was said.** The memory carries the turn's own `created_at` and IST date: the coach is shown that day beside it, and today it sees the night of the archive.

Order as today: embed, summarise, store, delete. The prompt, the 300 tokens, the 15 seconds, one retry, the alert when Gemini is exhausted, the thresholds 50 and 10: unchanged.

## What a user sees
Nothing new. Over time the coach's five memories are five different ones. The copies already there stay until the founder decides about deleting them (a live data change, on the list).

## Risks
- A user refused every night costs one model call a night and is counted in the log row, while the batch is all there is to archive: it grows with each new message. A full batch moves on (4).
- When the embedding service is down, the summary is still made and nothing is deleted; the next night makes it again from the same rows, and a text over 1,500 characters is asked for twice. Afterwards a backlog drains at 28,000 characters a night against 7,600 written.
- When the same rows are summarised on two nights, the second summary does not hold what the first night's deleted rows said: today's behaviour, and what AS6b-2b changes.
- Two runs at once (somebody posts by hand at 02:30) can keep a turn twice; no turn is lost. There is no unique key behind it.
- A turn whose whole text is the beginning of another one's, followed by " [", counts as kept: its words are held, its own day is not.
- Two rows with the same text (the same food logged twice) become one memory. Wanted.
- The store is still read, then write: a phone that sends its day between the two can lose the four keys of that day. Milliseconds, at 02:30.
- Run time: fewer embeddings than today, one more read per user.

## Pins that move (repointed, never loosened)
`rolling-context/index_test.ts` (signature and call of `summarizeMessages`, its last return, the header); `_shared/gemini3_callsites_test.ts:134-145` (the `forMemory` filter, its loop, the call, `idsToDelete`); `_shared/gemini_backoff_retry_test.ts` (one chat call, `retries: 1` within its window; it knows `geminiChatFn`); `test/contracts/blast_radius_data_deleting_paths_catastrophic_test.dart` (the delete chain; its header says "a turn whose embedding failed is deleted all the same": no longer true); `test/contracts/rolling_context_excludes_app_event_test.dart` (reads only `index.ts`: no new read of `ai_coach_interactions`); `prompt_sites_sanitized.test.ts`; `scripts/check_unbounded_cron_reads.dart` (the new read is paged).
Docs: the comment at `docs/blast_radius.yaml:68-70` (says that a turn whose embedding failed is deleted all the same), `functions-detail.md`, functions `CLAUDE.md`, `ai.md`, sot_registry (`fitness_summary`; the new reader of `memory_embeddings`), `snapshot_contract.yaml`, CRON_REGISTRY, a diagnose document (F1 to F6), OI-398 (stays open until the deploy), the context-artifact sizes, the design's AS6b row (this half is always on). `coach-one-rule.md` keeps its `none:` row: no number of the app is stated. (`functions-detail.md` needed no change.)

## Tests (each mutated once)
A fake client that keeps real rows and applies `eq`, `neq`, `gte`, `in`, `order`, `range`, `single`/`maybeSingle` (no row and an error are two things), `insert`, `upsert` (replaces the column) and `delete`, with its own self-test. `archiveUser` through it, `embed` and `chat` faked:
- 60 short rows: 50 kept in memory, summarised, stored, deleted, 10 left, in that order. 60 rows of 900: the oldest that fit, each of them whole in the prompt, the others untouched. One row of 9,000 among them. 49 rows, 50 rows. A failed reply inside the batch, and as its first and last row.
- Memory: a row there by id, by text, by text and bracket; another user's same text does not count; an older one than the batch does not; two rows of one text; the read fails; a text too long for the model.
- An embedding that is null, an insert with an error, one that throws: that row stays, the others go.
- No answer, 199 characters, 200; the day's row: absent, present (its other keys survive), the read fails, the write fails; a delete batch fails.
- The log row: clean run, one kind, several; no id and no text in it.
- The whole `geminiChat` argument equals a copy recorded from `origin/main`'s source by running it, but for the random marker.

## After the deploy (its own founder go)
Before it: take in the latest main, and save the live version (v31) in `backups/edge_function_payloads/rolling-context/`, which holds only three old ones. `verify_jwt` stays `false`. An unauthenticated POST answers 401 (the module loaded and the gate runs). **No POST with the cron secret as a test: there is no dry run, it is the real night for everybody.** The row of the next 02:30 run is there with status success; its `error_summary` is read by hand, that morning and a week later. Then for one user: every id that left `ai_coach_interactions` stands in `memory_embeddings`. The way back is the saved version, deployed with `verify_jwt` false (not `--rollback`, which sets it true); it brings the old deleting back, and nothing brings back what a night deleted.

## Review log
2A (v1): F1 to F4, the floor, the seam. 2C (v2, fresh): no P0, no P1, nine P2, all taken here: split in two; no cut; the insert's error; failed rows and other channels named; the rule for the batch; measured population; the pins; the fake; the registries. v3 added: delete only what is kept (3), the text match (2).
2D (v3, fresh): 0 P0, 1 P1, 7 P2. Taken: the row that can never be embedded (P1; the live maximum is 4,238 characters, so none exists today), the run of failed replies, the insert before a text counts, the documents. Not taken: the exact grammar of the bracket (a memory that begins with the row's whole text holds its words, whatever follows); an `ai-proxy` that writes the id instead of the text match (a second deploy, and the live copies of before would stay twice); dropping `messages_summarized` and `messages_kept` (the numbers a question afterwards is answered from).
**The code reviews (2026-12-24, on the staged diff):** one code-review seat and two hermes seats, no P0, no P1. Taken: the full batch that came back every night (4), the day of a memory (7), the log line without the refused row (6), whole characters at the cut, eight false statements in the documents, the steps of the deploy. Not taken, and why: an alert on `error_summary` (what is left undeleted is safe, and the row answers the question); the exact bracket (as round 2D); a unique key against two runs at once (a migration for a case that needs a hand at 02:30); a hand-over of the question of a failed reply (as before).
