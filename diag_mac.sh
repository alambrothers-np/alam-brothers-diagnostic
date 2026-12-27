#!/usr/bin/env bash
set -u

BRAND="ALAM BROTHERS"
SHOP_ADDR="G-6, Ground Floor, Manjusha Building, Nehru Place, New Delhi 110019"
OUT_HTML="/tmp/alam_brothers_mac_report.html"
NOW="$(date '+%Y-%m-%d %H:%M:%S')"

HW_JSON="$(system_profiler SPHardwareDataType -json 2>/dev/null || echo '{}')"
PWR_JSON="$(system_profiler SPPowerDataType -json 2>/dev/null || echo '{}')"
NVME_JSON="$(system_profiler SPNVMeDataType -json 2>/dev/null || echo '{}')"
DISP_JSON="$(system_profiler SPDisplaysDataType -json 2>/dev/null || echo '{}')"
OS_VER="$(sw_vers -productName 2>/dev/null) $(sw_vers -productVersion 2>/dev/null) ($(sw_vers -buildVersion 2>/dev/null))"
HOST_NAME="$(scutil --get ComputerName 2>/dev/null || hostname)"

read -r MODEL CHIP CORES MEM SERIAL <<EOF
$(python3 - <<'PY'
import json, sys
def load(s):
    try: return json.loads(s)
    except Exception: return {}
 arr = load('''$HW_JSON''').get("SPHardwareDataType") or [{}]
hw = arr[0] if isinstance(arr, list) and arr else {}
model = hw.get("machine_name", "Unknown Mac")
chip = hw.get("chip_type") or hw.get("cpu_type", "Unknown")
cores = hw.get("number_processors", "N/A")
mem = hw.get("physical_memory", "N/A")
serial = hw.get("serial_number", "N/A")
PY
)
EOF

BAT_INFO="$(python3 - <<'PY'
import json
try:
    data = json.loads('''$PWR_JSON''').get("SPPowerDataType", [])
    bat = next((x for x in data if "sppowerbattery_battery_health" in x or "sppowerbattery_state_of_charge" in x or "cycle_count" in str(x).lower()), {})
    cond = bat.get("sppowerbattery_battery_health") or bat.get("spbattery_health") or "N/A"
    chg = bat.get("sppowerbattery_state_of_charge") or bat.get("charge_percentage") or "N/A"
    cyc = bat.get("sppowerbattery_cycle_count") or "N/A"
    max_cap = bat.get("sppowerbattery_max_capacity") or "N/A"
    print(f"Condition: {cond} | Charge: {chg}% | Cycles: {cyc} | Max Capacity: {max_cap}")
except Exception:
    print("Battery info unavailable")
PY
)"

DISK_LIST="$(diskutil list 2>/dev/null | sed 's/&/\&amp;/g; s/</\&lt;/g; s/>/\&gt;/g')"

cat > "$OUT_HTML" <<HTML
<!doctype html>
<html lang="en">
<head>
<meta charset="utf-8">
<title>$BRAND — Mac Diagnostic Report</title>
<style>
  body { font-family: -apple-system, BlinkMacSystemFont, "Segoe UI", sans-serif; background:#0b0f17; color:#eef2f7; padding:28px; }
  .wrap { max-width:920px; margin:0 auto; }
  .card { background:#131a26; border:1px solid #222d40; border-radius:14px; padding:20px; margin-bottom:16px; }
  h1 { margin:0 0 4px; font-size:22px; }
  .muted { color:#8b9bb4; font-size:13px; }
  .row { display:flex; justify-content:space-between; padding:8px 0; border-bottom:1px solid rgba(255,255,255,0.06); gap:16px; }
  .row:last-child { border-bottom:none; }
  pre { background:#0b0f17; padding:14px; border-radius:10px; overflow:auto; font-size:12px; color:#cbd5e1; }
</style>
</head>
<body>
<div class="wrap">
  <div class="card">
    <h1>$BRAND — MacBook Diagnostic Report</h1>
    <div class="muted">$SHOP_ADDR • Generated: $NOW</div>
  </div>
  <div class="card">
    <div class="row"><span>Host / OS</span><strong>$HOST_NAME — $OS_VER</strong></div>
    <div class="row"><span>Model</span><strong>$MODEL</strong></div>
    <div class="row"><span>Chip / CPU</span><strong>$CHIP</strong></div>
    <div class="row"><span>Cores / Memory</span><strong>$CORES / $MEM</strong></div>
    <div class="row"><span>Serial Number</span><strong>$SERIAL</strong></div>
    <div class="row"><span>Battery</span><strong>$BAT_INFO</strong></div>
  </div>
  <div class="card">
    <div class="muted" style="margin-bottom:8px;">Storage Layout (diskutil list)</div>
    <pre>$DISK_LIST</pre>
  </div>
</div>
</body>
</html>
HTML

echo "Report saved: $OUT_HTML"
open "$OUT_HTML" 2>/dev/null || true
