// OI-538 Landing 3d-v: the chat suffix reaches the model (diagnose c5e3a9,
// plan docs/plans/2026-12-01-coach-parity-l3d.md "3d-v").
// Run: deno test --no-check --allow-all --node-modules-dir=none \
//   supabase/functions/_shared/chat_suffix_test.ts
//
// Pins:
//   - the four cells (text switch x suffix switch) of ai-proxy's first prompt
//     part, the OFF cells against the golden captured at the base (704c3cfe);
//   - the assembled chat prompt: no suffix sentence fights a block below it,
//     every exact reply line of those blocks is still there;
//   - the ICBF workout ask (both builders) and the media reply lead, ON / OFF;
//   - the wiring in ai-proxy and ai-media-proxy (source, once each).

import { assert, assertEquals, assertStringIncludes } from "https://deno.land/std@0.224.0/testing/asserts.ts";
import { captainsLogAddendumFor, openSuggestionAddendumFor } from "./captains_log_prompt.ts";
import { captainManual, captainPrompt, CHAT_SUFFIX_LINES_NEW, chatSuffixLines } from "./captain_manual.ts";
import { antiFabricationRule, chatLeadParts, chatPromptHead } from "./ai_proxy_prompt_parts.ts";
import { CHAT_SUFFIX_LINES_OLD, isChatSuffixDisabled, MEDIA_REPLY_LEAD_OLD } from "./parity_text_legacy.ts";
import { MEDIA_REPLY_LEAD_NEW, mediaReplyLead } from "./media_reply_lead.ts";
import {
  icbfLogInstructions,
  mediaIcbfLogInstructions,
  WORKOUT_ASK_NEW,
  WORKOUT_ASK_OLD,
  recentActionsAddendumFor,
  writeClaimSuffix,
} from "./write_claim_prompt.ts";
import { CAPABILITY_SWAP_WORKOUT_DAYS, DAY_SWAP_FREE_FALLBACK_LINE, DAY_SWAP_OLD_APP_LINE, daySwapRoutingBlock } from "./day_swap_routing.ts";
import {
  CAPABILITY_REQUEST_COMPLETION_TILE,
  COMPLETION_TILE_REPLY_LINE,
  completionTileRoutingBlock,
  completionTileWriteClaimAddendum,
  TILE_NOT_PARTIAL_ALL_LOGGED_LINE,
  TILE_NOT_PARTIAL_COMPLETED_LINE,
  TILE_NOT_PARTIAL_NO_PLAN_LINE,
  TILE_NOT_PARTIAL_NOTHING_LOGGED_LINE,
} from "./completion_tile_routing.ts";
import { createCustomTemplateTool } from "./tools/plan/createCustomTemplate.ts";

const golden = JSON.parse(
  await Deno.readTextFile(new URL("./testdata/captain_prompt_chat_pre_3d_v.json", import.meta.url)),
);

const TEXT = "DISABLE_COACH_PARITY_TEXT_RULES";
const OLDER = [
  "DISABLE_FOOD_TYPE_MANUAL_RULES",
  "DISABLE_DIET_STRATEGY_MANUAL_RULES",
  "DISABLE_DIET_SUPPLEMENTS_MANUAL_RULES",
];

function withEnv<T>(vars: Record<string, string | undefined>, fn: () => T): T {
  const saved: Record<string, string | undefined> = {};
  for (const k of [...Object.keys(vars), ...OLDER]) saved[k] = Deno.env.get(k);
  try {
    for (const k of OLDER) Deno.env.delete(k);
    for (const [k, v] of Object.entries(vars)) {
      if (v === undefined) Deno.env.delete(k);
      else Deno.env.set(k, v);
    }
    return fn();
  } finally {
    for (const [k, v] of Object.entries(saved)) {
      if (v === undefined) Deno.env.delete(k);
      else Deno.env.set(k, v);
    }
  }
}

function count(hay: string, needle: string): number {
  return needle === "" ? 0 : hay.split(needle).length - 1;
}

// The suffix the coach reads with both switches ON, pinned whole: a change of
// meaning (a sentence widened, a condition dropped) reddens here.
const SUFFIX_ON =
  "\n\nREPLY LENGTH (chat) — HARD RULES:\n" +
  "- Default reply: 100 words or fewer. Bullets over paragraphs. Numbers first, prose second.\n" +
  "- Never narrate the steps you are about to take (one short opener naming the move is fine, after anything a block below puts first). Do it, then report the result in one line unless a block below asks for more.\n" +
  "- A block below that gives an exact reply line or an order (what goes first, what to say) wins over these rules: use it as written.\n" +
  "ASKING FOR DATA — HARD RULES:\n" +
  "- NEVER ask the user for exercise IDs, slot IDs, or any identifier the snapshot already carries. Use exercise names exactly as the snapshot shows them (current_plan_summary.weekly_sessions[].exercises[].name, custom_exercises[].name); the app matches a name to its library.\n" +
  "- Ambiguous exercise name: offer 2-3 NAMED options in one short line.\n" +
  "- Required input genuinely missing: ask ONE short question, never a checklist of demands.\n" +
  "- When the user wants to log a whole workout but has not given the sets, or swap ONE exercise but has not named which one, ask for it in one line or point them to /LOG or /SWAP. When they ask for a substitute for a named exercise, propose one. When the details are given, use the tool if you have it; if you do not, point them to /LOG or /SWAP.\n" +
  "- You cannot delete or change something already logged, and must never say you did. To remove a logged exercise, send them to the Workout tab: open that day, tap EDIT LOG, tap the bin beside the exercise.\n" +
  "PLAIN WORDS — HARD RULES:\n" +
  "- NEVER name an internal tool, function or data field to the user (no getExerciseHistory, getPRTimeline, snapshot.*, logSet and the like). Say what you did or looked at in plain words (\"I checked your last six weeks\").\n" +
  "- NEVER say the user's plan is \"already built into the system\" or that something is \"in the system\". If today's session or plan is not in your snapshot, say you can't see one yet and point them to the Train tab.";

// B-pass seat B (B4): the other two ON texts pinned whole too (a rewording
// back into a checklist or a "full breakdown" must redden).
const WORKOUT_ASK_ON =
  "If user says they finished a workout WITHOUT exercise details, ask in one short question what they did, or point them to /LOG. No tag yet.";
const MEDIA_LEAD_ON =
  "You are ICANBEFITTER PRO AI Coach for young professionals in India. Reply in 60 words or fewer, then at most ONE " +
  "question: lead with the one or two things that matter most in the photo or video (for a meal, calories and " +
  "protein; for form or physique, the main correction). Use metric units (kg, cm). Reference Indian foods and " +
  "cultural context when relevant.";

Deno.test("the ON workout ask and the ON media lead equal their reviewed literals", () => {
  assertEquals(WORKOUT_ASK_NEW, WORKOUT_ASK_ON);
  assertEquals(MEDIA_REPLY_LEAD_NEW, MEDIA_LEAD_ON);
});

// ── the four cells ──

Deno.test("cell (text ON, suffix ON): the manual plus the 3d-v suffix, pinned whole", () => {
  withEnv({ [TEXT]: undefined }, () => {
    assertEquals(chatPromptHead(false), captainManual() + SUFFIX_ON);
    assertEquals(CHAT_SUFFIX_LINES_NEW.join(""), SUFFIX_ON);
  });
});

Deno.test("cell (text ON, suffix OFF): the manual alone, no suffix", () => {
  withEnv({ [TEXT]: undefined }, () => {
    assertEquals(chatPromptHead(true), captainManual());
    // B-pass seat A (A1): the parts ai-proxy really builds.
    const off = chatLeadParts({ chatSuffixOff: true, isChatChannel: true, writeClaimRule: true, mealItems: true });
    assertEquals(off, [captainManual(), icbfLogInstructions(true, { mealItems: true, neck: true })]);
    const on = chatLeadParts({ chatSuffixOff: false, isChatChannel: true, writeClaimRule: true, mealItems: true });
    assertEquals(on, [captainManual() + SUFFIX_ON, icbfLogInstructions(true, { mealItems: true, workoutAsk: true, neck: true })]);
    // A non-chat type never gets the suffix, but keeps the ON ask (the switch, not the channel, decides the ask).
    const other = chatLeadParts({ chatSuffixOff: false, isChatChannel: false, writeClaimRule: false, mealItems: false });
    assertEquals(other, [captainManual(), icbfLogInstructions(false, { mealItems: false, workoutAsk: true, neck: true })]);
    assert(!chatPromptHead(true).includes("REPLY LENGTH (chat)"));
  });
});

Deno.test("cell (text OFF, suffix ON): today's manual and today's chat suffix, byte for byte (golden)", () => {
  withEnv({ [TEXT]: "true" }, () => {
    assertEquals(chatPromptHead(false), golden.captain_prompt_chat_text_off);
    assertEquals(captainPrompt("chat").slice(captainManual().length), golden.chat_suffix_old);
    assertEquals(CHAT_SUFFIX_LINES_OLD.join(""), golden.chat_suffix_old);
  });
});

Deno.test("cell (text OFF, suffix OFF): today's bytes (the manual alone, as served before 3d-v)", () => {
  withEnv({ [TEXT]: "true" }, () => {
    const g: string = golden.captain_prompt_chat_text_off;
    assertEquals(chatPromptHead(true), g.slice(0, g.length - golden.chat_suffix_old.length));
  });
});

Deno.test("chatSuffixLines picks by its argument only", () => {
  assertEquals(chatSuffixLines(true), CHAT_SUFFIX_LINES_NEW);
  assertEquals(chatSuffixLines(false), CHAT_SUFFIX_LINES_OLD);
});

Deno.test("isChatSuffixDisabled: exactly \"true\" only", () => {
  const FLAG = "DISABLE_COACH_CHAT_SUFFIX";
  const saved = Deno.env.get(FLAG);
  try {
    for (const [v, want] of [["true", true], ["TRUE", false], ["1", false], ["", false]] as const) {
      Deno.env.set(FLAG, v);
      assertEquals(isChatSuffixDisabled(), want, `value ${JSON.stringify(v)}`);
    }
    Deno.env.delete(FLAG);
    assertEquals(isChatSuffixDisabled(), false);
  } finally {
    if (saved === undefined) Deno.env.delete(FLAG);
    else Deno.env.set(FLAG, saved);
  }
});

// ── the suffix itself (ON), sentence by sentence ──

Deno.test("ON suffix: no photo line, the narrow /LOG and /SWAP line, no banned checklist example", () => {
  const s = SUFFIX_ON;
  assert(!s.includes("60 words or fewer"), "photo turns never reach this suffix");
  assertStringIncludes(s, "swap ONE exercise but has not named which one");
  assertStringIncludes(s, "has not given the sets");
  // B-pass seat B (B5): a substitute request gets a proposal; without the tool, the pointer.
  assertStringIncludes(s, "When they ask for a substitute for a named exercise, propose one.");
  assertStringIncludes(s, "use the tool if you have it; if you do not, point them to /LOG or /SWAP");
  // B-pass seat B (B2): the deference covers ORDER and sits in the REPLY LENGTH rules, before "ASKING FOR DATA".
  const defer = s.indexOf("wins over these rules: use it as written.");
  assert(defer > s.indexOf("Numbers first") && defer < s.indexOf("ASKING FOR DATA"));
  assertStringIncludes(s, "(what goes first, what to say)");
  assertStringIncludes(s, "one short opener naming the move is fine, after anything a block below puts first");
  assert(!s.includes("(a full workout, a swap)"), "today's generic swap condition is gone");
  assert(!s.includes("Compass tools"));
  assert(!s.includes("is banned"), "no banned example phrase");
  assertStringIncludes(s, "unless a block below asks for more");
});

// ── the assembled chat prompt (ai-proxy's order) ──

// ai-proxy's order: chatLeadParts (the real function), the day-swap block,
// the tile block, then the tail: anti-fabrication, write claim, tile addendum,
// recent actions (B-pass seat B, B3: the recent-actions addendum added), the
// Captain's Log (AS6a).
const SNAPSHOT_WITH_ACTIONS = {
  recent_actions: [{ action: "swap_exercise", result: "applied" }],
  captains_log: { "TRAINING DAYS": ["Mon, Wed and Fri"] },
  open_suggestion: { about: "Training days", why: "You mostly train on Mon.", change: "Your sessions move." },
};

function assembledChat(isPro: boolean, caps: Set<string>): string {
  const parts = chatLeadParts({ chatSuffixOff: false, isChatChannel: true, writeClaimRule: true, mealItems: true });
  parts.push(daySwapRoutingBlock(isPro, caps, true));
  const tile = completionTileRoutingBlock(caps);
  if (tile) parts.push(tile);
  const tail = antiFabricationRule(true) + writeClaimSuffix(true, { mealItems: true }) +
    completionTileWriteClaimAddendum(caps, true) + recentActionsAddendumFor(true, SNAPSHOT_WITH_ACTIONS, () => undefined).text +
    captainsLogAddendumFor(SNAPSHOT_WITH_ACTIONS, () => undefined) +
    openSuggestionAddendumFor(SNAPSHOT_WITH_ACTIONS, () => undefined);
  return parts.join("\n\n") + "\n\n" + tail;
}

const CALLERS: Array<[string, boolean, Set<string>]> = [
  ["FREE", false, new Set()],
  ["OLD_APP", true, new Set()],
  ["PRO, tile capability", true, new Set([CAPABILITY_SWAP_WORKOUT_DAYS, CAPABILITY_REQUEST_COMPLETION_TILE])],
];

// B-pass seat B (B3): the exact lines that must win, named literally (the
// earlier check grepped them out of the prompt it then searched: a tautology).
const QUEUED_LINES = [
  "Queued. Tap APPLY to log it.",
  "Queued. Tap CONFIRM to log it.",
  "Queued. It logs in 5 seconds unless you tap SKIP.",
  "Queued. Tap APPLY to confirm.",
  "Queued. Tap APPLY on each card.",
  "Queued. Tap APPLY to save it.",
];

Deno.test("assembled chat prompt: every exact reply line and order of the blocks below is there, after the suffix", () => {
  withEnv({ [TEXT]: undefined }, () => {
    for (const [name, isPro, caps] of CALLERS) {
      const prompt = assembledChat(isPro, caps);
      const suffixAt = prompt.indexOf("REPLY LENGTH (chat)");
      assert(suffixAt >= 0, name);
      const must = [...QUEUED_LINES, "Put the queued line(s) FIRST in your reply"];
      if (name === "FREE") must.push(DAY_SWAP_FREE_FALLBACK_LINE);
      if (name === "OLD_APP") must.push(DAY_SWAP_OLD_APP_LINE);
      if (name.startsWith("PRO")) {
        must.push(
          "Tap APPLY below to swap them.",
          COMPLETION_TILE_REPLY_LINE,
          TILE_NOT_PARTIAL_COMPLETED_LINE,
          TILE_NOT_PARTIAL_NO_PLAN_LINE,
          TILE_NOT_PARTIAL_ALL_LOGGED_LINE,
          TILE_NOT_PARTIAL_NOTHING_LOGGED_LINE,
        );
      }
      for (const l of must) {
        assertStringIncludes(prompt, l, `${name}: ${l}`);
        assert(prompt.indexOf(l) > suffixAt, `${name}: "${l}" is a block BELOW the suffix`);
      }
      assertStringIncludes(prompt, "wins over these rules: use it as written.");
      // The recent-actions addendum is part of the prompt and asks nothing of the suffix.
      assert(prompt.indexOf("recent_actions") > suffixAt, `${name}: recent actions addendum present`);
      // So is the Captain's Log text, after the anti-fabrication rule it leans on.
      assert(prompt.indexOf("CAPTAIN'S LOG:") > prompt.indexOf("Anti-fabrication rule:"), `${name}: Captain's Log text present`);
    }
  });
});

Deno.test("assembled chat prompt: no checklist ask is left anywhere (suffix and ICBF agree)", () => {
  withEnv({ [TEXT]: undefined }, () => {
    for (const [name, isPro, caps] of CALLERS) {
      const prompt = assembledChat(isPro, caps);
      assertEquals(count(prompt, WORKOUT_ASK_NEW), 1, name);
      assertEquals(count(prompt, WORKOUT_ASK_OLD), 0, name);
      assert(!prompt.includes("describe exercises, sets, reps, weights"), name);
      assert(!prompt.includes("specify exercises, sets, reps and weights"), name);
      assertEquals(count(prompt, "ask ONE short question, never a checklist of demands."), 1, name);
    }
  });
});

// ── the ICBF workout ask ──

Deno.test("ICBF builders: workoutAsk true swaps the sentence once; absent or false keeps today's bytes", () => {
  for (const enabled of [true, false]) {
    for (const mealItems of [true, false]) {
      for (const [name, build] of [
        ["ai-proxy", icbfLogInstructions],
        ["media", mediaIcbfLogInstructions],
      ] as const) {
        const base = build(enabled, { mealItems });
        assertEquals(build(enabled, { mealItems, workoutAsk: false }), base, `${name} false`);
        assertEquals(count(base, WORKOUT_ASK_OLD), 1, `${name} old present once`);
        const on = build(enabled, { mealItems, workoutAsk: true });
        assertEquals(count(on, WORKOUT_ASK_NEW), 1, `${name} new`);
        assertEquals(count(on, WORKOUT_ASK_OLD), 0, `${name} old gone`);
        assertEquals(on, base.replace(WORKOUT_ASK_OLD, WORKOUT_ASK_NEW), `${name} only that sentence`);
      }
    }
  }
});

// ── the media reply lead ──

Deno.test("mediaReplyLead: ON is the 60-word lead with no 'detailed analysis' demand; OFF is today's bytes (golden)", () => {
  assertEquals(mediaReplyLead(false), golden.media_reply_lead_old);
  assertEquals(MEDIA_REPLY_LEAD_OLD, golden.media_reply_lead_old);
  const on = mediaReplyLead(true);
  assertEquals(on, MEDIA_REPLY_LEAD_NEW);
  assertStringIncludes(on, "Reply in 60 words or fewer, then at most ONE question");
  assertStringIncludes(on, "photo or video");
  for (const gone of ["detailed analysis", "Be thorough", "deep, personalised"]) {
    assert(!on.includes(gone), gone);
  }
});

// ── createCustomTemplate: one confirming question ──

Deno.test("createCustomTemplate's description asks one confirming question, never the (a)..(d) list", () => {
  const d = createCustomTemplateTool.description;
  assertStringIncludes(d, "confirm in ONE short question what you will build");
  // B-pass seat B (B1): the snapshot carries equipment and days per week, not
  // the session length; that one is asked, never guessed.
  assertStringIncludes(d, "the equipment and days per week the snapshot shows");
  assertStringIncludes(d, "plus the session length and focus if the user has not said them");
  assertStringIncludes(d, "how long per session?");
  assert(!d.includes("about an hour"));
  // B6: all four given = no question.
  assertStringIncludes(d, "If the user has said, or the snapshot shows, all four, call it without asking.");
  assertStringIncludes(d, "Never a list of separate questions.");
  assert(!d.includes("ALWAYS ask the user about (a)"));
  assert(!d.includes("multi-turn dialog"));
});

// ── wiring (source, comments stripped) ──

const strip = (s: string) => s.replace(/^\s*\/\/.*$/gm, "");
const proxy = strip(await Deno.readTextFile(new URL("../ai-proxy/index.ts", import.meta.url)));
const media = strip(await Deno.readTextFile(new URL("../ai-media-proxy/index.ts", import.meta.url)));

Deno.test("ai-proxy: the switch is read once, logged, and feeds the head and the ICBF ask", () => {
  assertEquals(count(proxy, "isChatSuffixDisabled()"), 1);
  assertEquals(count(proxy, "const chatSuffixOff = isChatSuffixDisabled();"), 1);
  // B-pass seat A (A1): the parts come from chatLeadParts, and ai-proxy only
  // pushes after them: no index write, no suffix text of its own.
  assertEquals(count(proxy, "chatLeadParts("), 1);
  assertEquals(
    // OI-591: + parityTextRules (the app's water sizes in the ICBF block follow the parity switch).
    count(proxy, "const promptParts: string[] = chatLeadParts({\n      chatSuffixOff,\n      isChatChannel,\n      writeClaimRule: ruleOn,\n      mealItems: mealOn,\n      parityTextRules: parityTextOn,\n    });"),
    1,
  );
  // Every mention of promptParts in code is the declaration, a .push( or the
  // one .join( (an allow-list: an index write, a splice, a reassignment or a
  // pass-by-reference all redden). Each mention is checked on its own (delta
  // seat F1: a window match swallowed `promptParts.push(promptParts[0] = ...`).
  // `proxy` has whole-line // comments stripped; /* */ blocks go here. A
  // trailing // comment naming promptParts would redden (the safe direction);
  // a NEW legitimate use (.length, .map) must be added to this list on purpose.
  const code = proxy.replace(/\/\*[\s\S]*?\*\//g, "");
  const mentions = [...code.matchAll(/\bpromptParts\b/g)].map((m) => code.slice(m.index!, m.index! + 40));
  assert(mentions.length >= 3, `${mentions.length} mentions`);
  for (const m of mentions) {
    assert(
      m.startsWith("promptParts: string[] = chatLeadParts(") || m.startsWith("promptParts.push(") ||
        m.startsWith('promptParts.join("\\n\\n")'),
      `unexpected use: ${m}`,
    );
  }
  assertEquals(mentions.filter((m) => m.startsWith("promptParts.join(")).length, 1);
  assert(!proxy.includes("REPLY LENGTH") && !proxy.includes("chatPromptHead(") && !proxy.includes("icbfLogInstructions("));
  assertEquals(count(proxy, "chat_suffix=${!chatSuffixOff}"), 1);
  assert(!/\bcaptainManual\b/.test(proxy), "ai-proxy reads the manual only through chatPromptHead");
  assert(!proxy.includes("captainPrompt("));
  // The head is the first prompt part, built after the channel is known.
  const head = proxy.indexOf("chatLeadParts({");
  assert(proxy.indexOf("const isChatChannel") < head);
  assert(proxy.indexOf("const chatSuffixOff") < head);
  assert(head < proxy.indexOf("let systemPrompt"));
  // No new prompt site: the counts measured at 704c3cfe.
  assertEquals(count(proxy, "let systemPrompt"), 1);
  assertEquals(count(proxy, "asAuthoredPrompt("), 4);
});

Deno.test("ai-media-proxy: the switch is read once, logged, and feeds the lead and the ICBF ask", () => {
  assertEquals(count(media, "isChatSuffixDisabled()"), 1);
  assertEquals(count(media, "const mediaSuffixOff = isChatSuffixDisabled();"), 1);
  assertEquals(count(media, "mediaReplyLead("), 1);
  assertEquals(count(media, "mediaReplyLead(!mediaSuffixOff)"), 1);
  assertEquals(count(media, "workoutAsk: !mediaSuffixOff"), 1);
  assertEquals(count(media, "chat_suffix=${!mediaSuffixOff}"), 1);
  assert(!media.includes("Be thorough and insightful"), "the old lead lives only in parity_text_legacy.ts");
  // The lead is the first text of the authored prompt, before the image bullets.
  const authored = media.indexOf("let systemPrompt = asAuthoredPrompt(");
  const lead = media.indexOf("mediaReplyLead(!mediaSuffixOff)");
  const bullets = media.indexOf("IMAGE ANALYSIS INSTRUCTIONS:");
  assert(authored >= 0 && authored < lead && lead < bullets);
  assertEquals(media.slice(authored, lead).replace(/\s/g, ""), "letsystemPrompt=asAuthoredPrompt(");
  // B-pass seat A (A2): the switch is read BEFORE the prompt is built, and
  // nothing is added between the lead and the image bullets.
  assert(media.indexOf("const mediaSuffixOff") < authored, "read before use");
  const bulletsLiteral = media.indexOf('"\\n\\nIMAGE ANALYSIS INSTRUCTIONS:"');
  assert(bulletsLiteral > lead);
  const between = media.slice(lead + "mediaReplyLead(!mediaSuffixOff)".length, bulletsLiteral);
  assertEquals(between.replace(/\s/g, ""), "+");
});
