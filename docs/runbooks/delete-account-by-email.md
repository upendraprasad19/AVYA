# Somebody asks by email for their account to be deleted

The website promises it within 30 days. Never delete the account in the Supabase dashboard: that stops no subscription.

1. A sender's address can be forged and a deletion cannot be undone. Write a NEW message to the address of the account (no
   reply to what came in), ask for a yes, and wait for it. Or ask them to delete in the app: Profile, Delete account.
2. Look: `node scripts/delete_account_on_request.js <email>`. It changes nothing and shows whether a plan runs.
3. Delete: the same with `--execute`. The server stops every renewal first, then erases.
4. "NOT deleted: the subscription could not be stopped": nothing was erased. Cancel it in RevenueCat (Customers, the user's
   id, Cancel; never Refund), or a `sub_...` id in the Razorpay dashboard (Subscriptions, Cancel), then run step 3 again. `--anyway` only when the person knows that Google may go on charging
   and wants it; the server then tries again every hour.
5. Answer the person: the account is deleted, the subscription does not renew, nothing was paid back. If they had a plan,
   they can check it at https://play.google.com/store/account/subscriptions.
