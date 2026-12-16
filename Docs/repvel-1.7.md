# Repvel 1.7.1 verification guide

Local build 10 · December 14, 2026 · iOS and watchOS 26 or later

Repvel is the display name. The existing BenchVBT targets, bundle IDs and SwiftData store stay in place. Upgrade both devices for full correction support. The working build has passed local tests. Hardware and independent accuracy checks below remain open.

## Review two kinds of counting errors

| Situation | Action | Expected result |
|---|---|---|
| An unassisted 240 lb bench single stalled and was saved as spotted | In History, open the set, choose **Fix set**, then change **Last detection** to **Failed** and save | 0 completed, 1 failed, 0 spotted. The original reading remains in the rep table. No volume, top set, PR or 1RM for this attempt. |
| Overhead press had eight completions and seven readings | In **Fix set**, tap **+** once and save | 8 completed, 7 measured. Volume uses 8. Best and average use only measured completions. First speed and final loss are unavailable because the missing position is unknown. |
| Eight OHP reps with eight measurements | Leave the count unchanged | 8 completed and 8 measured. No target indicator on OHP. |

On the watch, **Fix last set** is available for 15 minutes or until the next set starts. History also supports corrections. Use **Earlier detections** on iPhone or **Earlier reps** on the watch to correct a specific reading. The minus button removes unmeasured completions first, then marks the last completed detection as extra. Tag an actual failed attempt explicitly.

A short last bench movement can prompt a review. This leaves the count unchanged until the lifter chooses an outcome. A zero-detection set offers **Review Set** and **Discard**. The watch remembers it across a restart and asks for a decision before starting another set. A failed write offers **Retry Save** using the same set ID.

## Read the chart

- Mint marks the fastest measured completion. Amber marks the first detection to reach the target. Blue shows other measurements. Dashed lines use the recorded threshold.
- Bench and beta squat use the current rep and the average of the last two reps. Both must reach the chosen loss relative to the running best. At 20%, speeds of 0.41, 0.43, 0.39, 0.36 and 0.33 m/s finish with 23.3% loss, but the pair averages 19.8% loss. There is no cue. Replacing the last two speeds with 0.34 and 0.28 produces a crossing on rep 5.
- A later fast rep can reduce final loss. The first crossing stays recorded. The detail view distinguishes a crossing discovered at End Set and a request for a live buzz. Only the lifter can report whether a buzz was felt.
- The target belongs to the original detection sequence. Correcting the count preserves that evidence. An older set can show an estimated crossing if the original threshold is available.
- Today compares the first measured completion with the first successful set from the previous training day at the same load and lift. A session estimate uses the highlighted lift and its history. Trends show differences without declaring a plateau from a short run of data.

## Local changes since build 10

- **Bench** waits longer through a quiet mid-press and compares each lockout with the first wrist position to reject post-set movement. **OHP** retries a first press after setup if the wrist turned into position and settled. End the set manually. Saved sets retain their original detections.
- **Triceps Pushdown** is a beta lift for vertical machine handles. Use matching phone and Watch builds. The detector looks for a downward press followed by a return. Counts and speed need field checks. The strength estimate uses reps and weight.
- **Lock Screen** updates are sent in order. The Watch requests a reply after the phone writes the update and resends the latest state on reconnection. After ten minutes of rest the clock stops and the apps request dismissal. A disconnected, suspended phone can keep a stale card until it wakes. This leaves the workout running.
- **Set details → Report a problem** opens a note. **Draft email to support** prepares a message with notes and the phone build for review. Keep health details and workout files out of support email. There is no automatic upload or agent inbox. For private analysis, use the trace workflow below.

## Keep one motion trace

1. Before training, turn on **Settings → Buffer last set** on the watch. This holds the set’s wrist motion in memory. The default is off.
2. After ending the set, review any correction and select **Keep trace on iPhone** on the watch before the next set. Alternatively, open the saved set on iPhone, tap **Report a problem → Keep trace from Watch** and wait for **Export private trace**. The request names this set only. Export includes the typed notes, or existing trace notes if the field is empty. To save notes on the phone, use the next step. The watch queues the file for the paired phone. Starting another set, disabling the buffer, discarding a draft or ending the app can clear unsaved motion.
3. Open the set or **Settings → Optional diagnostics** on iPhone. Add notes about actual reps, assistance, unusual pauses and the rep where a buzz was felt. Tap **Save notes**. Use **Share this trace** to export a single JSON with the notes, measurements, original timestamps, corrections and motion segments. The ordinary share image omits this information.
4. Each device retains at most five saved traces. The seven-day lifetime starts when the trace was kept. Editing notes does not extend it. The app prunes files when opened or accessed. **Delete trace** queues removal on the other device too. Previously exported files are independent copies.
5. **Record debug dump** is separate. Enable it beforehand for full calibration folders and raw 800 Hz capture where supported. The watch retains up to ten folders. Ordinary detection uses 200 Hz device motion when available, with a 100 Hz fallback. Enabling a setting later cannot recreate past motion. In new dumps, look in `meta.json` for `mirror` notes. They log replies received during the set with round-trip time and the count ActivityKit returned, or an unavailable connection. A reply cannot verify the exact time a rep became visible. The file closes at set end, so late replies may be missing.

Replay either format from the repository root. Replace the example paths with local files.

```sh
swift run --package-path Packages/VBTCore vbt-replay /path/to/Repvel-trace.json
swift run --package-path Packages/VBTCore vbt-replay /path/to/set-folder/motion200.csv
```

A JSON replay processes sensor segments separately and prints the total detections alongside the saved count, outcomes and target event. It omits free-text notes. The time from a detected top to the app’s callback measures software delivery. It does not measure tactile latency.

**CSV export** preserves the original eleven columns. Column `reps` counts unassisted completions. Column `rep_mcvs` preserves the original detection sequence. Read it with `detection_outcomes`, `missed_reps`, `extra_detections`, `failed_attempts` and `spotted_reps`. The remaining columns identify the set, target, haptic request, build, sensors, timing, travel, peaks and durations. Empty fields mean unavailable. Motion samples and notes stay in the opt-in trace.

## Reproduce local checks

Run the following from the project root, with the usual local signing configuration already present. XcodeGen regenerates the ignored project. Select a simulator in Xcode and run the BenchVBTPhone test action. The command-line equivalent uses an available simulator UUID in `SIMULATOR_ID`.

```sh
swift test --package-path Packages/VBTCore
python3 -m unittest discover -s scripts
xcodegen generate
xcodebuild -project BenchVBT.xcodeproj -scheme BenchVBTPhone \
  -destination "platform=iOS Simulator,id=$SIMULATOR_ID" -parallel-testing-enabled NO test
xcodebuild -project BenchVBT.xcodeproj -scheme BenchVBTPhone -configuration Release \
  -destination 'generic/platform=iOS' CODE_SIGNING_ALLOWED=NO build
```

The tests include an actual temporary SQLite store with the 1.6 schema, duplicate and stale updates, offline corrections, a simulated failed commit, a queue restored from preferences, trace retention and image rendering. Swift tests exercise a switch after rep three, a target crossing at End Set, late callback rejection and previously recorded fixtures.

**Visual checks.** On an iPhone SE and a larger phone, check light and dark appearance, increased text size, readable chart values, a long set, a manual entry, an empty session and both first launch and upgrade. Tap **Next set**, type 227.5, switch to OHP and back, then preview a share image. Verify the weight and chart numbers scale together. On a 41 mm watch, inspect setup, last-set correction, no readings, a target hit, speed-only OHP and the backup sensor warning.

In Debug, use `-demo` to open isolated example history. Add any one of the following groups of launch arguments.

| Screen | Arguments |
|---|---|
| First launch or update | `-firstLaunch -emptyDemo` or `-upgrade` |
| Live bench without or with a cue | `-demoLive` or `-demoLive -target` |
| Speed-only lift | `-demoLive -target -ohp` |
| Saved, corrected or shared set | `-openSet latest` plus `-failedBench`, `-missedOHP`, `-fixSet` or `-shareSet` |
| Filter and manual entry | `-tab history -manyLifts` or `-tab history -logSet` |
| Personal best | `-celebrate` |

The watch simulator accepts `-watchExample` followed by `setup`, `saved`, `fix`, `ready`, `live`, `ohp`, `backup` or `settings`. These are read-only previews. The in-app practice workout works independently without developer flags.

## TestFlight packaging · December 15, 2026

Use the **BenchVBTPhone** scheme for TestFlight. Its Release archive embeds the Watch app and the Lock Screen extension. The **BenchVBT** scheme uses the separate WatchArchive configuration for a Watch-only archive. Leave the scheme's configuration selected. Both use the existing local signing configuration.

For an offline inspection from the repository root, run the following with the local configuration already present.

```sh
xcodegen generate
mkdir -p build
out=$(mktemp -d "$PWD/build/testflight.XXXXXX")
xcodebuild -project BenchVBT.xcodeproj -scheme BenchVBTPhone \
  -destination 'generic/platform=iOS' -archivePath "$out/Repvel.xcarchive" \
  CODE_SIGNING_ALLOWED=NO archive
python3 scripts/check_testflight_archive.py "$out/Repvel.xcarchive"
```

The [archive check](../scripts/check_testflight_archive.py) checks the main application path, embedded products, identifiers, versions, usage strings and privacy declarations. This local archive is unsigned. For distribution, select the enrolled team for all three targets, verify HealthKit provisioning and confirm the bundle identifiers match the app record. Use **Product → Archive** in Xcode for a generic iOS device with normal signing. Validate in Organizer before [uploading to App Store Connect](https://developer.apple.com/help/app-store-connect/manage-builds/upload-builds/). Choose a build eligible for [external testing](https://developer.apple.com/help/app-store-connect/test-a-beta-version/invite-external-testers/). Check the public privacy policy URL and compare it with Settings → Privacy policy on both devices.

Both apps declare the [file timestamp reason](https://developer.apple.com/documentation/bundleresources/app-privacy-configuration/nsprivacyaccessedapitypes/nsprivacyaccessedapitype) for pruning saved traces. New Watch recordings use set start as the time origin across sensor changes. Legacy keys `bootReference`, `bootReferenceSeconds` and CSV `boot_unix_s` still give the reference to add to sample times to obtain wall time. Older records retain their previous origin.

## Story cards and icons in build 10

In Set details, tap Share. Drag across or up the preview and release. The report should follow the drag, the light should move, and the report should settle in the middle. With Reduce Motion on, the preview stays still. The PNG always uses the neutral position. Its centered report occupies 78% of the width of a 1080 × 1920 image, with about 119 pixels on each side and 281 pixels above and below. Check the actual Instagram Story composer on your device with a ten-rep set and multiple PRs. Check the wordmark, rightmost number, entire chart, records and footer before posting.

The home screen icons and the in-app mark share the same vector geometry. Regenerate the iPhone variants, Watch icon and design reference from the project root with these commands.

```sh
swiftc BenchVBTPhone/Design/RepvelMark.swift Design/make-icon.swift -o /tmp/repvel-icon
/tmp/repvel-icon --assets
```

## Still to verify on paired hardware

Use disposable test sets and export any existing data first. Keep the detector configuration fixed while collecting evidence.

- [ ] Check first-use authorization, a denial and recovery. A phone-started set should reach a sleeping watch with the correct exercise, exact load and threshold. Check both starting directions. Confirm optional body-weight permissions are separate.
- [ ] Save a watch-only set away from the phone, edit it, then reconnect. Check that both devices converge to one corrected set. Repeat after deleting a disposable set and requesting full history. Verify that a stale delivery cannot restore it.
- [ ] Test a short movement, a paused set, successive touch-and-go reps, an interrupted set and End Set from the Lock Screen. Check counts, whether a cue arrived before the next rep, the rest timer and the next load. Dismissing the Live Activity should leave the workout running. End Workout should close the card.
- [ ] Keep one trace, add notes, export, replay, delete and reconnect. Confirm no duplicate trace or stale transfer restores a deleted file. Use **Resend to iPhone** on the watch if needed.
- [ ] Start a set from the phone, lock it, and record whether each count appears before unlocking. End the set from the Watch. Check rest begins at save time, a new set cancels the old timeout, and ten minutes without another set dismisses the card while the workout continues. Repeat after briefly disconnecting the devices.
- [ ] Request a buffered trace from the phone, export it privately, then replay it. Try requesting an older unkept set after a new set starts. Verify that the new set is never substituted. Inspect a support draft without sending it.
- [ ] Record watch model, OS, battery before and after, and elapsed time. Compare similar workouts with diagnostics off, the last-set buffer on and full debug enabled separately. Check sample rates, sensor fallback and gaps. Confirm earlier reps remain after a fallback.

## Field validation

1. Film at least 30 bench reps over five or six sets with the side-view slow-motion procedure in [the calibration guide](calibration-howto.md). Measure travel. Track OHP separately. Log missing sets, extra detections and missed reps even when totals happen to match.
2. Compare with `python3 scripts/calibrate.py compare video.csv export.csv --date YYYY-MM-DD --exercise bench --threshold 20`. Use the chosen threshold. Match video reps to original detection numbers. The script replays the cue rule. Record the lifter’s felt timing separately.
3. Keep three bench sets each from three to five additional lifters out of tuning. Report exact sets over all sets, missing sets, missed and extra detections, matched speed error and bias, and cues that were early, on time, late or absent. Break out 100 Hz, 200 Hz and mixed-source sessions. Preserve the original version and test changes on separate recordings.
4. Repeat the same load and setup on three days to estimate ordinary variation. The 13 recorded fixtures are regression cases, including five bench sets with 34 labeled reps. They cannot establish accuracy for new lifters.
5. Ask five testers to start, save, explain the cue and correct a set without coaching. Log how many return unaided on their next bench day and can explain a same-load comparison. Three of five is a proposed threshold for expanding the pilot. It does not predict paid conversion.
