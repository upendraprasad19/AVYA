/** One PR for the push text: the exercise and its value as the app states it (OI-538 4e-i-a: `_shared/pr_value.ts`
 * `formatPrValue`: "82.5 kg", "20 reps", "1m 30s", "12.5 min", "5.0 km"). Never a weight guessed from the row. */
export interface PrRecord {
  exercise_id: string;
  text: string;
}

export function composeMessage(firstName: string, prs: PrRecord[]): string {
  if (prs.length === 0) return "";

  const fmt = (p: PrRecord) => `${p.exercise_id} ${p.text}`;

  if (prs.length === 1) {
    return `${firstName} — new ${fmt(prs[0])} PR. Keep going 💪.`;
  }
  if (prs.length === 2) {
    return `${firstName} — new PRs: ${fmt(prs[0])}, ${fmt(prs[1])}. Strong session.`;
  }
  const tail = prs.length - 2;
  return `${firstName} — new PRs: ${fmt(prs[0])}, ${fmt(prs[1])} +${tail} more. Strong session.`;
}
