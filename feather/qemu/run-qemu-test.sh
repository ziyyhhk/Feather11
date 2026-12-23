#!/usr/bin/env bash
# =============================================================================
# Feather11 QEMU test - Linux (Ubuntu runners, cloud VMs, local Linux)
#
# Boots a Feather11 (or any Windows 11) ISO in QEMU with an IDE disk and
# IDE CD-ROM, an e1000 NIC and std VGA. The QEMU monitor is exposed on a Unix
# socket; every ScreenshotIntervalSeconds the script issues `screendump`,
# converts the PPM to PNG and records the timestamp in qemu-run.json.
#
# Hardware acceleration: KVM is used when /dev/kvm is usable, otherwise TCG
# software emulation. The chosen accelerator and the reason are recorded.
#
# Honesty rules: a screendump only proves that the guest display rendered
# something. It is never counted as a boot, an install or a desktop.
#
# Companion script: run-qemu-test.ps1 (Windows). Docs: feather/qemu/README.md.
# =============================================================================
set -u -o pipefail

SCRIPT_NAME="run-qemu-test.sh"
SCRIPT_VERSION="0.1.0"
SCHEMA_VERSION=1

# --- Defaults (must match run-qemu-test.ps1) --------------------------------
ISO_PATH=""
RAM_MB=4096
CPUS=4
DISK_GB=64
TIMEOUT_MINUTES=120
MODE="boot"
OUTPUT_DIR=""
SCREENSHOT_INTERVAL=120
ACCEL_REQUESTED="auto"

INITIAL_SCREENSHOT_DELAY_SECONDS=15
NONBLANK_THRESHOLD="0.001"

# --- State ------------------------------------------------------------------
RUN_ID=""
OUTPUT_DIR_ABS=""
STARTED_AT=""
FINISHED_AT=""
START_EPOCH=0
FINISHED_EPOCH=0
DURATION_SECONDS=0

ISO_ABS=""
ISO_NAME=""
ISO_SIZE=0
ISO_SHA256=""

QEMU_BIN=""
QEMU_IMG=""
QEMU_VERSION=""
QEMU_ARGS=()

ACCEL_HELP=""
KVM_DEVICE_PRESENT=false
CHOSEN_ACCEL=""
ACCEL_REASON=""
PROBE_ERROR=""
CPU_MODEL=""

FIRMWARE_TYPE="seabios"
OVMF_CODE=""
OVMF_VARS=""
OVMF_SINGLE=""
VARS_COPY=""
FIRMWARE_NOTE=""

DISK_PATH=""
DISK_CREATED=false

MONITOR_SOCK=""
MONITOR_READY=false

QEMU_PID=""
QEMU_STARTED=false
QEMU_STOPPED=false
QEMU_EXIT_CODE=""
QEMU_EXIT_CODE_RECORDED=false

TIMED_OUT=false
SHOT_INDEX=0
SHOT_COUNT=0
NONBLANK_SHOTS=0

PYTHON_BIN=""
CONVERTER=""

FAILED=0
FIRST_ERROR=""

L1_STATUS="NOT TESTED"; L1_EVIDENCE=""
L2_STATUS="NOT TESTED"; L2_EVIDENCE=""
L3_STATUS="NOT TESTED"; L3_EVIDENCE=""
L4_STATUS="NOT TESTED"; L4_EVIDENCE=""
L5_STATUS="NOT TESTED"; L5_EVIDENCE=""

CLEANUP_DISK_DELETED=false
CLEANUP_VARS_DELETED=false
CLEANUP_MONITOR_REMOVED=false
CLEANUP_ERRORS=()

SHOT_JSON=()
OBS_JSON=()
ERROR_JSON=()

# --- Small helpers ----------------------------------------------------------

usage() {
  cat <<'EOF'
Feather11 QEMU test (Linux)

Usage: run-qemu-test.sh --iso <file.iso> [options]

Options:
  --iso <path>                     Windows 11 / Feather11 ISO to boot (required)
  --ram-mb <n>                     Guest RAM in MB (default: 4096)
  --cpus <n>                       Guest vCPUs (default: 4; TCG does not give 4 real cores)
  --disk-gb <n>                    Sparse qcow2 disk size in GB (default: 64)
  --timeout-minutes <n>            Wall-clock limit for the whole run (default: 120)
  --mode boot|install              Test intent (default: boot)
  --output-dir <dir>               Evidence directory (default: ./qemu-out/<run-id>)
  --screenshot-interval-seconds <n> Seconds between screendumps (default: 120)
  --accel auto|tcg|kvm             Accelerator preference (default: auto)
  -h, --help                       Show this help

Examples:
  ./run-qemu-test.sh --iso /isos/Feather11.iso
  ./run-qemu-test.sh --iso /isos/Feather11.iso --accel tcg --timeout-minutes 60 \
      --output-dir /tmp/qemu-evidence --mode install

Writes <output-dir>/qemu-run.json plus shot-*.png screenshots and QEMU logs.
Exits non-zero on a harness failure; documented BLOCKED / NOT TESTED levels do
not fail the run.
EOF
}

die() {
  printf 'ERROR: %s\n' "$*" >&2
  exit 2
}

utc_now() { date -u +%Y-%m-%dT%H:%M:%SZ; }

json_str() {
  local s="$1"
  s=${s//\\/\\\\}
  s=${s//\"/\\\"}
  s=${s//$'\n'/\\n}
  s=${s//$'\r'/}
  s=${s//$'\t'/\\t}
  printf '"%s"' "$s"
}

json_str_or_null() {
  if [[ -n "${1:-}" ]]; then json_str "$1"; else printf 'null'; fi
}

json_bool() {
  if [[ "${1:-false}" == "true" ]]; then printf 'true'; else printf 'false'; fi
}

json_number_or_null() {
  if [[ "${1:-}" =~ ^-?[0-9]+$ ]]; then printf '%s' "$1"; else printf 'null'; fi
}

add_observation() {
  local event="$1" detail="${2:-}" ts
  ts=$(utc_now)
  OBS_JSON+=("$(printf '{ "timestamp": %s, "event": %s, "detail": %s }' \
    "$(json_str "$ts")" "$(json_str "$event")" "$(json_str "$detail")")")
  printf '[%s] %s: %s\n' "$ts" "$event" "$detail"
}

add_error() {
  local message="$1" ts
  ts=$(utc_now)
  ERROR_JSON+=("$(json_str "$message")")
  [[ -n "$FIRST_ERROR" ]] || FIRST_ERROR="$message"
  FAILED=1
  printf '[%s] ERROR: %s\n' "$ts" "$message" >&2
}

add_cleanup_error() {
  CLEANUP_ERRORS+=("$1")
  add_error "cleanup: $1"
}

require_uint() { # name value min max
  local name="$1" value="$2" min="$3" max="$4"
  [[ "$value" =~ ^[0-9]+$ ]] || die "$name must be an integer, got '$value'."
  (( value >= min && value <= max )) || die "$name must be between $min and $max, got $value."
}

# --- Argument parsing -------------------------------------------------------

while [[ $# -gt 0 ]]; do
  case "$1" in
    --iso) ISO_PATH="${2:-}"; shift 2 ;;
    --iso=*) ISO_PATH="${1#*=}"; shift ;;
    --ram-mb) RAM_MB="${2:-}"; shift 2 ;;
    --ram-mb=*) RAM_MB="${1#*=}"; shift ;;
    --cpus) CPUS="${2:-}"; shift 2 ;;
    --cpus=*) CPUS="${1#*=}"; shift ;;
    --disk-gb) DISK_GB="${2:-}"; shift 2 ;;
    --disk-gb=*) DISK_GB="${1#*=}"; shift ;;
    --timeout-minutes) TIMEOUT_MINUTES="${2:-}"; shift 2 ;;
    --timeout-minutes=*) TIMEOUT_MINUTES="${1#*=}"; shift ;;
    --mode) MODE="${2:-}"; shift 2 ;;
    --mode=*) MODE="${1#*=}"; shift ;;
    --output-dir) OUTPUT_DIR="${2:-}"; shift 2 ;;
    --output-dir=*) OUTPUT_DIR="${1#*=}"; shift ;;
    --screenshot-interval-seconds) SCREENSHOT_INTERVAL="${2:-}"; shift 2 ;;
    --screenshot-interval-seconds=*) SCREENSHOT_INTERVAL="${1#*=}"; shift ;;
    --accel) ACCEL_REQUESTED="${2:-}"; shift 2 ;;
    --accel=*) ACCEL_REQUESTED="${1#*=}"; shift ;;
    -h|--help) usage; exit 0 ;;
    *) die "Unknown argument '$1'. Use --help for the option list." ;;
  esac
done

[[ -n "$ISO_PATH" ]] || die "--iso is required (path to a Windows 11 / Feather11 ISO)."
[[ -f "$ISO_PATH" ]] || die "ISO not found: '$ISO_PATH'."
case "${ISO_PATH,,}" in
  *.iso) ;;
  *) die "--iso must point to an .iso file, got '$ISO_PATH'." ;;
esac
[[ "$MODE" == "boot" || "$MODE" == "install" ]] || die "--mode must be 'boot' or 'install', got '$MODE'."
[[ "$ACCEL_REQUESTED" == "auto" || "$ACCEL_REQUESTED" == "tcg" || "$ACCEL_REQUESTED" == "kvm" ]] \
  || die "--accel must be auto, tcg or kvm, got '$ACCEL_REQUESTED'."
require_uint "--ram-mb" "$RAM_MB" 512 65536
require_uint "--cpus" "$CPUS" 1 32
require_uint "--disk-gb" "$DISK_GB" 8 2048
require_uint "--timeout-minutes" "$TIMEOUT_MINUTES" 1 1440
require_uint "--screenshot-interval-seconds" "$SCREENSHOT_INTERVAL" 5 3600
case "$ISO_PATH" in
  *$'\n'*) die "The ISO path must not contain newlines." ;;
esac

CPU_NOTE=""
HARDWARE_CHECK_NOTE="No TPM and no Secure Boot are attached. A stock Windows 11 ISO will stop at 'This PC can't run Windows 11'; Feather11/Tiny11 images carry the hardware-check bypass. This script does not modify the ISO."

# --- Monitor (Unix socket -> QEMU HMP) ---------------------------------------

monitor_cmd() {
  local cmd="$1"
  if [[ -n "$PYTHON_BIN" ]]; then
    "$PYTHON_BIN" - "$MONITOR_SOCK" "$cmd" <<'PY'
import socket, sys

sock_path, cmd = sys.argv[1], sys.argv[2]
s = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
s.settimeout(10)
s.connect(sock_path)


def read_until_prompt():
    buf = b""
    while b"(qemu)" not in buf:
        data = s.recv(4096)
        if not data:
            break
        buf += data
    return buf


try:
    read_until_prompt()          # drain the monitor banner
    s.sendall((cmd + "\n").encode())
    out = read_until_prompt()     # command output, until the next prompt
except socket.timeout:
    out = b""
finally:
    s.close()
sys.stdout.write(out.decode("utf-8", "replace").strip())
PY
  elif command -v socat >/dev/null 2>&1; then
    printf '%s\n' "$cmd" | socat - "UNIX-CONNECT:$MONITOR_SOCK" 2>/dev/null || true
  else
    return 1
  fi
}

# --- Screenshot conversion --------------------------------------------------

convert_ppm() { # src dst
  local src="$1" dst="$2"
  case "$CONVERTER" in
    magick)  magick "$src" "$dst" ;;
    convert) convert "$src" "$dst" ;;
    pnmtopng) pnmtopng "$src" > "$dst" ;;
    *) return 1 ;;
  esac
}

analyze_ppm() { # prints "<width> <height> <nonBlankFraction|unknown>"
  local ppm="$1"
  if [[ -z "$PYTHON_BIN" ]]; then
    printf '0 0 unknown\n'
    return 0
  fi
  "$PYTHON_BIN" - "$ppm" <<'PY'
import sys

path = sys.argv[1]
with open(path, "rb") as f:
    data = f.read()

idx, tokens = 0, []
while len(tokens) < 4 and idx < len(data):
    while idx < len(data) and data[idx:idx + 1].isspace():
        idx += 1
    if idx < len(data) and data[idx:idx + 1] == b"#":
        while idx < len(data) and data[idx:idx + 1] != b"\n":
            idx += 1
        continue
    start = idx
    while idx < len(data) and not data[idx:idx + 1].isspace():
        idx += 1
    tokens.append(data[start:idx])

if len(tokens) < 4 or tokens[0] != b"P6":
    print("0 0 unknown")
    sys.exit(0)

w, h = int(tokens[1]), int(tokens[2])
idx += 1  # exactly one whitespace byte follows maxval
pixels = data[idx:]
total = w * h
if total == 0 or len(pixels) < total * 3:
    print(f"{w} {h} unknown")
    sys.exit(0)

step = max(1, total // 200000)
nonblank = sampled = 0
for i in range(0, total, step):
    r, g, b = pixels[i * 3], pixels[i * 3 + 1], pixels[i * 3 + 2]
    if max(r, g, b) > 16:
        nonblank += 1
    sampled += 1
print(f"{w} {h} {nonblank / sampled:.4f}")
PY
}

take_screenshot() {
  local index=$((SHOT_INDEX + 1)) ts base ppm png response
  local w h nb bytes frac_json png_name ppm_kept
  ts=$(date -u +%Y%m%dT%H%M%SZ)
  base=$(printf 'shot-%04d-%s' "$index" "$ts")
  ppm="$base.ppm"
  png="$base.png"

  if ! response=$(monitor_cmd "screendump $ppm" 2>&1); then
    add_observation "screendump-failed" "Monitor command failed: $response"
    return 1
  fi

  local i
  for i in $(seq 1 40); do
    [[ -s "$OUTPUT_DIR_ABS/$ppm" ]] && break
    sleep 0.5
  done
  if [[ ! -s "$OUTPUT_DIR_ABS/$ppm" ]]; then
    add_observation "screendump-missing" "The monitor accepted 'screendump $ppm' but no PPM file appeared."
    return 1
  fi

  bytes=$(stat -c %s "$OUTPUT_DIR_ABS/$ppm" 2>/dev/null || echo 0)
  w=0; h=0; nb="unknown"
  read -r w h nb < <(analyze_ppm "$OUTPUT_DIR_ABS/$ppm") || true

  if [[ "$nb" != "unknown" ]] && awk -v v="$nb" 'BEGIN { exit !(v > 0.001) }'; then
    NONBLANK_SHOTS=$((NONBLANK_SHOTS + 1))
  fi

  png_name="$png"
  ppm_kept=""
  if ! convert_ppm "$OUTPUT_DIR_ABS/$ppm" "$OUTPUT_DIR_ABS/$png"; then
    png_name=""
    ppm_kept="$ppm"
    add_observation "png-convert-failed" "Could not convert $ppm to PNG (converter: ${CONVERTER:-none}); the PPM is kept."
  fi

  SHOT_INDEX=$index
  SHOT_COUNT=$((SHOT_COUNT + 1))
  frac_json="null"
  [[ "$nb" != "unknown" ]] && frac_json="$nb"
  SHOT_JSON+=("$(printf '{ "index": %d, "timestamp": %s, "png": %s, "ppm": %s, "width": %d, "height": %d, "nonBlankFraction": %s, "ppmBytes": %d }' \
    "$index" "$(json_str "$ts")" "$(json_str_or_null "$png_name")" "$(json_str_or_null "$ppm_kept")" \
    "$w" "$h" "$frac_json" "$bytes")")
  add_observation "screendump" "$png (${w}x${h}, non-blank fraction ${nb})"
  [[ -n "$ppm_kept" ]] || rm -f -- "$OUTPUT_DIR_ABS/$ppm"
  return 0
}

# --- Accelerator detection --------------------------------------------------

probe_accel() { # accel -> 0 when QEMU loads it and stays paused
  local accel="$1" log rc=0
  log="$OUTPUT_DIR_ABS/probe-${accel}.log"
  timeout 6 "$QEMU_BIN" -accel "$accel" -cpu host -machine pc \
      -display none -nodefaults -S -monitor none -serial none \
      >"$log" 2>&1 || rc=$?
  # timeout kills a healthy paused QEMU after 6 s, which is exit code 124.
  if (( rc == 124 )); then
    return 0
  fi
  PROBE_ERROR=$(tail -n 3 "$log" 2>/dev/null | tr '\n' ' ')
  return 1
}

detect_accel() {
  local help_out
  help_out=$("$QEMU_BIN" -accel help 2>&1 || true)
  ACCEL_HELP="$help_out"
  KVM_DEVICE_PRESENT=false
  [[ -e /dev/kvm ]] && KVM_DEVICE_PRESENT=true

  if [[ "$ACCEL_REQUESTED" == "tcg" ]]; then
    CHOSEN_ACCEL="tcg"
    ACCEL_REASON="TCG forced with --accel tcg."
  else
    local kvm_problem=""
    if [[ "$KVM_DEVICE_PRESENT" != true ]]; then
      kvm_problem="/dev/kvm is not present, so this host exposes no hardware virtualization."
    elif ! grep -qw kvm <<<"$help_out"; then
      kvm_problem="qemu-system-x86_64 -accel help does not list kvm."
    elif [[ ! -r /dev/kvm || ! -w /dev/kvm ]]; then
      kvm_problem="/dev/kvm exists but is not readable/writable by $(id -un); nested virtualization or permissions are missing."
    elif ! probe_accel kvm; then
      kvm_problem="the KVM probe failed: ${PROBE_ERROR:-unknown error}"
    else
      CHOSEN_ACCEL="kvm"
      ACCEL_REASON="KVM available: /dev/kvm is usable, -accel help lists kvm and the probe loaded it."
      add_observation "accelerator" "Using KVM hardware acceleration."
    fi
    if [[ -z "$CHOSEN_ACCEL" ]]; then
      CHOSEN_ACCEL="tcg"
      ACCEL_REASON="TCG software emulation: ${kvm_problem}"
      add_observation "accelerator" "Falling back to TCG: ${kvm_problem}"
    fi
  fi

  if [[ "$CHOSEN_ACCEL" == "kvm" ]]; then
    CPU_MODEL="host"
    CPU_NOTE="KVM with -cpu host: the guest sees the host CPU features."
  else
    CPU_MODEL="max"
    CPU_NOTE="TCG software emulation with -cpu max. TCG does not truly run $CPUS vCPUs in parallel: even with multi-threaded TCG the guest shares the host core(s), so boot and setup are very slow."
  fi
}

# --- Firmware detection -----------------------------------------------------

find_ovmf_pair() {
  local pair code vars
  for pair in \
    "/usr/share/OVMF/OVMF_CODE_4M.fd:/usr/share/OVMF/OVMF_VARS_4M.fd" \
    "/usr/share/OVMF/OVMF_CODE.fd:/usr/share/OVMF/OVMF_VARS.fd" \
    "/usr/share/ovmf/OVMF_CODE.fd:/usr/share/ovmf/OVMF_VARS.fd" \
    "/usr/share/edk2/ovmf/OVMF_CODE.fd:/usr/share/edk2/ovmf/OVMF_VARS.fd" \
    "/usr/share/edk2-ovmf/x64/OVMF_CODE.fd:/usr/share/edk2-ovmf/x64/OVMF_VARS.fd"; do
    code="${pair%%:*}"; vars="${pair#*:}"
    if [[ -f "$code" && -f "$vars" ]]; then
      OVMF_CODE="$code"
      OVMF_VARS="$vars"
      return 0
    fi
  done
  return 1
}

detect_firmware() {
  FIRMWARE_TYPE="seabios"
  OVMF_CODE=""; OVMF_VARS=""; OVMF_SINGLE=""
  if find_ovmf_pair; then
    FIRMWARE_TYPE="uefi"
    FIRMWARE_NOTE="UEFI via OVMF ($OVMF_CODE, vars template $OVMF_VARS copied into OutputDir)."
  elif [[ -f /usr/share/qemu/OVMF.fd ]]; then
    FIRMWARE_TYPE="uefi"
    OVMF_SINGLE="/usr/share/qemu/OVMF.fd"
    FIRMWARE_NOTE="UEFI via the single-file OVMF firmware /usr/share/qemu/OVMF.fd."
  else
    FIRMWARE_NOTE="OVMF was not found; falling back to SeaBIOS (legacy BIOS, no UEFI)."
  fi
}

prepare_uefi_vars() {
  [[ "$FIRMWARE_TYPE" == "uefi" ]] || return 0
  if [[ -n "$OVMF_CODE" && -n "$OVMF_VARS" ]]; then
    VARS_COPY="$OUTPUT_DIR_ABS/OVMF_VARS.fd"
    cp -- "$OVMF_VARS" "$VARS_COPY" || { add_error "Could not copy OVMF vars from $OVMF_VARS."; return 1; }
    chmod u+w -- "$VARS_COPY" 2>/dev/null || true
  fi
}

# --- Prerequisites ----------------------------------------------------------

ensure_prerequisites() {
  local need_apt=() missing_other=()
  command -v qemu-system-x86_64 >/dev/null 2>&1 || need_apt+=("qemu-system-x86")
  command -v qemu-img >/dev/null 2>&1 || need_apt+=("qemu-utils")
  find_ovmf_pair >/dev/null 2>&1 || [[ -f /usr/share/qemu/OVMF.fd ]] || need_apt+=("ovmf")
  if ! command -v magick >/dev/null 2>&1 && ! command -v convert >/dev/null 2>&1 && ! command -v pnmtopng >/dev/null 2>&1; then
    need_apt+=("imagemagick")
  fi

  if (( ${#need_apt[@]} > 0 )); then
    add_observation "prerequisites" "Missing: ${need_apt[*]}. Installing with apt-get."
    if ! command -v apt-get >/dev/null 2>&1; then
      add_error "Missing prerequisites (${need_apt[*]}) and apt-get is not available on this host."
      return 1
    fi
    local sudo_cmd=""
    if [[ "$(id -u)" -ne 0 ]]; then
      command -v sudo >/dev/null 2>&1 || { add_error "Missing prerequisites (${need_apt[*]}) and sudo is not available."; return 1; }
      sudo_cmd="sudo"
    fi
    if ! $sudo_cmd apt-get update -qq || ! DEBIAN_FRONTEND=noninteractive $sudo_cmd apt-get install -y --no-install-recommends "${need_apt[@]}"; then
      add_error "apt-get could not install: ${need_apt[*]}."
      return 1
    fi
  else
    add_observation "prerequisites" "qemu-system-x86, qemu-img, OVMF and an image converter are already present."
  fi

  if command -v magick >/dev/null 2>&1; then CONVERTER="magick"
  elif command -v convert >/dev/null 2>&1; then CONVERTER="convert"
  elif command -v pnmtopng >/dev/null 2>&1; then CONVERTER="pnmtopng"
  else
    add_error "No PPM-to-PNG converter found (imagemagick or netpbm)."
    return 1
  fi

  PYTHON_BIN=$(command -v python3 || true)
  if [[ -z "$PYTHON_BIN" ]] && ! command -v socat >/dev/null 2>&1; then
    add_error "Neither python3 nor socat is available to talk to the QEMU monitor socket."
    return 1
  fi

  if ! command -v swtpm >/dev/null 2>&1; then
    add_observation "optional-prerequisite" "swtpm is not installed; no TPM is attached (not required for boot-level tests)."
  fi
  return 0
}

# --- QEMU lifecycle ---------------------------------------------------------

qemu_escape() { printf '%s' "${1//,/,,}"; }

build_qemu_args() {
  QEMU_ARGS=(
    -name "Feather11-QEMU-$RUN_ID"
    -machine pc
    -accel "$CHOSEN_ACCEL"
    -cpu "$CPU_MODEL"
    -smp "$CPUS"
    -m "$RAM_MB"
    -drive "file=$(qemu_escape "$DISK_PATH"),format=qcow2,if=ide,index=0"
    -drive "file=$(qemu_escape "$ISO_ABS"),media=cdrom,readonly=on,if=ide,index=2"
    -boot "order=d"
    -device "e1000,netdev=net0"
    -netdev "user,id=net0"
    -vga std
    -display none
    -monitor "unix:$MONITOR_SOCK,server,nowait"
    -serial "file:$OUTPUT_DIR_ABS/serial.log"
    -rtc base=localtime
  )
  if [[ "$FIRMWARE_TYPE" == "uefi" ]]; then
    if [[ -n "$OVMF_SINGLE" ]]; then
      QEMU_ARGS+=(-bios "$OVMF_SINGLE")
    else
      QEMU_ARGS+=(-drive "if=pflash,format=raw,readonly=on,file=$OVMF_CODE")
      QEMU_ARGS+=(-drive "if=pflash,format=raw,file=$VARS_COPY")
    fi
  fi
}

create_disk() {
  DISK_PATH="$OUTPUT_DIR_ABS/disk.qcow2"
  add_observation "disk-create" "Creating a sparse ${DISK_GB} GB qcow2 disk at $DISK_PATH."
  if ! "$QEMU_IMG" create -f qcow2 "$DISK_PATH" "${DISK_GB}G" >"$OUTPUT_DIR_ABS/qemu-img.log" 2>&1; then
    add_error "qemu-img failed to create the disk: $(tail -n 3 "$OUTPUT_DIR_ABS/qemu-img.log" | tr '\n' ' ')"
    return 1
  fi
  DISK_CREATED=true
}

start_qemu() {
  build_qemu_args
  add_observation "qemu-command" "$QEMU_BIN ${QEMU_ARGS[*]}"
  pushd "$OUTPUT_DIR_ABS" >/dev/null || return 1
  "$QEMU_BIN" "${QEMU_ARGS[@]}" >qemu-stdout.log 2>qemu-stderr.log &
  QEMU_PID=$!
  popd >/dev/null || true
  QEMU_STARTED=true
  add_observation "qemu-started" "pid $QEMU_PID, accelerator $CHOSEN_ACCEL, firmware $FIRMWARE_TYPE."
}

record_qemu_exit() {
  if [[ "$QEMU_EXIT_CODE_RECORDED" != true ]]; then
    QEMU_EXIT_CODE="$1"
    QEMU_EXIT_CODE_RECORDED=true
  fi
}

wait_for_monitor() {
  local i
  for i in $(seq 1 120); do
    if [[ -S "$MONITOR_SOCK" ]]; then
      MONITOR_READY=true
      add_observation "monitor-ready" "QEMU monitor socket: $MONITOR_SOCK"
      return 0
    fi
    if ! kill -0 "$QEMU_PID" 2>/dev/null; then
      local rc=0
      wait "$QEMU_PID" 2>/dev/null || rc=$?
      record_qemu_exit "$rc"
      add_error "QEMU exited with code $rc before the monitor socket appeared: $(tail -n 3 "$OUTPUT_DIR_ABS/qemu-stderr.log" 2>/dev/null | tr '\n' ' ')"
      return 1
    fi
    sleep 0.5
  done
  add_error "The QEMU monitor socket did not appear within 60 seconds."
  return 1
}

record_monitor_status() {
  [[ "$MONITOR_READY" == true ]] || return 0
  local status
  status=$(monitor_cmd "info status" 2>/dev/null || true)
  add_observation "monitor-status" "${status:-<no response>}"
}

capture_loop() {
  local now deadline next_shot rc
  local start_epoch
  start_epoch=$(date +%s)
  deadline=$((start_epoch + TIMEOUT_MINUTES * 60))
  next_shot=$((start_epoch + INITIAL_SCREENSHOT_DELAY_SECONDS))

  while :; do
    now=$(date +%s)
    if ! kill -0 "$QEMU_PID" 2>/dev/null; then
      rc=0
      wait "$QEMU_PID" 2>/dev/null || rc=$?
      record_qemu_exit "$rc"
      if (( rc != 0 )); then
        add_error "QEMU exited with code $rc before the timeout; see qemu-stderr.log."
      else
        add_observation "qemu-exited" "QEMU exited normally (guest shutdown)."
      fi
      break
    fi
    if (( now >= deadline )); then
      TIMED_OUT=true
      add_observation "timeout" "Reached the ${TIMEOUT_MINUTES} minute timeout; stopping the capture loop."
      break
    fi
    if (( now >= next_shot )); then
      take_screenshot || true
      next_shot=$((now + SCREENSHOT_INTERVAL))
    fi
    sleep 2
  done
}

record_final_monitor_state() {
  [[ "$MONITOR_READY" == true ]] || return 0
  kill -0 "$QEMU_PID" 2>/dev/null || return 0
  local status stats
  status=$(monitor_cmd "info status" 2>/dev/null || true)
  stats=$(monitor_cmd "info blockstats" 2>/dev/null || true)
  add_observation "final-status" "${status:-<no response>}"
  add_observation "final-blockstats" "${stats//$'\n'/ | }"
}

# --- Cleanup ----------------------------------------------------------------

safe_rm() { # only ever deletes inside OUTPUT_DIR_ABS
  local file="$1"
  [[ -n "$file" ]] || return 0
  case "$file" in
    "$OUTPUT_DIR_ABS"/*) rm -f -- "$file" ;;
    *) add_cleanup_error "refusing to delete '$file' outside $OUTPUT_DIR_ABS"; return 1 ;;
  esac
}

cleanup_qemu() {
  if [[ -n "$QEMU_PID" ]] && kill -0 "$QEMU_PID" 2>/dev/null; then
    if [[ "$MONITOR_READY" == true ]]; then
      monitor_cmd "quit" >/dev/null 2>&1 || true
    fi
    local i
    for i in $(seq 1 20); do
      kill -0 "$QEMU_PID" 2>/dev/null || break
      sleep 1
    done
    if kill -0 "$QEMU_PID" 2>/dev/null; then
      kill -TERM "$QEMU_PID" 2>/dev/null || true
      sleep 2
    fi
    if kill -0 "$QEMU_PID" 2>/dev/null; then
      kill -KILL "$QEMU_PID" 2>/dev/null || true
    fi
    local rc=0
    wait "$QEMU_PID" 2>/dev/null || rc=$?
    record_qemu_exit "$rc"
    QEMU_STOPPED=true
  elif [[ -n "$QEMU_PID" ]]; then
    QEMU_STOPPED=true
  fi

  if [[ -n "$DISK_PATH" && -e "$DISK_PATH" ]]; then
    safe_rm "$DISK_PATH" && CLEANUP_DISK_DELETED=true
  fi
  if [[ -n "$VARS_COPY" && -e "$VARS_COPY" ]]; then
    safe_rm "$VARS_COPY" && CLEANUP_VARS_DELETED=true
  fi
  if [[ -n "$MONITOR_SOCK" && -e "$MONITOR_SOCK" ]]; then
    safe_rm "$MONITOR_SOCK" && CLEANUP_MONITOR_REMOVED=true
  fi
}

record_qemu_log_highlights() {
  local log="$OUTPUT_DIR_ABS/qemu-stderr.log"
  [[ -n "$OUTPUT_DIR_ABS" && -s "$log" ]] || return 0
  local line
  while IFS= read -r line; do
    add_observation "qemu-log" "$line"
  done < <(grep -iE 'error|warning|kvm|whpx|tpm|failed|unsupported' "$log" 2>/dev/null | head -n 20)
}

# --- Levels, JSON and report ------------------------------------------------

compute_levels() {
  if [[ "$QEMU_STARTED" == true && "$SHOT_COUNT" -gt 0 ]]; then
    L1_STATUS="PASS"
    L1_EVIDENCE="QEMU started and $SHOT_COUNT screendump(s) were captured through the monitor."
  elif [[ "$QEMU_STARTED" == true ]]; then
    L1_STATUS="FAIL"
    L1_EVIDENCE="QEMU started but no screendump could be captured."
  else
    L1_STATUS="FAIL"
    L1_EVIDENCE="QEMU never started: ${FIRST_ERROR:-see errors}."
  fi

  if [[ "$L1_STATUS" != "PASS" ]]; then
    L2_STATUS="BLOCKED"; L2_EVIDENCE="No VM evidence, level 1 did not pass."
    L3_STATUS="BLOCKED"; L3_EVIDENCE="No VM evidence, level 1 did not pass."
    L4_STATUS="BLOCKED"; L4_EVIDENCE="No VM evidence, level 1 did not pass."
    L5_STATUS="BLOCKED"; L5_EVIDENCE="No VM evidence, level 1 did not pass."
    return
  fi

  if (( NONBLANK_SHOTS > 0 )); then
    L2_STATUS="PASS"
    L2_EVIDENCE="$NONBLANK_SHOTS screendump(s) had visible (non-black) content. This proves the display rendered something, not that the ISO booted or Windows started."
  else
    L2_STATUS="NOT TESTED"
    L2_EVIDENCE="All screendumps were blank/black or unreadable. With TCG this may simply mean the boot was too slow for the timeout."
  fi

  L3_STATUS="NOT TESTED"
  L3_EVIDENCE="Windows Setup/OOBE must be confirmed by a human looking at the PNGs; no OCR or image classification is applied and a screendump is not a boot proof."

  if [[ "$MODE" == "boot" ]]; then
    L4_STATUS="BLOCKED"
    L4_EVIDENCE="Boot mode does not install Windows."
    L5_STATUS="BLOCKED"
    L5_EVIDENCE="Boot mode never claims a desktop."
  else
    L4_STATUS="NOT TESTED"
    L4_EVIDENCE="Interactive setup is not driven. Use an unattended ISO (autounattend.xml) to make installation progress observable."
    L5_STATUS="NOT TESTED"
    L5_EVIDENCE="Reaching a desktop requires an operator or an unattended install; it is never claimed from a screendump."
  fi
}

write_json() {
  [[ -n "$OUTPUT_DIR_ABS" ]] || return 0
  local path="$OUTPUT_DIR_ABS/qemu-run.json"
  local final_exit=0 i n
  (( FAILED )) && final_exit=1

  {
    printf '{\n'
    printf '  "schemaVersion": %d,\n' "$SCHEMA_VERSION"
    printf '  "tool": %s,\n' "$(json_str "feather/qemu/$SCRIPT_NAME")"
    printf '  "toolVersion": %s,\n' "$(json_str "$SCRIPT_VERSION")"
    printf '  "runId": %s,\n' "$(json_str "$RUN_ID")"
    printf '  "mode": %s,\n' "$(json_str "$MODE")"
    printf '  "host": { "os": %s, "platform": %s },\n' "$(json_str "$(uname -s)")" "$(json_str "$(uname -m)")"
    printf '  "iso": { "name": %s, "path": %s, "sizeBytes": %d, "sha256": %s },\n' \
      "$(json_str_or_null "$ISO_NAME")" "$(json_str_or_null "$ISO_ABS")" "$ISO_SIZE" "$(json_str_or_null "$ISO_SHA256")"
    printf '  "qemu": { "binary": %s, "version": %s, "monitor": "unix-socket", "monitorPath": %s },\n' \
      "$(json_str_or_null "$QEMU_BIN")" "$(json_str_or_null "$QEMU_VERSION")" "$(json_str_or_null "$MONITOR_SOCK")"
    printf '  "accelerator": { "requested": %s, "chosen": %s, "reason": %s, "kvmDevicePresent": %s, "accelHelp": %s },\n' \
      "$(json_str "$ACCEL_REQUESTED")" "$(json_str_or_null "$CHOSEN_ACCEL")" "$(json_str_or_null "$ACCEL_REASON")" \
      "$(json_bool "$KVM_DEVICE_PRESENT")" "$(json_str_or_null "$ACCEL_HELP")"
    printf '  "firmware": { "type": %s, "code": %s, "vars": %s, "note": %s },\n' \
      "$(json_str "$FIRMWARE_TYPE")" "$(json_str_or_null "$OVMF_CODE")" "$(json_str_or_null "$VARS_COPY")" \
      "$(json_str_or_null "$FIRMWARE_NOTE")"
    printf '  "guest": { "ramMb": %d, "cpus": %d, "diskGb": %d, "diskFormat": "qcow2", "machine": "pc", "cpuModel": %s, "nic": "e1000", "display": "std", "tpm": "none", "cpuNote": %s, "hardwareCheckNote": %s },\n' \
      "$RAM_MB" "$CPUS" "$DISK_GB" "$(json_str_or_null "$CPU_MODEL")" \
      "$(json_str "$CPU_NOTE")" "$(json_str "$HARDWARE_CHECK_NOTE")"
    printf '  "boot": { "order": "d", "isoAsCdrom": true },\n'
    printf '  "startedAt": %s,\n' "$(json_str_or_null "$STARTED_AT")"
    printf '  "finishedAt": %s,\n' "$(json_str_or_null "$FINISHED_AT")"
    printf '  "durationSeconds": %d,\n' "$DURATION_SECONDS"
    printf '  "timeoutMinutes": %d,\n' "$TIMEOUT_MINUTES"
    printf '  "timedOut": %s,\n' "$(json_bool "$TIMED_OUT")"
    printf '  "qemuExitCode": %s,\n' "$(json_number_or_null "$QEMU_EXIT_CODE")"

    printf '  "screenshots": ['
    n=${#SHOT_JSON[@]}
    if (( n > 0 )); then
      printf '\n'
      for (( i=0; i<n; i++ )); do
        printf '    %s' "${SHOT_JSON[$i]}"
        (( i < n-1 )) && printf ','
        printf '\n'
      done
      printf '  '
    fi
    printf '],\n'
    printf '  "screenshotCount": %d,\n' "$SHOT_COUNT"

    printf '  "observations": ['
    n=${#OBS_JSON[@]}
    if (( n > 0 )); then
      printf '\n'
      for (( i=0; i<n; i++ )); do
        printf '    %s' "${OBS_JSON[$i]}"
        (( i < n-1 )) && printf ','
        printf '\n'
      done
      printf '  '
    fi
    printf '],\n'

    printf '  "levels": {\n'
    printf '    "1": { "name": "QEMU starts and monitor responds", "status": %s, "evidence": %s },\n' "$(json_str "$L1_STATUS")" "$(json_str "$L1_EVIDENCE")"
    printf '    "2": { "name": "Guest display rendered content", "status": %s, "evidence": %s },\n' "$(json_str "$L2_STATUS")" "$(json_str "$L2_EVIDENCE")"
    printf '    "3": { "name": "Windows Setup UI reached (human review)", "status": %s, "evidence": %s },\n' "$(json_str "$L3_STATUS")" "$(json_str "$L3_EVIDENCE")"
    printf '    "4": { "name": "Installation completed", "status": %s, "evidence": %s },\n' "$(json_str "$L4_STATUS")" "$(json_str "$L4_EVIDENCE")"
    printf '    "5": { "name": "Desktop reached", "status": %s, "evidence": %s }\n' "$(json_str "$L5_STATUS")" "$(json_str "$L5_EVIDENCE")"
    printf '  },\n'

    printf '  "cleanup": { "qemuStopped": %s, "diskDeleted": %s, "varsDeleted": %s, "monitorSocketRemoved": %s, "errors": [' \
      "$(json_bool "$QEMU_STOPPED")" "$(json_bool "$CLEANUP_DISK_DELETED")" "$(json_bool "$CLEANUP_VARS_DELETED")" "$(json_bool "$CLEANUP_MONITOR_REMOVED")"
    n=${#CLEANUP_ERRORS[@]}
    if (( n > 0 )); then
      for (( i=0; i<n; i++ )); do
        [[ $i -gt 0 ]] && printf ', '
        printf '%s' "$(json_str "${CLEANUP_ERRORS[$i]}")"
      done
    fi
    printf '] },\n'

    printf '  "exitCode": %d,\n' "$final_exit"
    printf '  "errors": ['
    n=${#ERROR_JSON[@]}
    if (( n > 0 )); then
      for (( i=0; i<n; i++ )); do
        [[ $i -gt 0 ]] && printf ', '
        printf '%s' "${ERROR_JSON[$i]}"
      done
    fi
    printf ']\n'
    printf '}\n'
  } > "$path"
}

print_report() {
  local result
  if (( FAILED )); then
    result="FAIL (exit 1)"
  else
    result="OK - harness ran; guest stages need human review"
  fi
  cat <<EOF

================= Feather11 QEMU test report =================
Run:            ${RUN_ID:-<none>}
Mode:           $MODE
ISO:            ${ISO_NAME:-<none>} (${ISO_SIZE} bytes, sha256 ${ISO_SHA256:-<not computed>})
Accelerator:    ${CHOSEN_ACCEL:-<not chosen>} - ${ACCEL_REASON:-no reason recorded}
Firmware:       ${FIRMWARE_TYPE} (${FIRMWARE_NOTE:-no note})
Guest:          ${RAM_MB} MB RAM, ${CPUS} vCPU, ${DISK_GB} GB qcow2, e1000, std VGA, no TPM
Output:         ${OUTPUT_DIR_ABS:-<none>}
Duration:       ${DURATION_SECONDS} s (timeout ${TIMEOUT_MINUTES} min, timedOut: ${TIMED_OUT})
Screenshots:    ${SHOT_COUNT} (PNG files in the output directory)
QEMU exit code: ${QEMU_EXIT_CODE:-<not started>}
Levels:
  1 QEMU starts, monitor responds .... ${L1_STATUS}
  2 Guest display rendered content .. ${L2_STATUS}
  3 Windows Setup reached ........... ${L3_STATUS}
  4 Installation completed .......... ${L4_STATUS}
  5 Desktop reached ................. ${L5_STATUS}
Note: a screendump only proves the guest display rendered something.
      It is never counted as a boot, an install or a desktop.
Result: ${result}
==============================================================
EOF
}

on_exit() {
  local rc=$?
  trap - EXIT INT TERM
  FINISHED_AT=$(utc_now)
  FINISHED_EPOCH=$(date +%s)
  if (( START_EPOCH > 0 )); then
    DURATION_SECONDS=$((FINISHED_EPOCH - START_EPOCH))
  fi
  if (( rc != 0 )); then
    FAILED=1
    if (( ${#ERROR_JSON[@]} == 0 )); then
      add_error "The script ended with status $rc."
    fi
  fi
  record_qemu_log_highlights
  cleanup_qemu
  compute_levels
  write_json
  print_report
  if (( FAILED )); then
    exit 1
  fi
  exit 0
}

# --- Main -------------------------------------------------------------------

main() {
  STARTED_AT=$(utc_now)
  START_EPOCH=$(date +%s)

  RUN_ID="qemu-$(date -u +%Y%m%d-%H%M%S)-$(printf '%04x' "$RANDOM")"
  if [[ -z "$OUTPUT_DIR" ]]; then
    OUTPUT_DIR="./qemu-out/$RUN_ID"
  fi
  case "$OUTPUT_DIR" in
    *,*|*$'\n'*) die "OutputDir must not contain commas or newlines: '$OUTPUT_DIR'." ;;
  esac
  mkdir -p -- "$OUTPUT_DIR" || die "Cannot create OutputDir '$OUTPUT_DIR'."
  OUTPUT_DIR_ABS=$(cd -- "$OUTPUT_DIR" && pwd -P)
  trap on_exit EXIT INT TERM

  MONITOR_SOCK="$OUTPUT_DIR_ABS/mon.sock"
  if (( ${#MONITOR_SOCK} > 100 )); then
    add_error "The monitor socket path is ${#MONITOR_SOCK} characters, over the ~100 character Unix socket limit. Pass a shorter --output-dir."
    return 1
  fi
  if [[ -e "$MONITOR_SOCK" ]]; then
    add_error "A stale monitor socket already exists at $MONITOR_SOCK; use a fresh --output-dir."
    return 1
  fi

  add_observation "run-start" "Feather11 QEMU test $SCRIPT_VERSION, mode $MODE."

  ISO_ABS=$(realpath -- "$ISO_PATH" 2>/dev/null || readlink -f -- "$ISO_PATH")
  ISO_NAME=$(basename -- "$ISO_ABS")
  ISO_SIZE=$(stat -c %s -- "$ISO_ABS")
  add_observation "iso" "$ISO_NAME, $ISO_SIZE bytes."
  add_observation "iso-hash" "Computing SHA-256 (this can take a while for a full ISO)."
  if ! ISO_SHA256=$(sha256sum -- "$ISO_ABS" | awk '{print $1}'); then
    ISO_SHA256=""
    add_observation "iso-hash-failed" "Could not compute the ISO SHA-256."
  fi

  ensure_prerequisites || return 1

  QEMU_BIN=$(command -v qemu-system-x86_64 || true)
  QEMU_IMG=$(command -v qemu-img || true)
  if [[ -z "$QEMU_BIN" ]]; then
    add_error "qemu-system-x86_64 is not on PATH after the prerequisite step."
    return 1
  fi
  if [[ -z "$QEMU_IMG" ]]; then
    add_error "qemu-img is not on PATH after the prerequisite step."
    return 1
  fi
  QEMU_VERSION=$("$QEMU_BIN" --version 2>&1 | head -n 1)
  add_observation "qemu" "$QEMU_VERSION"

  detect_accel
  detect_firmware

  add_observation "firmware" "$FIRMWARE_NOTE"
  add_observation "hardware-check" "$HARDWARE_CHECK_NOTE"

  prepare_uefi_vars || return 1
  create_disk || return 1

  start_qemu || return 1
  wait_for_monitor || return 1
  record_monitor_status
  capture_loop
  record_final_monitor_state
  return 0
}

main "$@"
