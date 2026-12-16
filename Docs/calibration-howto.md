# Checking bar speed against slo-mo video

BenchVBT has not yet been compared against a reference for m/s. This page shows you how to make that comparison with a phone, a tape measure and `scripts/calibrate.py`. You don't need any extra hardware.

The video gives a reference speed for each rep from bar travel ÷ time from the bottom to lockout. The script compares those speeds with the app's CSV export and can replay the TARGET HIT rule on both sequences. It runs with macOS's Python 3.9 and newer Python versions.

## 1. Film
- **Phone:** use a tripod, side-on to the bench, 2–3 m away, in landscape. Put the lens at bar height, about halfway between the chest and lockout.
- **Settings:** Slo-mo at **240 fps** (120 works, with twice the timing error). Tap and hold on the bar to lock focus and exposure. Use good light, because dim slo-mo blurs.
- **Framing:** the end of the bar (or the plate's center) stays in frame for the whole rep. One set per clip is easiest.
- **Watch:** wear it in the same place every set (snug, above the wrist bone). Turn on Settings ▸ Record debug dump if you also want the raw sensor data.
- For a TARGET HIT check, record the target percentage and keep it constant for the sets you compare. After each set, note the first rep where you felt the target buzz or saw **TARGET HIT**, or record that it never appeared.
- **Getting the clip to the Mac:** use AirDrop with **Options ▸ All Photos Data** turned on. Then check the frame rate: in QuickTime, open Window ▸ Show Movie Inspector and look at FPS. If it says 30, the slow-motion has been baked in, so export it again.

## 2. Measure the bar's travel once
- **Measure:** with the empty bar, measure from the floor to the bar at chest touch, then at lockout, using the same grip and arch you'll lift with. **travel_cm = lockout − chest.**
- **Why it matters:** every rep is assumed to travel this far. A 1 cm mistake on 40 cm is a 2.5% error in every rep, so measure carefully.
- **Changes during the session:** if your grip or arch changes, measure again and put the new number on that set's first row.

## 3. Find the start and end frames
- **Start:** the first frame where the bar moves *up* after touching the chest.
- **End:** the first frame where it stops rising at lockout.
- **Burning frame numbers into the video:** if your player doesn't show frame numbers, you can add them (needs a Homebrew `ffmpeg` that includes drawtext):
  `ffmpeg -i set1.mov -vf "drawtext=text='%{frame_num}':x=40:y=40:fontsize=64:fontcolor=white:box=1:boxcolor=black" set1-frames.mp4`
- **Players that show time instead:** frame = seconds × fps.
- **Picking error:** being one frame off at each end is normal. At 240 fps that's about ±2% on a 0.4 s rep and ±1% on a 1 s rep. The script shows this as the `±` column. If the app's error is smaller than `±`, the video can't tell the two apart.

## 4. Write the CSV
Write one row per filmed rep, including reps the watch missed. Film the whole set so the replay includes every rep. `fps` and `travel_cm` carry down from the set's first row.

```
set,rep,fps,start_frame,end_frame,travel_cm,app_rep
1,1,240,1180,1274,41.5,
1,2,,1650,1749,,missed
1,3,,2120,2228,,2
2,1,240,840,951,41.5,
```

- **set:** the set's position among the sets the watch recorded **that day** (1 = the first one). Warm-ups the watch recorded count too. The script prints each set's time, weight and reps so you can check you have the right one.
- Leave `app_rep` blank when the video and watch rep numbers are the same. Enter `missed` when the watch skipped a filmed rep, and use the watch's rep number for any shifted matches. In the example, the watch skipped video rep 2, so video rep 3 maps to watch rep 2.
- If the watch counted an extra rep, leave that **watch number** unassigned. When the counts differ, enter `missed` or at least one explicit watch rep number to confirm you checked the alignment. For an extra rep at the end, explicitly map the last filmed rep to its watch rep number. The tool rejects duplicate or out-of-order watch mappings.
- Check the alignment even when the totals agree. One extra rep can cancel out one missed rep in the count.
- If the watch missed an entire set, log that separately. Set numbers come from saved watch sets, so check the time and weight before matching later sets.

Then export from the app (Settings ▸ Export CSV) and run:
```
python3 scripts/calibrate.py compare calibration.csv BenchVBT-sets-YYYY-MM-DD.csv --date YYYY-MM-DD --threshold 20
```
Use the target percentage you recorded in place of `20`. Omit `--threshold` for a speed and rep-count comparison. If the day includes several lifts, `--exercise bench` limits the report and numbers sets among bench sets only.

Keep videos and CSVs out of the repo. `debug-dumps/` is ignored, so it's a good place for them.

## 5. How many sets and reps
- **Aim for 30 or more reps across 5–6 sets, covering the whole speed range.** A light set (about 1 m/s) through a heavy one near failure (under about 0.4 m/s).
- **Why 30:** the scatter (SD) behind the limits of agreement is itself an estimate. With 10 reps, the true SD could be about 30% lower to 80% higher than what you measured. With 30 reps that narrows to about −20% to +35%. 30 is a common rule of thumb, not a hard rule.
- **Why a wide speed range:** some errors only show up at certain speeds. For example, a watch can read well on fast reps and drift on slow grinders. You can't see that pattern (proportional bias) if every rep is about the same speed.
- **Suggested sets:** about 50% 1RM × 6, 60% × 5, 70% × 5, 80% × 4–5, and 85–90% to near failure. Rest fully between sets so each one is a clean, honest effort.

## 6. Reading the numbers
| Number | Meaning |
|---|---|
| **Bias** (mean error) | On average, how much the app reads high (+) or low (−) |
| **MAE** | Typical size of the error on one rep, ignoring direction |
| **% error / MAPE** | The same two, relative to the rep's speed (fairer across fast and slow reps) |
| **Bland-Altman limits** | Bias ± 1.96 SD. About 95% of single reps should land within this range of the video |
| **SEE** | Error left over after the best straight-line fit. Small SEE with a big bias means a single correction would fix it |
| **Proportional slope** | Near 0 means the error is the same at every speed. Far from 0 means it grows or shrinks with speed |
| **End-of-set velocity-loss diff** | Difference in the drop from the fastest rep to the last. Each side uses its entire sequence, including missed or extra detections |
| **TARGET HIT replay** | First crossing for video and watch. Both the current rep and the average of the last two must be down by the target percentage from the fastest rep so far |

Read the replay alongside your notes about the actual haptic. The replay uses rounded speeds from the saved export, which can include reps the watch only detected when you ended the set. A result of “1 rep late” means the first watch crossing maps to a filmed rep one later than the video crossing.

**What counts as "good enough":** there's no single agreed cut-off, so these are rules of thumb.
- **Under 0.05 m/s:** one validation study treated an error of 0.1 m/s as negligible for training, and discussed 0.05 m/s for mean velocity [1].
- **0.064 m/s:** an Apple Watch study reported a standard error of 0.064 m/s against a reference [2]. That's a realistic level for a wrist sensor.
- **How much a speed error matters for loading:** on the bench, speed tracks %1RM very closely (R² = 0.98), from about 0.16 m/s at a 1RM up to over 1 m/s at light loads [3]. So a 0.05 m/s error is worth a few % of 1RM. That figure is my inference, not a published threshold.
- **Not confirmed:** the large 2021 device review [4] judged devices partly on limits of agreement. I couldn't confirm the exact cut-offs it used.
- **Velocity loss within 5 points:** this is my own working target, not a published one.

The script checks |bias| ≤ 0.05, limits ≤ ±0.10 and SEE ≤ 0.10 m/s. Treat those as targets you'd want to hit, not as a guarantee.

**Sources:**
1. [Sports 2021, placement study](https://www.ncbi.nlm.nih.gov/pmc/articles/PMC8472848/)
2. [Sports 2023, Apple Watch study](https://pubmed.ncbi.nlm.nih.gov/37505612/)
3. [González-Badillo & Sánchez-Medina 2010](https://www.thieme-connect.de/products/ejournals/pdf/10.1055/s-0030-1248333.pdf)
4. [Weakley et al. 2021](https://digibug.ugr.es/bitstream/handle/10481/66805/Weakley2021_Article.pdf?sequence=1)
