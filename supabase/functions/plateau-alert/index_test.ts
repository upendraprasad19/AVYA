import { assertEquals } from "https://deno.land/std@0.224.0/testing/asserts.ts";
import { buildPlateauMessage } from "./message.ts";

Deno.test("buildPlateauMessage: with a name, greeting is prefixed", () => {
  assertEquals(
    buildPlateauMessage("Rahul"),
    "Rahul — weight hasn't moved in a while. Before we change anything — are you consistently hitting your daily protein target?",
  );
});

Deno.test("buildPlateauMessage: null name (private mode) omits the greeting", () => {
  assertEquals(
    buildPlateauMessage(null),
    "weight hasn't moved in a while. Before we change anything — are you consistently hitting your daily protein target?",
  );
});

Deno.test("plateau-alert no longer calls Gemini", async () => {
  const src = await Deno.readTextFile(new URL("./index.ts", import.meta.url));
  if (src.includes("geminiChat(")) {
    throw new Error("expected geminiChat( to be gone from plateau-alert/index.ts");
  }
});

// OI-538 Landing 4d-i (diagnose 65d0a1), B-pass seat B F2: every plateau_risk_score is NULL since migration 197, so
// this job selects nobody. Until Landing 4d-iii replaces the read, the old guard stays exactly as it was: a later
// non-NULL score must still need >= 0.7 (a lowered threshold would push every scored user).
Deno.test("plateau-alert keeps its 0.7 threshold and the .gte read", async () => {
  const src = await Deno.readTextFile(new URL("./index.ts", import.meta.url));
  if (!src.includes("const PLATEAU_THRESHOLD = 0.7;")) {
    throw new Error("PLATEAU_THRESHOLD changed in plateau-alert/index.ts");
  }
  if (!src.includes('.gte("plateau_risk_score", PLATEAU_THRESHOLD)')) {
    throw new Error("the .gte(plateau_risk_score, PLATEAU_THRESHOLD) read changed in plateau-alert/index.ts");
  }
});
