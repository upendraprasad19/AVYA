#!/usr/bin/env node
// Deletes the account of somebody who asked for it by email, by the same steps as the button in the app: the renewal is
// stopped first, then the files, then the account. Never delete such an account in the Supabase dashboard: that stops no
// subscription. How to work it: docs/runbooks/delete-account-by-email.md
//
//   node scripts/delete_account_on_request.js <email>              looks, and changes nothing
//   node scripts/delete_account_on_request.js <email> --execute    deletes it
//   ... --execute --anyway    although the renewal could not be stopped (only when the person was told and wants it)
//
// It asks the live project with the management token (.claude/token_path.js) and never prints a key.
"use strict";
const fs = require("fs");
const path = require("path");

const REF = "dedsavbjuwgarrhphgnl";

/** What to do with what the look-up found. Pure, for the test. */
function decide(rows, flags) {
  if (rows.length !== 1) return { stop: rows.length === 0 ? "No account has this address." : "More than one account has this address." };
  if (!flags.includes("--execute")) return { stop: "Nothing was changed. Add --execute to delete it." };
  const id = rows[0].id;
  return {
    body: {
      on_behalf_of: id,
      confirmation_token: `DELETE-MY-ACCOUNT-${id.slice(0, 8)}`,
      ...(flags.includes("--anyway") ? { delete_anyway: true } : {}),
    },
  };
}

function lookUp(email) {
  if (!/^[^\s'"\\;]+@[^\s'"\\;]+$/.test(email)) throw new Error("That is not an email address.");
  return `SELECT u.id, u.created_at::date AS since, (SELECT count(*) FROM public.subscriptions s WHERE s.user_id = u.id AND s.status = 'active' ` +
    `AND s.end_date > now()) AS running_plans, (SELECT string_agg(DISTINCT coalesce(s.store, 'web'), ', ') FROM public.subscriptions s ` +
    `WHERE s.user_id = u.id AND s.plan <> 'referral_trial') AS bought_through FROM auth.users u WHERE lower(u.email) = lower('${email}')`;
}

async function main([email, ...flags]) {
  const odd = flags.filter((f) => f !== "--execute" && f !== "--anyway");
  if (!email || odd.length > 0) throw new Error("Usage: node scripts/delete_account_on_request.js <email> [--execute [--anyway]]");
  const { resolveTokenFile } = require(path.join(__dirname, "..", ".claude", "token_path.js"));
  const file = resolveTokenFile(path.join(__dirname, ".."));
  if (!file) throw new Error("No management token on this machine.");
  const token = fs.readFileSync(file.path, "utf8").trim();
  const api = async (method, where, body) => {
    const res = await fetch(`https://api.supabase.com/v1/projects/${REF}/${where}`, {
      method,
      headers: { Authorization: `Bearer ${token}`, "Content-Type": "application/json" },
      body: body && JSON.stringify(body),
    });
    if (!res.ok) throw new Error(`The project answered ${res.status} to ${where.split("?")[0]}.`);
    return res.json();
  };
  const rows = await api("POST", "database/query/read-only", { query: lookUp(email) });
  console.table(rows);
  const { stop, body } = decide(rows, flags);
  if (stop) return console.log(stop);

  const key = (await api("GET", "api-keys?reveal=true")).find((k) => k.name === "service_role")?.api_key;
  if (!key) throw new Error("The project gave no service key.");
  const res = await fetch(`https://${REF}.supabase.co/functions/v1/delete-account`, {
    method: "POST",
    headers: { Authorization: `Bearer ${key}`, apikey: key, "Content-Type": "application/json" },
    body: JSON.stringify(body),
  });
  const answer = await res.json().catch(() => ({}));
  if (res.ok && answer.success) return console.log("Deleted. Now confirm it to the person by email.");
  process.exitCode = 1;
  console.log(
    String(answer.error).startsWith("billing_not_stopped")
      ? "NOT deleted: the subscription could not be stopped, and nothing was erased. Cancel it in RevenueCat (or Razorpay), then run this again."
      : `NOT confirmed: ${res.status} ${answer.error ?? ""} (request ${answer.request_id ?? "unknown"}). Run it without --execute to see whether the account is still there.`,
  );
}

module.exports = { decide, lookUp };
if (require.main === module) {
  main(process.argv.slice(2)).catch((e) => {
    console.error(e.message);
    process.exitCode = 1;
  });
}
