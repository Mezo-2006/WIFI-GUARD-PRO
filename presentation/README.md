# WiFi Guard Pro: cinematic presentation

One offline HTML file. No server, no internet, no install on the presenting machine.

## Open it
Double-click `dist/index.html` (Chrome or Edge recommended; WebGL needed for the 3D scenes, a flat fallback is used otherwise).

## Rebuild after editing
```bash
cd presentation
npm install
npm run build        # writes dist/index.html
```
Names of the six members: edit `MEMBERS` at the top of `src/data.js`, then rebuild.
Member 6 (modules 06 to 11: AI, labs, GUI) is inferred from the repo history; correct it if needed.

## Keys
Right / Down / Space / PageDown next · Left / Up / PageUp back · Home / End · 1-9 jump · O overview · N notes · P presenter window ·
F fullscreen · T timer · K pause · A autoplay · R restart slide animation · M sound · ? help · Esc close panels.
Touch: swipe left/right.  URL: `index.html#/6` opens slide 6.

## Interactive moments
Slide 7 Network Doctor (click a layer in 3D or a button; drag to orbit) · slide 8 live quality-score gauge ·
slide 11 data-cap accounting across reboots · slide 18 all 50 tools in 3D (hover, click a category).
Slide 14 meets Guard, the AI assistant, as a 3D robot (click Ask Guard, then Allow or Decline). Slides 6, 9, 10, 12, 15, 16 are plain-language tours that list every command, six categories, 50 commands in total.

## What is real and what is simulated
Real: the 7 doctor layers and their exact messages (diagnose.sh), the quality-score formula (connectivity.sh), the data-cap algorithm (quota.sh),
the ip fixtures (tests/fixtures), the 50-entry tool catalog (`cc_catalog`), the WGP-FEATURE lines, the test file list.
Simulated and labelled as such: traffic numbers, the Doctor outputs for a chosen failure, interface mock-ups, the sample report values.
Test counts (770 passed / 22 failed of 792) were measured on a Windows laptop; run `bash tests/run_tests.sh` on Ubuntu and update `TESTS` in `src/data.js`.
