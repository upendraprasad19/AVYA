---
paths:
  - "play_update.dart"
  - "update_source.dart"
---

# An update on Google Play

## Rules

| Rule | What it says |
|---|---|
| Never wait for the Play plugin | `in_app_update` may never answer a `start`, and never answers a `complete`. `PlayUpdate` holds no lock over them: a look at Play (`_look`, ten seconds, one at a time) is the truth, the stream is a shortcut that a restart of the app ends. A tap looks first, always. Rest and timer are set in `_settle` only. |
| Google's window opens only after a tap | The founder's choice (2027-01-01): the same quiet bar as on the web, `UpdateBar` (`lib/shared/widgets/update_bar.dart`) over an `UpdateSource`. Its conditions hold for every source; only an action that ends the app (`restarts`) asks about unsaved work. |

Plan `docs/plans/play-update-prompt.md`; tests `test/services/play_update_test.dart`, `test/widgets/update_bar_test.dart`. An APK that is not from Play never has news.
