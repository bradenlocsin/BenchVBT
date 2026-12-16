#!/usr/bin/env python3
"""Check BenchVBT's bar speed against slo-mo video. Standard library only.

Video gives a reference mean concentric velocity (MCV) for each rep:

    MCV = bar travel / concentric time
        = (travel_cm / 100) / ((end_frame - start_frame) / fps)

Then it's compared with the app's per-rep MCVs from Settings > Export CSV.

Usage
    # 1. Reference speeds only (no app data needed):
    python3 scripts/calibrate.py reference calibration.csv

    # 2. Compare with the app's export. --date picks that day's sets; set 1 is the
    #    first set the watch recorded that day (manual entries are skipped).
    python3 scripts/calibrate.py compare calibration.csv BenchVBT-sets-2026-12-01.csv --date 2026-12-01

    # Optional: write the matched pairs to a CSV for your own charts.
    python3 scripts/calibrate.py compare ... --out pairs.csv

    # Optional: only count one lift's sets that day (bench, squat, ohp, deadlift, pulldown,
    # row, tbar-row, curl). Exports from before the exercise column count as bench.
    python3 scripts/calibrate.py compare ... --exercise bench

    # Optional: replay TARGET HIT at the threshold used when filming bench or squat.
    python3 scripts/calibrate.py compare ... --threshold 20

Calibration CSV (one row per rep; see Docs/calibration-howto.md):
    set,rep,fps,start_frame,end_frame,travel_cm[,app_rep]
    - fps and travel_cm can be left blank after the first row of a set: they carry down.
    - app_rep (optional): blank for the same rep number, "missed" if the watch skipped it,
      or the corresponding app rep number. Confirm the alignment if the counts differ.
    - Blank lines and lines starting with # are ignored.
"""
from __future__ import annotations

import argparse
import csv
import math
import statistics
import sys
from dataclasses import dataclass
from itertools import groupby
from typing import Iterable, Literal, Sequence

# Rules of thumb for "good enough for training". Literature has no single agreed cut-off;
# see Docs/calibration-howto.md for where these come from.
BIAS_GOOD = 0.05      # m/s, |mean error|
LOA_GOOD = 0.10       # m/s, half-width of the 95% limits of agreement (1.96 x SD)
SEE_GOOD = 0.10       # m/s, standard error of the estimate
VL_GOOD = 5.0         # percentage points, velocity-loss disagreement per set
TARGET_BUZZ_LIFTS = {"bench", "squat"}  # Exercise.hasVelocityTargetBuzz in VBTCore


# ── Reference (video) side ──────────────────────────────────────────────────────

@dataclass(frozen=True)
class VideoRep:
    set: int
    rep: int
    fps: float
    start_frame: float
    end_frame: float
    travel_cm: float
    app_rep: int | Literal["missed"] | None = None

    @property
    def duration_s(self) -> float:
        return (self.end_frame - self.start_frame) / self.fps

    @property
    def mcv(self) -> float:
        """Reference mean concentric velocity, m/s."""
        return (self.travel_cm / 100.0) / self.duration_s

    def mcv_uncertainty(self, frame_err: float = 1.0, travel_err_cm: float = 0.5) -> float:
        """Rough worst-case error of the reference itself, m/s.

        Picking each frame can be off by `frame_err` frames (so the duration by up to 2x that),
        and the tape by `travel_err_cm`. Relative errors add for a quotient.
        """
        rel = (2 * frame_err / self.fps) / self.duration_s + travel_err_cm / self.travel_cm
        return self.mcv * rel


def _num(value: str | None) -> float | None:
    value = (value or "").strip()
    return float(value) if value else None


def parse_calibration(lines: Iterable[str]) -> list[VideoRep]:
    """Reads the calibration CSV. fps and travel_cm carry down within a set."""
    rows = [l for l in lines if l.strip() and not l.lstrip().startswith("#")]
    reader = csv.DictReader(rows)
    need = {"set", "rep", "fps", "start_frame", "end_frame", "travel_cm"}
    missing = need - {(f or "").strip() for f in (reader.fieldnames or [])}
    if missing:
        raise ValueError(f"calibration CSV is missing columns: {', '.join(sorted(missing))}")

    reps: list[VideoRep] = []
    carry: dict[int, tuple[float | None, float | None]] = {}
    for line_no, raw in enumerate(reader, start=2):
        row = {(k or "").strip(): v for k, v in raw.items()}
        try:
            s, r = int(row["set"]), int(row["rep"])
            if min(s, r) < 1:
                raise ValueError("set and rep must be positive integers")
            fps, travel = _num(row.get("fps")), _num(row.get("travel_cm"))
            prev_fps, prev_travel = carry.get(s, (None, None))
            fps = fps if fps is not None else prev_fps
            travel = travel if travel is not None else prev_travel
            start, end = _num(row.get("start_frame")), _num(row.get("end_frame"))
            mapping = (row.get("app_rep") or "").strip().lower()
            app_rep: int | Literal["missed"] | None = None
            if mapping == "missed":
                app_rep = "missed"
            elif mapping:
                if not mapping.isdecimal() or int(mapping) < 1:
                    raise ValueError('app_rep must be blank, a positive integer, or "missed"')
                app_rep = int(mapping)
        except (KeyError, ValueError) as e:
            raise ValueError(f"line {line_no}: {e}") from None
        if fps is None or travel is None or start is None or end is None:
            raise ValueError(f"line {line_no}: set {s} rep {r} needs fps, travel_cm, start_frame and end_frame")
        if fps <= 0 or travel <= 0:
            raise ValueError(f"line {line_no}: fps and travel_cm must be positive")
        if end <= start:
            raise ValueError(f"line {line_no}: end_frame must be after start_frame")
        carry[s] = (fps, travel)
        reps.append(VideoRep(s, r, fps, start, end, travel, app_rep))
    return reps


# ── App side ────────────────────────────────────────────────────────────────────

@dataclass(frozen=True)
class AppSet:
    number: int          # 1 = first set that day
    date: str
    weight_lb: float
    reps: int
    rep_mcvs: list[float]
    exercise: str


def parse_export(lines: Iterable[str], day: str, exercise: str | None = None) -> list[AppSet]:
    """That day's sets from the app's CSV export, oldest first, numbered from 1.

    Columns are read by name, so older exports (no `exercise` column) still work; their
    sets count as bench. With `exercise`, only that lift's sets are kept.
    """
    reader = csv.DictReader(lines)
    picked = []
    for row in reader:
        if not row["date"].startswith(day) or row.get("manual", "false").strip() == "true":
            continue
        lift = (row.get("exercise") or "bench").strip()
        if exercise is not None and lift != exercise:
            continue
        mcvs = [float(x) for x in row["rep_mcvs"].split(";") if x.strip()]
        picked.append((row["date"], float(row["weight_lb"]), int(row["reps"]), mcvs, lift))
    picked.sort(key=lambda p: p[0])  # ISO 8601 with the same offset sorts as text
    return [AppSet(i, *row) for i, row in enumerate(picked, start=1)]


# ── Matching and statistics ─────────────────────────────────────────────────────

@dataclass(frozen=True)
class Pair:
    set: int
    rep: int
    app_rep: int
    reference: float
    app: float
    reference_uncertainty: float

    @property
    def error(self) -> float:
        return self.app - self.reference

    @property
    def pct_error(self) -> float:
        return 100.0 * self.error / self.reference


@dataclass(frozen=True)
class SetMatch:
    app: AppSet
    video_reps: list[VideoRep]
    pairs: list[Pair]


def match(video: Sequence[VideoRep], app_sets: Sequence[AppSet]) -> tuple[list[SetMatch], list[str]]:
    """Match reps in order, using each video and watch rep at most once."""
    by_number = {s.number: s for s in app_sets}
    sets, warnings = [], []
    ordered = sorted(video, key=lambda v: (v.set, v.rep))
    for number, group in groupby(ordered, key=lambda v: v.set):
        video_reps = list(group)
        if len({v.rep for v in video_reps}) != len(video_reps):
            raise ValueError(f"set {number}: duplicate video rep number")
        app_set = by_number.get(number)
        if app_set is None:
            warnings.append(f"set {number}: the app has no set {number} that day ({len(app_sets)} found)")
            continue
        app_count = len(app_set.rep_mcvs)
        if len(video_reps) != app_count and not any(v.app_rep is not None for v in video_reps):
            raise ValueError(f"set {number}: video has {len(video_reps)} reps and the watch has {app_count}. "
                             "Mark missed reps or confirm the mapping in app_rep before comparing.")
        pairs = []
        for v in video_reps:
            if v.app_rep == "missed":
                continue
            n = v.rep if v.app_rep is None else v.app_rep
            if not 1 <= n <= app_count:
                raise ValueError(f"set {number} video rep {v.rep}: watch rep {n} is outside 1–{app_count}")
            if pairs and n <= pairs[-1].app_rep:
                raise ValueError(f"set {number} video rep {v.rep}: duplicate or out-of-order watch rep {n}")
            pairs.append(Pair(number, v.rep, n, v.mcv, app_set.rep_mcvs[n - 1], v.mcv_uncertainty()))
        sets.append(SetMatch(app_set, video_reps, pairs))
    return sets, warnings


@dataclass(frozen=True)
class Agreement:
    n: int
    bias: float            # mean(app - reference), m/s
    sd: float              # SD of the differences, m/s
    loa_low: float         # bias - 1.96 SD
    loa_high: float        # bias + 1.96 SD
    mae: float             # mean |app - reference|, m/s
    mean_pct_error: float  # mean signed % error
    mape: float            # mean absolute % error
    r: float               # Pearson correlation
    see: float             # SE of estimate predicting reference from app, m/s
    proportional_slope: float  # slope of (app - ref) vs mean of the two; ~0 = no proportional bias
    mean_ratio: float      # mean app / reference


def _slope(xs: Sequence[float], ys: Sequence[float]) -> tuple[float, float]:
    mx, my = statistics.fmean(xs), statistics.fmean(ys)
    sxx = sum((x - mx) ** 2 for x in xs)
    if sxx == 0:
        return 0.0, my
    b = sum((x - mx) * (y - my) for x, y in zip(xs, ys)) / sxx
    return b, my - b * mx


def agreement(pairs: Sequence[Pair]) -> Agreement:
    if len(pairs) < 3:
        raise ValueError("need at least 3 matched reps")
    ref = [p.reference for p in pairs]
    app = [p.app for p in pairs]
    diff = [p.error for p in pairs]
    bias = statistics.fmean(diff)
    sd = statistics.stdev(diff)
    b, a = _slope(app, ref)
    # Pearson r is the fitted slope in standard deviation units.
    app_sd, ref_sd = statistics.stdev(app), statistics.stdev(ref)
    r = max(-1.0, min(1.0, b * app_sd / ref_sd)) if app_sd and ref_sd else math.nan
    resid = [y - (a + b * x) for x, y in zip(app, ref)]
    see = math.sqrt(sum(e * e for e in resid) / (len(pairs) - 2))
    prop, _ = _slope([(x + y) / 2 for x, y in zip(app, ref)], diff)
    return Agreement(
        n=len(pairs), bias=bias, sd=sd,
        loa_low=bias - 1.96 * sd, loa_high=bias + 1.96 * sd,
        mae=statistics.fmean(abs(d) for d in diff),
        mean_pct_error=statistics.fmean(p.pct_error for p in pairs),
        mape=statistics.fmean(abs(p.pct_error) for p in pairs),
        r=r, see=see, proportional_slope=prop,
        mean_ratio=statistics.fmean(x / y for x, y in zip(app, ref)),
    )


def velocity_loss(mcvs: Sequence[float]) -> float:
    """Same definition as the app: drop from the fastest rep to the last, in %."""
    return velocity_drop(max(mcvs), mcvs[-1])


def velocity_drop(best: float, current: float) -> float:
    return max(0, (best - current) / best * 100) if best > 0 else 0


def first_target_rep(mcvs: Sequence[float], threshold: float) -> int | None:
    """First rep that crosses the live rule in VBTCore's SetVelocityTracker, numbered from 1."""
    best = 0.0
    for i, current in enumerate(mcvs):
        best = max(best, current)
        if i > 0 and velocity_drop(best, current) >= threshold:
            if velocity_drop(best, (current + mcvs[i - 1]) / 2) >= threshold:
                return i + 1
    return None


def verdict(a: Agreement) -> list[str]:
    half_loa = 1.96 * a.sd
    lines = [
        f"{'✓' if abs(a.bias) <= BIAS_GOOD else '✗'} bias {a.bias:+.3f} m/s (target |bias| ≤ {BIAS_GOOD})",
        f"{'✓' if half_loa <= LOA_GOOD else '✗'} limits of agreement ±{half_loa:.3f} m/s (target ≤ ±{LOA_GOOD})",
        f"{'✓' if a.see <= SEE_GOOD else '✗'} SEE {a.see:.3f} m/s (target ≤ {SEE_GOOD})",
    ]
    if abs(a.bias) > BIAS_GOOD and half_loa <= LOA_GOOD:
        lines.append("  Consistent offset with tight scatter: a fixed correction would fix most of it.")
    if abs(a.proportional_slope) > 0.1:
        lines.append(f"  Proportional bias (slope {a.proportional_slope:+.2f}): the error grows with speed. "
                     "Check fast vs slow reps separately.")
    if a.n < 30:
        lines.append(f"  Only {a.n} reps: treat these numbers as rough (aim for 30+).")
    return lines


# ── Output ──────────────────────────────────────────────────────────────────────

def _cmd_reference(args: argparse.Namespace) -> int:
    with open(args.calibration, newline="") as f:
        video = parse_calibration(f)
    print("set,rep,duration_s,reference_mcv_mps,reference_uncertainty_mps")
    for v in video:
        print(f"{v.set},{v.rep},{v.duration_s:.4f},{v.mcv:.3f},{v.mcv_uncertainty():.3f}")
    return 0


def _target_result(matched: SetMatch, threshold: float) -> str:
    video_index = first_target_rep([v.mcv for v in matched.video_reps], threshold)
    watch_rep = first_target_rep(matched.app.rep_mcvs, threshold)
    video_rep = matched.video_reps[video_index - 1].rep if video_index is not None else None
    watch_video_rep = next((p.rep for p in matched.pairs if p.app_rep == watch_rep), None)
    video = f"rep {video_rep}" if video_rep is not None else "no crossing"
    watch = f"rep {watch_rep}" if watch_rep is not None else "no crossing"

    if watch_rep is not None and watch_video_rep is None:
        outcome = "watch crossed on an extra rep"
    elif video_rep is None:
        outcome = "neither crossed" if watch_rep is None else "watch only"
    elif watch_video_rep is None:
        outcome = "video only"
    else:
        delta = watch_video_rep - video_rep
        if delta == 0:
            outcome = "same rep"
        else:
            direction = "early" if delta < 0 else "late"
            unit = "rep" if abs(delta) == 1 else "reps"
            outcome = f"{abs(delta)} {unit} {direction}"
    if watch_video_rep is not None and watch_video_rep != watch_rep:
        watch += f" (video rep {watch_video_rep})"
    return f"  set {matched.app.number}: video {video}, watch {watch} — {outcome}"


def _cmd_compare(args: argparse.Namespace) -> int:
    if args.threshold is not None and not 15 <= args.threshold <= 40:
        raise ValueError("--threshold must be between 15 and 40 percent")
    with open(args.calibration, newline="") as f:
        video = parse_calibration(f)
    with open(args.export, newline="") as f:
        app_sets = parse_export(f, args.date, args.exercise)
    if not app_sets:
        lift = f" {args.exercise}" if args.exercise else ""
        print(f"No app{lift} sets on {args.date} in {args.export}.", file=sys.stderr)
        return 1

    print(f"App sets on {args.date}:")
    for s in app_sets:
        print(f"  set {s.number}: {s.date[11:16]}  {s.weight_lb:g} lb  {len(s.rep_mcvs)} reps")
    sets, warnings = match(video, app_sets)
    pairs = [p for s in sets for p in s.pairs]
    for w in warnings:
        print(f"! {w}")
    print("\nRep counts")
    for matched in sets:
        filmed = len(matched.video_reps)
        recorded = len(matched.app.rep_mcvs)
        paired = len(matched.pairs)
        print(f"  set {matched.app.number}: {filmed} filmed, {recorded} watch, {paired} matched, "
              f"{filmed - paired} missed, {recorded - paired} extra")

    if args.threshold is not None:
        print(f"\nTARGET HIT replay at {args.threshold:g}% (bench and squat)")
        eligible = [s for s in sets if s.app.exercise in TARGET_BUZZ_LIFTS]
        for matched in eligible:
            print(_target_result(matched, args.threshold))
        if not eligible:
            print("  No matched bench or squat sets to replay.")

    print()
    print(f"{'set':>3} {'rep':>3} {'video':>7} {'±':>6} {'app':>7} {'error':>7} {'%':>6}")
    for p in pairs:
        print(f"{p.set:>3} {p.rep:>3} {p.reference:7.3f} {p.reference_uncertainty:6.3f} "
              f"{p.app:7.3f} {p.error:+7.3f} {p.pct_error:+6.1f}")

    if len(pairs) < 3:
        print("\nNeed at least 3 matched reps for a summary.", file=sys.stderr)
        return 1
    a = agreement(pairs)
    print(f"""
Summary ({a.n} reps, app minus video)
  Bias (mean error)        {a.bias:+.3f} m/s   ({a.mean_pct_error:+.1f}% on average)
  Mean absolute error      {a.mae:.3f} m/s   ({a.mape:.1f}% on average)
  Bland-Altman 95% limits  {a.loa_low:+.3f} to {a.loa_high:+.3f} m/s  (bias ± 1.96 × SD {a.sd:.3f})
  Correlation r            {a.r:.3f}
  SEE                      {a.see:.3f} m/s
  App / video ratio        {a.mean_ratio:.3f}
  Proportional bias slope  {a.proportional_slope:+.3f}
""")
    loss_sets = [s for s in sets if len(s.video_reps) >= 2 and len(s.app.rep_mcvs) >= 2]
    if loss_sets:
        print("End-of-set velocity loss (fastest rep to last)")
        for s in loss_sets:
            ref = velocity_loss([v.mcv for v in s.video_reps])
            app = velocity_loss(s.app.rep_mcvs)
            mark = "✓" if abs(app - ref) <= VL_GOOD else "✗"
            print(f"  {mark} set {s.app.number}: video {ref:.1f}%  app {app:.1f}%  diff {app - ref:+.1f} pts")
        print()
    print("Rule-of-thumb check (see Docs/calibration-howto.md):")
    for line in verdict(a):
        print(f"  {line}")

    if args.out:
        with open(args.out, "w", newline="") as f:
            w = csv.writer(f)
            w.writerow(["set", "rep", "app_rep", "reference_mcv", "reference_uncertainty", "app_mcv", "error", "pct_error"])
            for p in pairs:
                w.writerow([p.set, p.rep, p.app_rep, f"{p.reference:.4f}", f"{p.reference_uncertainty:.4f}",
                            f"{p.app:.4f}", f"{p.error:.4f}", f"{p.pct_error:.2f}"])
        print(f"\nWrote {len(pairs)} pairs to {args.out}")
    return 0


def main(argv: Sequence[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = parser.add_subparsers(dest="command", required=True)
    ref = sub.add_parser("reference", help="reference MCV per rep from the calibration CSV")
    ref.add_argument("calibration")
    ref.set_defaults(func=_cmd_reference)
    cmp_ = sub.add_parser("compare", help="compare against the app's CSV export")
    cmp_.add_argument("calibration")
    cmp_.add_argument("export")
    cmp_.add_argument("--date", required=True, help="day of the filmed sets, YYYY-MM-DD")
    cmp_.add_argument("--out", help="write matched pairs to this CSV")
    cmp_.add_argument("--exercise", help="only that lift's sets (e.g. bench, squat, ohp)")
    cmp_.add_argument("--threshold", type=float, help="replay TARGET HIT at this percentage (15–40)")
    cmp_.set_defaults(func=_cmd_compare)
    args = parser.parse_args(argv)
    try:
        return args.func(args)
    except ValueError as e:
        print(f"error: {e}", file=sys.stderr)
        return 2


if __name__ == "__main__":
    sys.exit(main())
