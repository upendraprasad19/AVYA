---
paths:
  - "_shared/coach_memory.ts"
  - "_shared/embeddings.ts"
  - "_shared/health_first.ts"
  - "_shared/memory_retrieval.ts"
  - "_shared/snapshot_merge.ts"
  - "ai-proxy/index.ts"
  - "rolling-context/**"
---

# Coach memory: rolling-context and the chat archive

## Single-source-of-truth contracts

| Concept | Writer | Reader |
|---|---|---|
| `coach_chat_archive` (AS6b-2a, `b2a7e4`, plan `docs/plans/athlete-state-as6b2a-chat-archive.md`) | `rolling-context/index.ts` `archiveUser(client, userId, date, deps)`: the oldest turns that fit 28,000 characters (`batchOf`), each kept ONCE in `memory_embeddings` (`keptAlready`: by turn id or by text, `ai-proxy` embeds live), summarised, the summary stored through `mergeSnapshotJson`, then deleted | only a turn that is kept is deleted, or one whose reply was the apology; a failed insert keeps its turn; a failed read or store and no answer delete nothing; a summary under 200 characters is not stored and deletes nothing unless the batch was full (tomorrow's would be the same). `troubleOf` puts counts by kind on the run's `cron_call_log.error_summary`. AS6b-2b (`rolling-context/summary_carry.ts`; plans `docs/plans/athlete-state-as6b2b-summary-carries-on.md`, `docs/plans/flip-coach-server.md`): the summary is written from the last one (`readSummarySoFar`) plus the new turns, at most `STORED_MAX_CHARS` long; the last one is the newest up to the day of the run; a text that lost the earlier one (`lostTheEarlier`) or that refuses (`refusesToSummarise`) is not stored; a failed read of the last one leaves the user for tomorrow. A chat the model refuses to read (`refusedByAll`, state `answer_blocked`, no exhaustion alert) is treated as a refused text is; the run is `failed` only when the database refused something for every user (`isFailedNight`: a read, the store, a delete); the longest chat first (`c747a1`, plan `docs/plans/coach-memory-loose-ends.md`). Tests `rolling-context/{archive_user,summary_carry}_test.ts` |
| `coach_chat_archive`, what is shown again (OI-775, `89e186`, plan `docs/plans/coach-own-old-answers.md`) | the kept turns `User: ...\nCoach: ...` of `ai-proxy/index.ts` and `rolling-context` | `_shared/memory_retrieval.ts` `userWordsOnly`: only the user's words reach the instruction, never an older answer of the coach (it gave that again, past a pregnancy named since); the same question asked again, a second equal turn and events of the app go. A new kind of memory that holds the coach's words needs the same. `health_first.ts` `healthSaidBefore` asks the database for turns whose first line begins with `User: ` (OI-767): who changes that format changes its `HEALTH_STEMS`. Switch `DISABLE_COACH_MEMORY_USER_ONLY`; test `memory_retrieval.test.ts` |
