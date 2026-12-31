---
paths:
  - "web_update.dart"
  - "web_update_fetch_stub.dart"
  - "web_update_fetch_web.dart"
---

# A newer web version is live

## Rules

| Rule | What it says |
|---|---|
| **An open web tab keeps the version it loaded** | `scripts/vercel_build.sh` makes one id from the CONTENT of what goes into the app, compiles it in (`WEB_BUILD_ID`) and writes it to `build/web/build_id.json`; `WebUpdate.check` compares the two and `WebUpdateBar` (`lib/shared/widgets/web_update_bar.dart`) says so above the tabs. Never `version.json`: it stays the same between two web releases. A new input of the web build outside `lib web assets pubspec.*` belongs in the script's list. |
| **The page never reloads by itself, and never over work** | The bar stands back while anything is open on ANY tab, a call is under way, or a payment is being confirmed (the page holds the backup of a late webhook). The tap looks at all of it again, then asks if something unsaved lies there. Work that only a screen's own State knows (an upload, a dictation) goes under `UnsavedWork` (`lib/core/router/unsaved_work.dart`); a new long call of a tab's first screen goes into `_mayShow`. |

Plan `docs/plans/web-update-bar.md`; tests `test/services/web_update_test.dart`, `test/widgets/web_update_bar_test.dart`, `test/contracts/web_build_id_test.dart`.
