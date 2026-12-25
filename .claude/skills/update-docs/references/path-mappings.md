# Path Mappings — File Path to Maintenance Target

> Used by the /update-docs skill to map changed files to their maintenance targets.

## File path → nested CLAUDE.md or docs/architecture

| Changed file path glob | Target CLAUDE.md or doc |
|---|---|
| `lib/features/train/**` | the topic file in `lib/features/train/.claude/rules/` (index in `lib/features/train/CLAUDE.md`); `CLAUDE.md` itself only for a rule the whole feature needs |
| `lib/features/profile/**` | the topic file in `lib/features/profile/.claude/rules/` (index in `lib/features/profile/CLAUDE.md`); `CLAUDE.md` itself only for a rule the whole feature needs |
| `lib/features/nutrition/**` | the topic file in `lib/features/nutrition/.claude/rules/` (index in `lib/features/nutrition/CLAUDE.md`); `CLAUDE.md` itself only for a rule the whole feature needs |
| `lib/features/home/**` | the topic file in `lib/features/home/.claude/rules/` (index in `lib/features/home/CLAUDE.md`); `CLAUDE.md` itself only for a rule the whole feature needs |
| `lib/features/ai_coach/**` | the topic file in `lib/features/ai_coach/.claude/rules/` (index in `lib/features/ai_coach/CLAUDE.md`); `CLAUDE.md` itself only for a rule the whole feature needs |
| `lib/features/onboarding/**` | `lib/features/onboarding/CLAUDE.md` |
| `lib/features/auth/**` | `lib/features/auth/CLAUDE.md` |
| `lib/core/services/**` | the topic file in `lib/core/services/.claude/rules/` (index in `lib/core/services/CLAUDE.md`); `CLAUDE.md` itself only for a rule every service needs |
| `lib/shared/repositories/plan_engine/**` | the topic file in `lib/shared/repositories/plan_engine/.claude/rules/` (index in `lib/shared/repositories/plan_engine/CLAUDE.md`); `CLAUDE.md` itself only for a rule the whole engine needs |
| `lib/shared/widgets/wardroom/**` | `lib/shared/widgets/wardroom/CLAUDE.md` |
| `supabase/functions/**` | the topic file in `supabase/functions/.claude/rules/` (index in `supabase/functions/CLAUDE.md`); `CLAUDE.md` itself only for a rule every function needs; + `docs/architecture/ai.md` if AI Edge Function |
| `supabase/migrations/**` | `supabase/migrations/CLAUDE.md` + `docs/architecture/database.md` if schema change |
| Multi-feature (2+ above) | Consider `docs/architecture/<topic>.md` |
| Discipline / process | Root `CLAUDE.md` §4 (rare) |
