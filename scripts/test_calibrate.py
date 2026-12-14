"""Tests for scripts/calibrate.py. Run: python3 -m unittest discover -s scripts

The fake dataset is small enough to check by hand (numbers worked out in the comments).
"""
import contextlib
import io
import math
import os
import sys
import tempfile
import unittest

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import calibrate as cal  # noqa: E402

# One set at 240 fps, 40 cm of travel. Concentric frames → durations → reference MCV:
#   rep 1: 96 frames  = 0.400 s → 0.40 / 0.400 = 1.00 m/s
#   rep 2: 120 frames = 0.500 s → 0.80 m/s
#   rep 3: 160 frames = 0.667 s → 0.60 m/s
#   rep 4: 240 frames = 1.000 s → 0.40 m/s
CALIBRATION = """\
# filmed on a fake day
set,rep,fps,start_frame,end_frame,travel_cm
1,1,240,1000,1096,40
1,2,,2000,2120,
1,3,,3000,3160,

1,4,,4000,4240,
"""

# The app read each rep a little differently: errors +0.05, +0.02, −0.02, +0.03 m/s.
# Set 1 that day is the 09:10 row (rows are out of order on purpose); the manual row
# and the other day are ignored.
EXPORT = """\
date,exercise,weight_lb,reps,spotted_reps,best_mcv,first_rep_mcv,velocity_loss_pct,rep_mcvs,manual
2026-01-02T09:30:00-08:00,bench,185,3,0,0.700,0.700,10.0,0.700;0.650;0.630,false
2026-01-02T09:10:00-08:00,bench,135,4,0,1.050,1.050,59.0,1.050;0.820;0.580;0.430,false
2026-01-02T09:20:00-08:00,bench,155,5,0,,,,,true
2026-01-01T18:00:00-08:00,bench,225,2,0,0.400,0.400,5.0,0.400;0.380,false
"""

# Exports from before the exercise column: same sets, no lift.
OLD_EXPORT = "\n".join(
    ",".join(c for i, c in enumerate(line.split(",")) if i != 1) for line in EXPORT.splitlines()
) + "\n"

# A day with squats between the bench sets.
MIXED_EXPORT = """\
date,exercise,weight_lb,reps,spotted_reps,best_mcv,first_rep_mcv,velocity_loss_pct,rep_mcvs,manual
2026-01-02T09:10:00-08:00,bench,135,4,0,1.050,1.050,59.0,1.050;0.820;0.580;0.430,false
2026-01-02T09:15:00-08:00,squat,225,5,0,0.600,0.600,20.0,0.600;0.550;0.500;0.490;0.480,false
2026-01-02T09:30:00-08:00,bench,185,3,0,0.700,0.700,10.0,0.700;0.650;0.630,false
"""

APP_SET_1 = [1.05, 0.82, 0.58, 0.43]
REFERENCE = [1.0, 0.8, 0.6, 0.4]


def lines(text):
    return io.StringIO(text)


class ReferenceTests(unittest.TestCase):
    def test_reference_mcv_from_frames(self):
        reps = cal.parse_calibration(lines(CALIBRATION))
        self.assertEqual([(r.set, r.rep) for r in reps], [(1, 1), (1, 2), (1, 3), (1, 4)])
        for rep, want in zip(reps, REFERENCE):
            self.assertAlmostEqual(rep.mcv, want, places=9)

    def test_fps_and_travel_carry_down(self):
        reps = cal.parse_calibration(lines(CALIBRATION))
        self.assertTrue(all(r.fps == 240 and r.travel_cm == 40 for r in reps))

    def test_uncertainty(self):
        # ±1 frame at each end adds 2/240 s on 0.4 s (2.08%), plus 0.5 cm on 40 cm (1.25%).
        rep = cal.parse_calibration(lines(CALIBRATION))[0]
        self.assertAlmostEqual(rep.mcv_uncertainty(), (2 / 240) / 0.4 + 0.5 / 40, places=9)

    def test_rejects_bad_rows(self):
        header = "set,rep,fps,start_frame,end_frame,travel_cm\n"
        with self.assertRaisesRegex(ValueError, "end_frame must be after"):
            cal.parse_calibration(lines(header + "1,1,240,100,90,40\n"))
        with self.assertRaisesRegex(ValueError, "needs fps"):
            cal.parse_calibration(lines(header + "1,1,,100,190,40\n"))
        with self.assertRaisesRegex(ValueError, "missing columns: travel_cm"):
            cal.parse_calibration(lines("set,rep,fps,start_frame,end_frame\n1,1,240,0,10\n"))

    def test_rejects_invalid_rep_mappings(self):
        header = "set,rep,fps,start_frame,end_frame,travel_cm,app_rep\n"
        for value in ("0", "-1", "2.5", "maybe"):
            with self.subTest(value=value), self.assertRaisesRegex(ValueError, "app_rep must be blank"):
                cal.parse_calibration(lines(header + f"1,1,240,0,96,40,{value}\n"))


class ExportTests(unittest.TestCase):
    def test_picks_the_day_skips_manual_and_numbers_in_time_order(self):
        sets = cal.parse_export(lines(EXPORT), "2026-01-02")
        self.assertEqual([(s.number, s.weight_lb) for s in sets], [(1, 135), (2, 185)])
        self.assertEqual(sets[0].rep_mcvs, APP_SET_1)

    def test_exports_without_exercise_column_still_parse(self):
        self.assertNotIn("exercise", OLD_EXPORT.splitlines()[0])
        self.assertEqual(cal.parse_export(lines(OLD_EXPORT), "2026-01-02"),
                         cal.parse_export(lines(EXPORT), "2026-01-02"))
        # …and count as bench when filtering by lift.
        self.assertEqual(len(cal.parse_export(lines(OLD_EXPORT), "2026-01-02", "bench")), 2)

    def test_exercise_filter_renumbers_that_lifts_sets(self):
        everything = cal.parse_export(lines(MIXED_EXPORT), "2026-01-02")
        self.assertEqual([s.weight_lb for s in everything], [135, 225, 185])
        bench = cal.parse_export(lines(MIXED_EXPORT), "2026-01-02", "bench")
        self.assertEqual([(s.number, s.weight_lb) for s in bench], [(1, 135), (2, 185)])
        squat = cal.parse_export(lines(MIXED_EXPORT), "2026-01-02", "squat")
        self.assertEqual([(s.number, s.weight_lb) for s in squat], [(1, 225)])


class MatchTests(unittest.TestCase):
    def setUp(self):
        self.video = cal.parse_calibration(lines(CALIBRATION))
        self.app = cal.parse_export(lines(EXPORT), "2026-01-02")

    def test_matches_by_set_and_rep(self):
        (matched,), warnings = cal.match(self.video, self.app)
        pairs = matched.pairs
        self.assertEqual(warnings, [])
        self.assertEqual([p.app for p in pairs], APP_SET_1)
        self.assertEqual([round(p.error, 9) for p in pairs], [0.05, 0.02, -0.02, 0.03])

    def test_middle_miss_preserves_later_pairs(self):
        header = "set,rep,fps,start_frame,end_frame,travel_cm,app_rep\n"
        video = cal.parse_calibration(lines(header + "2,1,240,0,96,40,\n2,2,240,0,96,40,missed\n"
                                             "2,3,240,0,96,40,2\n2,4,240,0,96,40,3\n3,1,240,0,96,40,\n"))
        (matched,), warnings = cal.match(video, self.app)
        self.assertEqual([(p.rep, p.app_rep, p.app) for p in matched.pairs],
                         [(1, 1, 0.70), (3, 2, 0.65), (4, 3, 0.63)])
        self.assertEqual(len(matched.video_reps), 4)
        self.assertTrue(any("no set 3" in w for w in warnings))

    def test_rejects_ambiguous_or_invalid_alignment(self):
        header = "set,rep,fps,start_frame,end_frame,travel_cm,app_rep\n"
        for mappings, expected in (
            ([(1, ""), (2, "")], "confirm the mapping"),
            ([(1, ""), (2, "3"), (3, "")], "duplicate or out-of-order watch rep 3"),
            ([(1, "2"), (2, "1"), (3, "3")], "duplicate or out-of-order watch rep 1"),
            ([(1, ""), (1, "2"), (3, "")], "duplicate video rep number"),
            ([(1, ""), (2, ""), (3, "4")], "watch rep 4 is outside"),
        ):
            with self.subTest(mappings=mappings), self.assertRaisesRegex(ValueError, expected):
                video = cal.parse_calibration(lines(header + "".join(
                    f"2,{rep},240,0,96,40,{mapping}\n" for rep, mapping in mappings
                )))
                cal.match(video, self.app)


class AgreementTests(unittest.TestCase):
    def pairs(self, app, ref):
        return [cal.Pair(1, i + 1, i + 1, r, a, 0.0) for i, (a, r) in enumerate(zip(app, ref))]

    def test_hand_computed_summary(self):
        a = cal.agreement(self.pairs(APP_SET_1, REFERENCE))
        # errors +0.05 +0.02 −0.02 +0.03 → mean 0.02; deviations .03 0 −.04 .01 → SS .0026, SD √(.0026/3)
        sd = math.sqrt(0.0026 / 3)
        self.assertEqual(a.n, 4)
        self.assertAlmostEqual(a.bias, 0.02, places=9)
        self.assertAlmostEqual(a.sd, sd, places=9)
        self.assertAlmostEqual(a.loa_low, 0.02 - 1.96 * sd, places=9)
        self.assertAlmostEqual(a.loa_high, 0.02 + 1.96 * sd, places=9)
        self.assertAlmostEqual(a.mae, 0.03, places=9)
        # % errors: +5, +2.5, −3.333…, +7.5
        self.assertAlmostEqual(a.mean_pct_error, (5 + 2.5 - 10 / 3 + 7.5) / 4, places=9)
        self.assertAlmostEqual(a.mape, (5 + 2.5 + 10 / 3 + 7.5) / 4, places=9)
        self.assertAlmostEqual(a.r, 0.9952718411247496, places=12)

    def test_correlation_is_undefined_for_constant_speeds(self):
        for app, ref in (([0.8] * 4, REFERENCE), (APP_SET_1, [0.8] * 4)):
            with self.subTest(app=app, ref=ref):
                self.assertTrue(math.isnan(cal.agreement(self.pairs(app, ref)).r))

    def test_constant_offset_has_no_scatter_or_proportional_bias(self):
        a = cal.agreement(self.pairs([r + 0.08 for r in REFERENCE], REFERENCE))
        self.assertAlmostEqual(a.bias, 0.08, places=9)
        self.assertAlmostEqual(a.sd, 0.0, places=9)
        self.assertAlmostEqual(a.see, 0.0, places=9)
        self.assertAlmostEqual(a.proportional_slope, 0.0, places=9)
        self.assertTrue(any("fixed correction" in line for line in cal.verdict(a)))

    def test_proportional_bias_is_flagged(self):
        a = cal.agreement(self.pairs([r * 1.3 for r in REFERENCE], REFERENCE))
        self.assertAlmostEqual(a.mean_ratio, 1.3, places=9)
        self.assertGreater(a.proportional_slope, 0.1)
        self.assertTrue(any("Proportional bias" in line for line in cal.verdict(a)))

    def test_needs_three_reps(self):
        with self.assertRaises(ValueError):
            cal.agreement(self.pairs([1.0, 0.9], [1.0, 0.9]))

    def test_velocity_loss_matches_app_definition(self):
        # Fastest to last: video (1.0 − 0.4) / 1.0 = 60%; app (1.05 − 0.43) / 1.05 ≈ 59.05%
        self.assertAlmostEqual(cal.velocity_loss(REFERENCE), 60.0, places=9)
        self.assertAlmostEqual(cal.velocity_loss(APP_SET_1), 100 * 0.62 / 1.05, places=9)


class TargetReplayTests(unittest.TestCase):
    def test_both_conditions_and_running_best(self):
        self.assertIsNone(cal.first_target_rep([1.0, 0.7], 20))  # average still fast
        self.assertIsNone(cal.first_target_rep([1.0, 0.7, 0.82], 20))  # last rep recovered
        self.assertEqual(cal.first_target_rep([1.0, 0.75, 0.7, 2.0], 20), 3)
        self.assertIsNone(cal.first_target_rep([1.0, 0.75, 0.7, 2.0], 35))

    def test_compares_crossings_by_the_matching_video_rep(self):
        video = cal.parse_calibration(lines("""\
set,rep,fps,start_frame,end_frame,travel_cm,app_rep
1,1,240,0,96,40,
1,2,240,0,107,40,missed
1,3,240,0,148,40,2
1,4,240,0,148,40,3
"""))
        app = cal.AppSet(1, "2026-01-02", 135, 3, [1.0, 0.75, 0.65], "bench")
        (matched,), _ = cal.match(video, [app])
        self.assertIn("video rep 3, watch rep 3 (video rep 4) — 1 rep late", cal._target_result(matched, 20))

    def test_reports_crossing_on_extra_watch_rep(self):
        video = cal.parse_calibration(lines("""\
set,rep,fps,start_frame,end_frame,travel_cm,app_rep
1,1,240,0,96,40,
1,2,240,0,137,40,2
"""))
        app = cal.AppSet(1, "2026-01-02", 135, 3, [1.0, 0.7, 0.7], "bench")
        (matched,), _ = cal.match(video, [app])
        self.assertIn("video no crossing, watch rep 3 — watch crossed on an extra rep", cal._target_result(matched, 20))


class CommandLineTests(unittest.TestCase):
    def test_compare_end_to_end(self):
        with tempfile.TemporaryDirectory() as d:
            calib, export, out = (os.path.join(d, n) for n in ("c.csv", "e.csv", "o.csv"))
            with open(calib, "w") as f:
                f.write(CALIBRATION)
            with open(export, "w") as f:
                f.write(EXPORT)
            buf = io.StringIO()
            with contextlib.redirect_stdout(buf):
                code = cal.main(["compare", calib, export, "--date", "2026-01-02",
                                 "--threshold", "20", "--out", out])
            self.assertEqual(code, 0)
            text = buf.getvalue()
            self.assertIn("Bias (mean error)        +0.020 m/s", text)
            self.assertIn("Mean absolute error      0.030 m/s", text)
            self.assertIn("4 filmed, 4 watch, 4 matched, 0 missed, 0 extra", text)
            self.assertIn("video rep 3, watch rep 3 — same rep", text)
            self.assertIn("End-of-set velocity loss (fastest rep to last)", text)
            with open(out) as f:
                self.assertEqual(len(f.read().strip().splitlines()), 5)  # header + 4 reps

    def test_reference_command(self):
        with tempfile.TemporaryDirectory() as d:
            calib = os.path.join(d, "c.csv")
            with open(calib, "w") as f:
                f.write(CALIBRATION)
            buf = io.StringIO()
            with contextlib.redirect_stdout(buf):
                self.assertEqual(cal.main(["reference", calib]), 0)
            self.assertIn("1,1,0.4000,1.000,", buf.getvalue())


if __name__ == "__main__":
    unittest.main()
