/** `countLabel` of the app (lib/core/utils/count_label.dart): "1 set", "2 sets", "0 sets". */
export function countLabel(n: number | string, word: string): string {
  return Number(n) === 1 ? `${n} ${word}` : `${n} ${word}s`;
}
