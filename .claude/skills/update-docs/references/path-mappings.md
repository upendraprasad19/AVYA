# Path Mappings — File Path to Maintenance Target

> Used by the /update-docs skill to map changed files to their maintenance targets.

## File path → nested CLAUDE.md or docs/architecture

| Changed file path glob | Target CLAUDE.md or doc |
|---|---|
| `lib/features/train/**` | `lib/features/train/CLAUDE.md` |
| `lib/features/nutrition/**` | the topic file in `lib/features/nutrition/.claude/rules/` (index in `lib/features/nutrition/CLAUDE.md`); `CLAUDE.md` itself only for a rule the whole feature needs |
| `lib/features/home/**` | the topic file in `lib/features/home/.claude/rules/` (index in `lib/features/home/CLAUDE.md`); `CLAUDE.md` itself only for a rule the whole feature needs |
| `lib/features/ai_coach/**` | the topic file in `lib/features/ai_coach/.claude/rules/` (index in `lib/features/ai_coach/CLAUDE.md`); `CLAUDE.md` itself only for a rule the whole feature needs |
| `lib/features/onboarding/**` | `lib/features/onboarding/CLAUDE.md` |
| `lib/features/auth/**` | `lib/features/auth/CLAUDE.md` |
| `lib/core/services/**` | the topic file in `lib/core/services/.claude/rules/` (index in `lib/core/services/CLAUDE.md`); `CLAUDE.md` itself only for a rule every service needs |
| `lib/shared/repositories/plan_engine/**` | `lib/shared/repositories/plan_engine/CLAUDE.md` |
| `lib/shared/widgets/wardroom/**` | `lib/shared/widgets/wardroom/CLAUDE.md` |
| `supabase/functions/**` | `supabase/functions/CLAUDE.md` + `docs/architecture/ai.md` if AI Edge Function |
| `supabase/migrations/**` | `supabase/migrations/CLAUDE.md` + `docs/architecture/database.md` if schema change |
| Multi-feature (2+ above) | Consider `docs/architecture/<topic>.md` |
| Discipline / process | Root `CLAUDE.md` §4 (rare) |
