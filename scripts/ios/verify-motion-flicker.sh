#!/usr/bin/env bash
# On-demand 15fps motion & anti-flicker verification gate for FolioZero iOS.
# Covers 4 high-frequency dynamic flows on a booted iOS Simulator:
#   1. swipe_and_pack           - Multi-page horizontal page flip & style-pack double-buffer swap
#   2. contact_sheet_pin        - Contact Sheet hero/closing pin double-buffer swap
#   3. mode_roundtrip           - Top-bar segmented mode round-trip (多页刊 <-> 画报 / 九宫格 / 长图)
#   4. inline_footnote_keyboard - Inline footnote editor focus + software keyboard geometry & anti-stretch check
#
# Records short H.264 clips via `simctl io recordVideo`, extracts 15fps frames with `ffmpeg`,
# stitches 15fps canvas & footer/topbar contact strips, and runs lightweight pixel-diff & geometry checks
# for full-frame blank/white flashes, footer horizontal ping-pong jitter, and inline input vertical stretch.

set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
APP_PROJECT="$ROOT_DIR/apps/ios/FolioZeroApp/FolioZeroApp.xcodeproj"
SCHEME="FolioZeroApp"
DERIVED_DATA="${TMPDIR:-/tmp}/foliozero-motion-dd"
OUT_DIR=""
UDID=""
NO_BUILD=0
THEME="light"
RECORD_SECONDS=7
FPS=15
CHECK_INPUT_IMAGE=""

usage() {
  cat <<'EOF'
Usage: scripts/ios/verify-motion-flicker.sh [options]
  --udid <UDID>             Target booted simulator UDID (auto-detects first Booted simulator if omitted)
  --out-dir <DIR>           Output directory for mp4 clips, 15fps strips, and JSON report (default: /tmp/foliozero-motion-<ts>)
  --theme <light|dark>      Simulator appearance for dynamic capture (default: light)
  --no-build                Skip xcodebuild and reuse already-installed Debug app on simulator
  --seconds <N>             Recording duration per scenario in seconds (default: 7)
  --check-input-image <PNG> Run standalone inline-input vertical-stretch check on a single screenshot and exit
  -h, --help                Show this help
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --udid) UDID="$2"; shift 2 ;;
    --out-dir) OUT_DIR="$2"; shift 2 ;;
    --theme) THEME="$2"; shift 2 ;;
    --no-build) NO_BUILD=1; shift ;;
    --seconds) RECORD_SECONDS="$2"; shift 2 ;;
    --check-input-image) CHECK_INPUT_IMAGE="$2"; shift 2 ;;
    -h|--help) usage; exit 0 ;;
    *) echo "Unknown option: $1" >&2; usage; exit 2 ;;
  esac
done

for cmd in xcrun ffmpeg python3; do
  if ! command -v "$cmd" >/dev/null 2>&1; then
    echo "Missing required tool: $cmd" >&2
    exit 1
  fi
done

if [[ -n "$CHECK_INPUT_IMAGE" ]]; then
  python3 - "$CHECK_INPUT_IMAGE" <<'PY'
import json, subprocess, sys

path = sys.argv[1]
cmd = [
    "ffmpeg", "-hide_banner", "-loglevel", "error",
    "-i", path, "-vf", "scale=360:-2", "-f", "rawvideo", "-pix_fmt", "rgb24", "-"
]
raw = subprocess.check_output(cmd)
w = 360
h = len(raw) // (w * 3)
def px(x, y):
    i = (y * w + x) * 3
    return (raw[i], raw[i+1], raw[i+2])

x0, x1 = int(w * 0.22), int(w * 0.64)
y0, y1 = int(h * 0.35), int(h * 0.96)
copper_rows = []
for y in range(y0, y1):
    hits = 0
    for x in range(x0, x1):
        r, g, b = px(x, y)
        if r > g and g > b and (r - b) >= 24 and (r - g) >= 8:
            hits += 1
    if hits / max(1, (x1 - x0)) >= 0.70:
        copper_rows.append(y)

lines = []
for y in copper_rows:
    if not lines or y > lines[-1][-1] + 2:
        lines.append([y])
    else:
        lines[-1].append(y)
centers = [sum(g) / len(g) for g in lines]
best_h = 0.0
for i in range(len(centers) - 1):
    gap = centers[i + 1] - centers[i]
    if gap >= 20:
        ya, yb = int(centers[i]) + 4, int(centers[i + 1]) - 4
        if yb <= ya:
            continue
        best_col_ratio = 0.0
        for x in range(int(w * 0.12), int(w * 0.22)):
            vhits = 0
            for yy in range(ya, yb):
                r, g, b = px(x, yy)
                if r > g and g > b and (r - b) >= 20:
                    vhits += 1
            best_col_ratio = max(best_col_ratio, vhits / max(1, (yb - ya)))
        if best_col_ratio >= 0.70 and gap > best_h:
            best_h = gap

ratio = round(best_h / h, 4) if h else 0.0
passed = (0.035 <= ratio <= 0.095)
print(json.dumps({
    "image": path,
    "detected_input_height_ratio": ratio,
    "approx_pt_874": round(ratio * 874.0, 1),
    "allowed_ratio_range": [0.035, 0.095],
    "passed": passed,
}, ensure_ascii=False, indent=2))
sys.exit(0 if passed else 1)
PY
  exit $?
fi

if [[ -z "$UDID" ]]; then
  UDID="$(xcrun simctl list devices booted | awk -F '[()]' '/Booted/ {print $2; exit}')"
fi
if [[ -z "$UDID" ]]; then
  echo "No booted iOS Simulator found. Boot one first or pass --udid <UDID>." >&2
  exit 1
fi

if [[ -z "$OUT_DIR" ]]; then
  OUT_DIR="${TMPDIR:-/tmp}/foliozero-motion-$(date +%Y%m%d-%H%M%S)"
fi
mkdir -p "$OUT_DIR"

echo "==> Target simulator: $UDID | theme=$THEME | out=$OUT_DIR"

if [[ "$NO_BUILD" -eq 0 ]]; then
  echo "==> Building Debug simulator app..."
  xcodebuild \
    -project "$APP_PROJECT" \
    -scheme "$SCHEME" \
    -configuration Debug \
    -destination "platform=iOS Simulator,id=$UDID" \
    -derivedDataPath "$DERIVED_DATA" \
    build >/dev/null
  APP_BUNDLE="$(find "$DERIVED_DATA/Build/Products/Debug-iphonesimulator" -maxdepth 1 -name '*.app' | head -n 1)"
  if [[ -z "$APP_BUNDLE" ]]; then
    echo "Failed to locate built .app bundle under $DERIVED_DATA" >&2
    exit 1
  fi
  BUNDLE_ID="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$APP_BUNDLE/Info.plist")"
  echo "==> Installing $BUNDLE_ID..."
  xcrun simctl install "$UDID" "$APP_BUNDLE"
else
  APP_BUNDLE="$(find "$DERIVED_DATA/Build/Products/Debug-iphonesimulator" -maxdepth 1 -name '*.app' 2>/dev/null | head -n 1 || true)"
  if [[ -n "$APP_BUNDLE" ]]; then
    BUNDLE_ID="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$APP_BUNDLE/Info.plist")"
  else
    BUNDLE_ID="$(awk -F '=' '/PRODUCT_BUNDLE_IDENTIFIER/ {gsub(/[ ;"]/, "", $2); print $2; exit}' "$APP_PROJECT/project.pbxproj")"
  fi
fi

if [[ -z "${BUNDLE_ID:-}" ]]; then
  echo "Unable to determine app bundle identifier." >&2
  exit 1
fi

xcrun simctl ui "$UDID" appearance "$THEME" >/dev/null 2>&1 || true

record_scenario() {
  local name="$1"
  local clip="$OUT_DIR/${name}.mp4"
  local frames_dir="$OUT_DIR/${name}_frames"
  mkdir -p "$frames_dir"

  echo "==> Running scenario: $name (${RECORD_SECONDS}s @ ${FPS}fps)"
  xcrun simctl terminate "$UDID" "$BUNDLE_ID" >/dev/null 2>&1 || true
  sleep 0.5
  xcrun simctl launch "$UDID" "$BUNDLE_ID" \
    "--folio-theme=${THEME}" \
    "--folio-motion-script=${name}" >/dev/null

  # Wait until cold-start deck rendering settles (canvas pixel variance rises above blank developing state)
  local ready=0
  local probe_png="$OUT_DIR/${name}_probe.png"
  for _ in $(seq 1 24); do
    sleep 0.4
    xcrun simctl io "$UDID" screenshot "$probe_png" >/dev/null 2>&1 || true
    if python3 - "$probe_png" <<'PY'
import subprocess, sys
raw = subprocess.check_output([
    "ffmpeg", "-hide_banner", "-loglevel", "error",
    "-i", sys.argv[1], "-vf", "crop=iw*0.76:ih*0.56:iw*0.12:ih*0.16,scale=120:-2",
    "-f", "rawvideo", "-pix_fmt", "rgb24", "-"
])
vals = [int(0.299 * raw[i] + 0.587 * raw[i+1] + 0.114 * raw[i+2]) for i in range(0, len(raw), 9)]
mean = sum(vals) / max(1, len(vals))
var = sum((v - mean) ** 2 for v in vals) / max(1, len(vals))
sys.exit(0 if var >= 120.0 else 1)
PY
    then
      ready=1
      break
    fi
  done
  rm -f "$probe_png"
  if [[ "$ready" -eq 0 ]]; then
    echo "Warning: cold-start probe timed out for $name; proceeding with recording." >&2
  fi

  xcrun simctl io "$UDID" recordVideo --codec=h264 --force "$clip" >/dev/null 2>&1 &
  local rec_pid=$!
  sleep "$RECORD_SECONDS"
  kill -INT "$rec_pid" >/dev/null 2>&1 || true
  wait "$rec_pid" >/dev/null 2>&1 || true

  ffmpeg -y -hide_banner -loglevel error \
    -i "$clip" \
    -vf "fps=${FPS},scale=420:-2" \
    "$frames_dir/frame_%04d.png"

  # Build 15fps full-canvas contact strip (8x10 = up to 80 frames) and cropped footer/topbar 15fps strip
  ffmpeg -y -hide_banner -loglevel error \
    -i "$frames_dir/frame_%04d.png" \
    -vf "tile=8x10:padding=4:margin=4:color=0x222222" \
    -frames:v 1 \
    "$OUT_DIR/${name}_canvas_15fps.png"

  if [[ "$name" == "contact_sheet_pin" ]]; then
    # Crop Contact Sheet top bar (`‹ 校样 | 印样 · N 页 | 试翻`) band: y=5%..14%
    ffmpeg -y -hide_banner -loglevel error \
      -i "$frames_dir/frame_%04d.png" \
      -vf "crop=iw:ih*0.09:0:ih*0.05,tile=4x18:padding=2:margin=2:color=0x333333" \
      -frames:v 1 \
      "$OUT_DIR/${name}_bar_15fps.png"
  elif [[ "$name" == "mode_roundtrip" ]]; then
    # Crop top segmented bar (`‹ 书架 | 画报｜多页刊｜九宫格 | ⋯`) band: y=5%..14%
    ffmpeg -y -hide_banner -loglevel error \
      -i "$frames_dir/frame_%04d.png" \
      -vf "crop=iw:ih*0.09:0:ih*0.05,tile=4x18:padding=2:margin=2:color=0x333333" \
      -frames:v 1 \
      "$OUT_DIR/${name}_bar_15fps.png"
  elif [[ "$name" == "inline_footnote_keyboard" ]]; then
    # Crop lower-half inline editor + keyboard docking band: y=44%..74%
    ffmpeg -y -hide_banner -loglevel error \
      -i "$frames_dir/frame_%04d.png" \
      -vf "crop=iw:ih*0.30:0:ih*0.44,tile=4x18:padding=2:margin=2:color=0x333333" \
      -frames:v 1 \
      "$OUT_DIR/${name}_bar_15fps.png"
  else
    # Crop stage footer (`素棉日刊 | ‹ 01/07 ⊞ 印样 › | 试翻`) band: y=76%..86%
    ffmpeg -y -hide_banner -loglevel error \
      -i "$frames_dir/frame_%04d.png" \
      -vf "crop=iw:ih*0.10:0:ih*0.76,tile=4x18:padding=2:margin=2:color=0x333333" \
      -frames:v 1 \
      "$OUT_DIR/${name}_bar_15fps.png"
  fi
}

SCENARIOS=(swipe_and_pack contact_sheet_pin mode_roundtrip inline_footnote_keyboard)
for sc in "${SCENARIOS[@]}"; do
  record_scenario "$sc"
done

xcrun simctl terminate "$UDID" "$BUNDLE_ID" >/dev/null 2>&1 || true

# Lightweight pixel-diff & flash/jitter analyzer (no external Python packages needed; uses ffmpeg raw RGB24 pipe)
python3 - "$OUT_DIR" "${SCENARIOS[@]}" <<'PY'
import json
import os
import subprocess
import sys

out_dir = sys.argv[1]
scenarios = sys.argv[2:]
report = {"scenarios": {}, "passed": True}

def load_rgb(path, crop=None):
    vf = f"crop={crop},scale=120:-2" if crop else "scale=120:-2"
    cmd = [
        "ffmpeg", "-hide_banner", "-loglevel", "error",
        "-i", path, "-vf", vf, "-f", "rawvideo", "-pix_fmt", "rgb24", "-"
    ]
    raw = subprocess.check_output(cmd)
    return raw

def detect_inline_input_height_ratio(path):
    cmd = [
        "ffmpeg", "-hide_banner", "-loglevel", "error",
        "-i", path, "-vf", "scale=360:-2", "-f", "rawvideo", "-pix_fmt", "rgb24", "-"
    ]
    raw = subprocess.check_output(cmd)
    w = 360
    h = len(raw) // (w * 3)
    if h <= 0:
        return 0.0
    def px(x, y):
        i = (y * w + x) * 3
        return (raw[i], raw[i+1], raw[i+2])
    x0, x1 = int(w * 0.22), int(w * 0.64)
    y0, y1 = int(h * 0.35), int(h * 0.96)
    copper_rows = []
    for y in range(y0, y1):
        hits = 0
        for x in range(x0, x1):
            r, g, b = px(x, y)
            if r > g and g > b and (r - b) >= 24 and (r - g) >= 8:
                hits += 1
        if hits / max(1, (x1 - x0)) >= 0.88:
            copper_rows.append(y)
    lines = []
    for y in copper_rows:
        if not lines or y > lines[-1][-1] + 2:
            lines.append([y])
        else:
            lines[-1].append(y)
    # Keep only thin stroked border lines (<= 5px thick), ignoring thick warm-toned photograph regions
    lines = [g for g in lines if len(g) <= 5]
    centers = [sum(g) / len(g) for g in lines]
    best_h = 0.0
    for i in range(len(centers) - 1):
        gap = centers[i + 1] - centers[i]
        if gap >= 20:
            ya, yb = int(centers[i]) + 4, int(centers[i + 1]) - 4
            if yb <= ya:
                continue
            best_col_ratio = 0.0
            for x in range(int(w * 0.12), int(w * 0.22)):
                vhits = 0
                for yy in range(ya, yb):
                    r, g, b = px(x, yy)
                    if r > g and g > b and (r - b) >= 20:
                        vhits += 1
                best_col_ratio = max(best_col_ratio, vhits / max(1, (yb - ya)))
            if best_col_ratio >= 0.70 and gap > best_h:
                best_h = gap
    return round(best_h / h, 4)

for name in scenarios:
    fdir = os.path.join(out_dir, f"{name}_frames")
    frames = sorted(
        os.path.join(fdir, f) for f in os.listdir(fdir) if f.endswith(".png")
    )
    if len(frames) < 5:
        report["scenarios"][name] = {"error": f"too few frames ({len(frames)})", "passed": False}
        report["passed"] = False
        continue

    # Analyze full-canvas luminance & variance (detect blank/uniform flash frame!)
    # AND frame-to-frame / net canvas & bar deltas (prevent static/frozen recording false greens!)
    uniform_blank_frames = []
    lumas = []
    prev_canvas = None
    first_canvas = None
    max_canvas_step_delta = 0.0
    max_canvas_vs_first_delta = 0.0
    significant_canvas_motion_frames = 0

    prev_bar = None
    first_bar = None
    bar_diffs = []
    max_bar_vs_first_delta = 0.0
    significant_bar_motion_frames = 0
    bar_crop = (
        "iw:ih*0.10:0:ih*0.76"
        if name == "swipe_and_pack"
        else ("iw:ih*0.30:0:ih*0.44" if name == "inline_footnote_keyboard" else "iw:ih*0.09:0:ih*0.05")
    )
    inline_input_ratios = []

    for idx, fp in enumerate(frames):
        # Center canvas crop (avoid top/bottom chrome): y=16%..72%, x=12%..88%
        canvas = load_rgb(fp, "iw*0.76:ih*0.56:iw*0.12:ih*0.16")
        n = len(canvas) // 3
        if n == 0:
            continue
        # Sample every 3rd pixel for speed
        vals = [int(0.299 * canvas[i] + 0.587 * canvas[i+1] + 0.114 * canvas[i+2]) for i in range(0, len(canvas), 9)]
        mean = sum(vals) / len(vals)
        var = sum((v - mean) ** 2 for v in vals) / len(vals)
        lumas.append(mean)
        # Uniform blank "编排中…" flash has very low canvas pixel variance (< 45.0)
        if var < 45.0:
            uniform_blank_frames.append({"frame": idx + 1, "mean_luma": round(mean, 1), "var": round(var, 1)})

        if first_canvas is None and idx >= 2:
            first_canvas = canvas
        elif first_canvas is not None and len(canvas) == len(first_canvas):
            net_c = sum(abs(a - b) for a, b in zip(canvas, first_canvas)) / len(canvas)
            if net_c > max_canvas_vs_first_delta:
                max_canvas_vs_first_delta = net_c

        if prev_canvas is not None and len(canvas) == len(prev_canvas):
            step_c = sum(abs(a - b) for a, b in zip(canvas, prev_canvas)) / len(canvas)
            if step_c > max_canvas_step_delta:
                max_canvas_step_delta = step_c
            if idx >= 2 and step_c > 2.0:
                significant_canvas_motion_frames += 1
        prev_canvas = canvas

        bar = load_rgb(fp, bar_crop)
        if first_bar is None and idx >= 2:
            first_bar = bar
        elif first_bar is not None and len(bar) == len(first_bar):
            net_b = sum(abs(a - b) for a, b in zip(bar, first_bar)) / len(bar)
            if net_b > max_bar_vs_first_delta:
                max_bar_vs_first_delta = net_b

        if prev_bar is not None and len(bar) == len(prev_bar):
            diff = sum(abs(a - b) for a, b in zip(bar, prev_bar)) / len(bar)
            bar_diffs.append((idx + 1, diff))
            if idx >= 2 and diff > 1.2:
                significant_bar_motion_frames += 1
        prev_bar = bar

        if name == "inline_footnote_keyboard" and (idx % 2 == 0):
            r = detect_inline_input_height_ratio(fp)
            if r > 0.0:
                inline_input_ratios.append({"frame": idx + 1, "height_ratio": r})

    # Detect high-frequency back-and-forth ping-pong flicker in footer/top bar:
    # >= 6 consecutive frames each changing noticeably (> 1.8 mean RGB delta) indicates jittering progress counter.
    jitter_runs = 0
    cur_run = 0
    max_jitter_run = 0
    for _, d in bar_diffs:
        if d > 1.8:
            cur_run += 1
            max_jitter_run = max(max_jitter_run, cur_run)
        else:
            if cur_run >= 6:
                jitter_runs += 1
            cur_run = 0
    if cur_run >= 6:
        jitter_runs += 1

    # Anti-false-green assertion: every scenario MUST capture genuine canvas or chrome navigation motion!
    significant_motion_frames = significant_canvas_motion_frames + significant_bar_motion_frames
    motion_detected = (
        significant_motion_frames >= 1
        and (max_canvas_vs_first_delta >= 4.0 or max_bar_vs_first_delta >= 1.5)
    )

    # Ignore first 2 frames in case recording started mid-cold-boot; any later uniform blank frame is a flash failure!
    post_boot_blanks = [b for b in uniform_blank_frames if b["frame"] > 2]
    inline_input_geometry_ok = True
    max_inline_input_ratio = 0.0
    inline_input_detected_samples = 0
    if name == "inline_footnote_keyboard":
        inline_input_detected_samples = len(inline_input_ratios)
        max_inline_input_ratio = max((x["height_ratio"] for x in inline_input_ratios), default=0.0)
        # Must actually detect the focused inline input (>= 3 sampled frames) AND never stretch past 9.5% screen height (~83pt)!
        inline_input_geometry_ok = (
            inline_input_detected_samples >= 3
            and 0.035 <= max_inline_input_ratio <= 0.095
        )
        # Keyboard docking animation spans ~6-8 frames naturally; only flag true bar ping-pong on non-keyboard scenarios
        jitter_runs = 0
    sc_pass = (len(post_boot_blanks) == 0) and (jitter_runs == 0) and motion_detected and inline_input_geometry_ok
    if not sc_pass:
        report["passed"] = False

    scenario_entry = {
        "frame_count": len(frames),
        "post_boot_blank_frames": post_boot_blanks,
        "max_bar_consecutive_change_frames": max_jitter_run,
        "bar_pingpong_jitter_runs": jitter_runs,
        "significant_motion_frames": significant_motion_frames,
        "max_canvas_step_delta": round(max_canvas_step_delta, 2),
        "max_canvas_vs_first_delta": round(max_canvas_vs_first_delta, 2),
        "max_bar_vs_first_delta": round(max_bar_vs_first_delta, 2),
        "motion_detected": motion_detected,
        "canvas_strip": os.path.join(out_dir, f"{name}_canvas_15fps.png"),
        "bar_strip": os.path.join(out_dir, f"{name}_bar_15fps.png"),
        "passed": sc_pass,
    }
    if name == "inline_footnote_keyboard":
        scenario_entry["inline_input_detected_samples"] = inline_input_detected_samples
        scenario_entry["max_inline_input_height_ratio"] = max_inline_input_ratio
        scenario_entry["inline_input_approx_pt_874"] = round(max_inline_input_ratio * 874.0, 1)
        scenario_entry["inline_input_geometry_ok"] = inline_input_geometry_ok
    report["scenarios"][name] = scenario_entry

report_path = os.path.join(out_dir, "motion-report.json")
with open(report_path, "w", encoding="utf-8") as fh:
    json.dump(report, fh, ensure_ascii=False, indent=2)

print(json.dumps(report, ensure_ascii=False, indent=2))
sys.exit(0 if report["passed"] else 1)
PY
