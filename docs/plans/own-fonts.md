# The app's fonts are in the app (OI-773)

Execution mode: inline. Blast radius: account by paths (`lib/core/theme`, `pubspec.yaml`). App code and files only: no server function, no migration.

## 1. What is wrong

`lib/core/theme/typography.dart` asked the `google_fonts` package for DM Sans, Fraunces and JetBrains Mono, and no font file was in the app. Two things a user sees:

1. **The first start.** The files come from Google one by one. The text changes its shape and its width while the user reads; without a network the phone's own font stays.
2. **Every bold text.** The package makes a family of ONE weight for each style (`DMSans_regular`). Hundreds of places set a weight with `copyWith(fontWeight: …)`; the family has no such weight, so the regular letter was drawn smeared.

## 2. The change

- The files of the three families are in `assets/fonts/`, declared under `fonts:` in `pubspec.yaml`: DM Sans and Fraunces from 400 to 900, JetBrains Mono from 400 to 800 (it is not drawn heavier), Fraunces italic from 400 to 700 (no other italic was asked of Google; a DM Sans italic is slanted, as before). 21 files, 1.6 MB, the same files the package fetched, each checked by its checksum.
- `typography.dart` names the family in a plain `TextStyle`. Sizes, weights, spacing and colours do not change.
- The licence texts (SIL OFL 1.1) are assets and stand on the licence page (`lib/core/theme/app_licences.dart`).
- `google_fonts` is a package of the tests only: twenty test files import it (they warmed its cache; that does nothing now). The gate that kept DM Sans inside `typography.dart` now keeps the package out of `lib/`.

- **Three texts on a phone 360 wide** (the width of most Android phones), seen in the web build with the real letters. Home's card broke a word: "RECOVER" and under it "Y"; `WardWholeWords` shrinks a title until its longest word fits, at most to half its size. The title may take three lines there, and four where large text leaves a small phone no room: "FULL BODY + CORE" was cut after two, and after three at 320 with text 1.3. "LOG HYDRATI…" shrinks to its button as "LOG FOOD" beside it does. A session's name in the week's list takes a second line ("FULL BODY + C…").

## 3. What to expect

- Bold text is a few percent wider than the smeared one (the regular letter's width). Every screen of the walk is looked at again in a web build, at 400 and at 320 wide.
- The web app loads the files at its start, from its own address: 1.6 MB (0.9 MB compressed), then from the browser's store for thirty days (`vercel.json`), so a font file that ever changes needs a new name; its first picture waits for them. Before, it loaded the ones it met from Google. Flutter itself still fetches one font from Google on the web (Roboto), and the letters of other scripts.
- The app grows by about 1 MB (compressed).
- The date and time pickers keep Flutter's own font, on purpose (`responsive_picker_builder.dart`); its test knows the new family's name.
- Hindi and other scripts: these families have no such letters; the system's font steps in on a phone, Google's on the web, as before. So does it for a rupee sign in JetBrains Mono and for a tick or a star.
- Two places named a family that did not exist until now (the quote mark behind a coach's sentence, the size of the waving hand on Home) and get it.
- The digits of Fraunces are not all of one width, as before; the style asks for it and the file has none.

## 4. Tests

`test/core/app_fonts_test.dart`: a file for each weight the app writes, each file is of the weight and slant the list says (read from the file), nothing undeclared, the licence page's own texts, the families of the theme's styles, bold text measured wider than regular with the real files, the fifteen styles of the design by value, the names on Home's card at 360 and at 320 with large text, a session's name in its row of the week, and the web server's rule for the files. `no_raw_google_fonts_test.dart`: a planted file fails the gate, wherever it stands under `lib/`. `test/widgets/ward_whole_words_test.dart`: the three texts, and the new title inside an IntrinsicHeight, under a tap, on the line of its neighbour, centred, and at widths between whole numbers.
