import { z } from "npm:zod@3.25.76";
import type { ToolDefinition } from "../types.ts";
import { ISO_DATE, isRealCalendarDate, REAL_DATE_MESSAGE } from "../iso_date.ts";

// One rule, the app's own: a template is ONE workout, put on a date. Each date
// names its own template; nothing is resolved from one id into several days
// (Landing 2b: the app never kept that link past a restore).
const assignmentSchema = z.object({
  templateId: z.string().min(1).describe(
    "The template for this date. Use the exact `id` from `snapshot.saved_templates[].id`. Never invent an id.",
  ),
  date: z.string().regex(ISO_DATE).refine(isRealCalendarDate, {
    message: REAL_DATE_MESSAGE,
  }).describe(
    "The calendar date (YYYY-MM-DD), today or later.",
  ),
});

const schema = z.object({
  assignments: z.array(assignmentSchema).min(1).max(14)
    .superRefine((list, ctx) => {
      const seen = new Set<string>();
      list.forEach((a, i) => {
        if (seen.has(a.date)) {
          ctx.addIssue({
            code: z.ZodIssueCode.custom,
            message: `date ${a.date} is listed twice; a date takes one template`,
            path: [i, "date"],
          });
        }
        seen.add(a.date);
      });
    })
    .describe(
      "One entry per date: which template goes on which date. 1-14 entries, each date once. A split saved by createCustomTemplate is several templates, one per day, named '<split name> - <day name>' in `snapshot.saved_templates[]`: to schedule the split, give each date the id of the day that belongs on it. To put one template on several dates, repeat its id with each date. A date whose workout is already completed is left alone and shown as skipped.",
    ),
});

type Args = z.infer<typeof schema>;

export const scheduleTemplateTool: ToolDefinition<Args> = {
  name: "scheduleTemplate",
  family: "plan",
  kind: "write",
  confirmationClass: "destructive",
  tier: "pro",
  description:
    "Schedule saved workout templates onto specific calendar dates. Use ONLY after the user explicitly says they want a saved template put on the calendar — most natural as a chained follow-up to createCustomTemplate ('Saved! Want me to schedule it for Mon/Wed/Fri?'). A template made by createCustomTemplate has no id until the user APPLIES that card; read its id from `snapshot.saved_templates[]` on a later turn, never guess it. Each date names its own template from `snapshot.saved_templates[]`; a multi-day split is several templates, one per day, so name the right day for each date. Dates are today or later, each date once. A date whose workout is already completed is left alone (history is never overwritten). Any other workout already on a target date is REPLACED — the user reviews the per-date list before confirming.",
  schema,
  intentBuilder: (args) => ({
    type: "schedule_template",
    payload: {
      assignments: args.assignments.map((a) => ({
        template_id: a.templateId,
        date: a.date,
      })),
    },
    confirmationClass: "destructive",
    previewSummary: `Schedule template across ${args.assignments.length} date${
      args.assignments.length === 1 ? "" : "s"
    }`,
  }),
};
