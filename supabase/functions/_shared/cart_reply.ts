// OI-553: the Cart Auditor reply in the shape the app's screen reads.
//
// The screen (lib/features/nutrition/widgets/cart_auditor_section.dart
// _buildResult) reads `items[].name` / `items[].verdict` ("good" = green check,
// anything else = amber warning), a top-level `health_score` (num, ring hidden
// when absent) and `swap_suggestions[].from / .to / .reason`. The old prompt
// asked for other keys (`is_healthy`, a nested `summary`, no swaps), so every
// item showed amber with no score and no swaps. This module asks for the
// screen's shape and normalises whatever comes back into it, on the server, so
// every installed app gets it without a new build.
//
// Kill switch DISABLE_CART_REPLY_SHAPE_RULE (exactly "true"): the old prompt
// and the reply passed through unchanged.

import { CART_PROMPT_OLD } from "./cart_reply_legacy.ts";

export const CART_PROMPT_NEW =
  `You are a nutrition expert with deep knowledge of Indian grocery products. Look at this grocery cart, receipt or shopping screenshot and identify every distinct food or grocery product in it. Return ONLY a JSON object (no markdown, no code block) in exactly this format:
{"items":[{"name":"product name","verdict":"good"}],"health_score":65,"swap_suggestions":[{"from":"Maggi","to":"whole wheat pasta","reason":"more fiber and protein"}]}
Rules: one entry in items per distinct food product, named as printed on it. verdict is "good" for an everyday, minimally processed item and "swap" for an ultra-processed, high-sugar or high-sodium one. health_score is an integer from 0 to 100 for the whole cart. For each "swap" item where a healthier, commonly available Indian alternative exists, add one entry to swap_suggestions (at most 5), with reason in a few words. Return ONLY the JSON object, nothing else.`;

/** At most this many items reach the screen (it renders every one). */
export const CART_MAX_ITEMS = 60;
/** At most this many swap lines. */
export const CART_MAX_SWAPS = 5;

/** The switch, read once per cart request: exactly "true" turns the rule off. */
export function isCartReplyShapeRuleDisabled(): boolean {
  return Deno.env.get("DISABLE_CART_REPLY_SHAPE_RULE") === "true";
}

/** The prompt for this request. */
export function cartPromptFor(on: boolean): string {
  return on ? CART_PROMPT_NEW : CART_PROMPT_OLD;
}

/**
 * The item count for ai-proxy's log line (the raw reply's `items` length, 0
 * when there is no array). Never throws: JSON.parse can return null or a
 * primitive (B-pass seat A, F1).
 */
export function cartItemCount(parsed: unknown): number {
  return isPlainObject(parsed) && Array.isArray(parsed["items"]) ? parsed["items"].length : 0;
}

/** The response body for a parsed model reply. */
export function cartBodyFor(on: boolean, parsed: unknown): string {
  return JSON.stringify(on ? normalizeCartReply(parsed) : parsed);
}

function isPlainObject(v: unknown): v is Record<string, unknown> {
  return typeof v === "object" && v !== null && !Array.isArray(v);
}

// A number written as text, optionally "65%" or "65/100" (B-pass seat A, F4:
// a score the model wrote that way would otherwise hide the ring).
const NUMERIC_TEXT = /^\s*(-?\d+(?:\.\d+)?)\s*(?:%|\/\s*100)?\s*$/;

/** A finite number, or a string holding one; else null. */
function usableNumber(v: unknown): number | null {
  if (typeof v === "number") return Number.isFinite(v) ? v : null;
  if (typeof v === "string") {
    const m = NUMERIC_TEXT.exec(v);
    if (m === null) return null;
    const n = Number(m[1]);
    return Number.isFinite(n) ? n : null;
  }
  return null;
}

function itemName(v: unknown): string {
  if (typeof v === "string" && v.trim() !== "") return v.trim();
  if (typeof v === "number" && Number.isFinite(v)) return String(v);
  return "Unknown";
}

function itemVerdict(el: Record<string, unknown>): "good" | "swap" {
  const own = el["verdict"];
  if (typeof own === "string") {
    const v = own.trim().toLowerCase();
    if (v === "good" || v === "swap") return v;
  }
  // An old-shape reply: is_healthy true is "good", false is "swap".
  if (el["is_healthy"] === true) return "good";
  // false, absent or anything else: "swap", the screen's own default look.
  return "swap";
}

function nonBlank(v: unknown): string | null {
  return typeof v === "string" && v.trim() !== "" ? v.trim() : null;
}

/**
 * The reply in the screen's shape. Never throws. A reply that is not a plain
 * object is returned as given (the app's `as Map` cast fails into its own
 * "Analysis failed" path, as before). Otherwise a NEW object: every key of the
 * reply kept, then `items`, `health_score` (or no key) and `swap_suggestions`
 * set. The input is not mutated.
 */
export function normalizeCartReply(parsed: unknown): unknown {
  if (!isPlainObject(parsed)) return parsed;
  const out: Record<string, unknown> = { ...parsed };

  const rawItems = Array.isArray(parsed["items"]) ? parsed["items"] : [];
  // A plain object is an item; a bare non-blank string is an item's name
  // (B-pass seat A, F4: verdict "swap", the screen's default look). Filtered
  // BEFORE the cap, so junk entries never take a place among the 60.
  out["items"] = rawItems
    .map((el): Record<string, unknown> | null =>
      isPlainObject(el) ? el : nonBlank(el) !== null ? { name: el } : null
    )
    .filter((el): el is Record<string, unknown> => el !== null)
    .slice(0, CART_MAX_ITEMS)
    .map((el) => ({ ...el, name: itemName(el["name"]), verdict: itemVerdict(el) }));

  const summary = parsed["summary"];
  const score = usableNumber(parsed["health_score"]) ??
    (isPlainObject(summary) ? usableNumber(summary["health_score"]) : null);
  if (score === null) {
    delete out["health_score"];
  } else {
    out["health_score"] = Math.min(100, Math.max(0, Math.round(score)));
  }

  const rawSwaps = Array.isArray(parsed["swap_suggestions"]) ? parsed["swap_suggestions"] : [];
  const swaps: { from: string; to: string; reason: string }[] = [];
  for (const el of rawSwaps) {
    if (swaps.length >= CART_MAX_SWAPS) break;
    if (!isPlainObject(el)) continue;
    const from = nonBlank(el["from"]);
    const to = nonBlank(el["to"]);
    if (from === null || to === null) continue;
    const reason = typeof el["reason"] === "string" ? el["reason"].trim() : "";
    swaps.push({ from, to, reason });
  }
  out["swap_suggestions"] = swaps;

  return out;
}
