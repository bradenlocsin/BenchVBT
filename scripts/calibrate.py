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

Calibration CSV (one row per rep; see Docs/calibration-howto.md):
    set,rep,fps,start_frame,end_frame,travel_cm[,app_rep]
    - fps and travel_cm can be left blank after the first row of a set: they carry down.
    - app_rep (optional): the app's rep number for this rep, if the app counted differently
      (e.g. it missed rep 2, so your video rep 3 is the app's rep 2).
    - Blank lines and lines starting with # are ignored.
"""
from __future__ import annotations

import argparse
import csv
import math
import statistics
import sys
from dataclasses import dataclass
from typing import Iterable, Sequence

# Rules of thumb for "good enough for training". Literature has no single agreed cut-off;
# see Docs/calibration-howto.md for where these come from.
BIAS_GOOD = 0.05      # m/s, |mean error|
LOA_GOOD = 0.10       # m/s, half-width of the 95% limits of agreement (1.96 x SD)
SEE_GOOD = 0.10       # m/s, standard error of the estimate
VL_GOOD = 5.0         # percentage points, velocity-loss disagreement per set


# ── Reference (video) side ──────────────────────────────────────────────────────

@dataclass(frozen=True)
class VideoRep:
    set: int
    rep: int
    fps: float
    start_frame: float
    end_frame: float
    travel_cm: float
    app_rep: int | None = None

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
            s = int(row["set"]); r = int(row["rep"])
            fps, travel = _num(row.get("fps")), _num(row.get("travel_cm"))
            prev_fps, prev_travel = carry.get(s, (None, None))
            fps = fps if fps is not None else prev_fps
            travel = travel if travel is not None else prev_travel
            start, end = _num(row.get("start_frame")), _num(row.get("end_frame"))
            app_rep = _num(row.get("app_rep"))
        except (KeyError, ValueError) as e:
            raise ValueError(f"line {line_no}: {e}") from None
        if fps is None or travel is None or start is None or end is None:
            raise ValueError(f"line {line_no}: set {s} rep {r} needs fps, travel_cm, start_frame and end_frame")
        if fps <= 0 or travel <= 0:
            raise ValueError(f"line {line_no}: fps and travel_cm must be positive")
        if end <= start:
            raise ValueError(f"line {line_no}: end_frame must be after start_frame")
        carry[s] = (fps, travel)
        reps.append(VideoRep(s, r, fps, start, end, travel, int(app_rep) if app_rep is not None else None))
    return reps


# ── App side ────────────────────────────────────────────────────────────────────

@dataclass(frozen=True)
class AppSet:
    number: int          # 1 = first set that day
    date: str
    weight_lb: float
    reps: int
    rep_mcvs: list[float]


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
        if exercise is not None and (row.get("exercise") or "bench").strip() != exercise:
            continue
        mcvs = [float(x) for x in row["rep_mcvs"].split(";") if x.strip()]
        picked.append((row["date"], float(row["weight_lb"]), int(row["reps"]), mcvs))
    picked.sort(key=lambda p: p[0])  # ISO 8601 with the same offset sorts as text
    return [AppSet(i, d, w, n, m) for i, (d, w, n, m) in enumerate(picked, start=1)]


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


def match(video: Sequence[VideoRep], app_sets: Sequence[AppSet]) -> tuple[list[Pair], list[str]]:
    """Pairs each video rep with the app's rep of the same set and number."""
    by_number = {s.number: s for s in app_sets}
    pairs, warnings = [], []
    for v in video:
        app_set = by_number.get(v.set)
        if app_set is None:
            warnings.append(f"set {v.set}: the app has no set {v.set} that day ({len(app_sets)} found)")
            continue
        n = v.app_rep or v.rep
        if not 1 <= n <= len(app_set.rep_mcvs):
            warnings.append(f"set {v.set} rep {v.rep}: the app recorded only {len(app_set.rep_mcvs)} reps")
            continue
        pairs.append(Pair(v.set, v.rep, n, v.mcv, app_set.rep_mcvs[n - 1], v.mcv_uncertainty()))
    for s in {v.set for v in video}:
        filmed = sum(1 for v in video if v.set == s)
        if s in by_number and filmed != len(by_number[s].rep_mcvs):
            warnings.append(f"set {s}: you filmed {filmed} reps, the app counted "
                            f"{len(by_number[s].rep_mcvs)}; check the rep numbers line up")
    return pairs, warnings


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
    try:
        r = statistics.correlation(app, ref)
    except statistics.StatisticsError:
        r = float("nan")
    b, a = _slope(app, ref)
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
    best = max(mcvs)
    return 100.0 * (best - mcvs[-1]) / best


def velocity_loss_by_set(pairs: Sequence[Pair]) -> list[tuple[int, float, float]]:
    """(set, reference VL %, app VL %) for sets with ≥ 2 matched reps."""
    out = []
    for s in sorted({p.set for p in pairs}):
        ps = sorted((p for p in pairs if p.set == s), key=lambda p: p.rep)
        if len(ps) >= 2:
            out.append((s, velocity_loss([p.reference for p in ps]), velocity_loss([p.app for p in ps])))
    return out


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


def _cmd_compare(args: argparse.Namespace) -> int:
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
    pairs, warnings = match(video, app_sets)
    for w in warnings:
        print(f"! {w}")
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
    vl = velocity_loss_by_set(pairs)
    if vl:
        print("Velocity loss per set (what the target buzz uses)")
        for s, ref, app in vl:
            mark = "✓" if abs(app - ref) <= VL_GOOD else "✗"
            print(f"  {mark} set {s}: video {ref:.1f}%  app {app:.1f}%  diff {app - ref:+.1f} pts")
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
    cmp_.set_defaults(func=_cmd_compare)
    args = parser.parse_args(argv)
    try:
        return args.func(args)
    except ValueError as e:
        print(f"error: {e}", file=sys.stderr)
        return 2


if __name__ == "__main__":
    sys.exit(main())
