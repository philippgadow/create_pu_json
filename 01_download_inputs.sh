#!/bin/bash
# =============================================================================
# Step 1: Download input files (golden JSON + pileup_JSON.txt)
# =============================================================================
# Usage: bash 01_download_inputs.sh
# Downloads the golden JSON for 2025 and per-era pileup JSONs from central
# CMS certification areas.
# =============================================================================
set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${SCRIPT_DIR}/config.sh"
mkdir -p "${INPUTDIR}"

echo "============================================="
echo "Downloading input files for 2025 pileup"
echo "============================================="

# ---- 1. Download the Golden JSON ----
echo ""
echo "--- Downloading Golden JSON ---"
GOLDEN_JSON_PATH="${INPUTDIR}/${GOLDEN_JSON_NAME}"
if [ -f "${GOLDEN_JSON_PATH}" ]; then
    echo "Golden JSON already exists: ${GOLDEN_JSON_PATH}"
else
    echo "Downloading: ${GOLDEN_JSON_URL}"
    curl -sL -o "${GOLDEN_JSON_PATH}" "${GOLDEN_JSON_URL}"
    if [ $? -eq 0 ] && [ -s "${GOLDEN_JSON_PATH}" ]; then
        echo "✓ Downloaded: ${GOLDEN_JSON_PATH}"
    else
        echo "✗ Failed to download golden JSON!"
        echo "  Please download manually from: ${GOLDEN_JSON_URL}"
        exit 1
    fi
fi

# ---- 2. Create per-era golden JSONs ----
echo ""
echo "--- Creating per-era golden JSONs ---"
# We use a Python script to filter the golden JSON by run range for each era
python3 - "${GOLDEN_JSON_PATH}" "${INPUTDIR}" <<'PYEOF'
import json
import sys
import os

golden_json_path = sys.argv[1]
output_dir = sys.argv[2]

# Era run ranges (must match config.sh)
era_runs = {
    "B": (391658, 392251),
    "C": (392252, 393461),
    "D": (393462, 394886),
    "E": (394887, 395982),
    "F": (395983, 396842),
    "G": (396843, 397778),
    "H": (397779, 398903),
}

with open(golden_json_path) as f:
    golden = json.load(f)

for era, (run_min, run_max) in sorted(era_runs.items()):
    era_json = {}
    for run_str, ls_ranges in golden.items():
        run = int(run_str)
        if run_min <= run <= run_max:
            era_json[run_str] = ls_ranges

    out_path = os.path.join(output_dir, f"golden_2025{era}.json")
    with open(out_path, "w") as f:
        json.dump(era_json, f, sort_keys=True)

    n_runs = len(era_json)
    print(f"  Era {era}: {n_runs} runs (run {run_min}-{run_max}) -> {out_path}")

# Also keep the full golden JSON as "all eras"
import shutil
all_path = os.path.join(output_dir, "golden_2025_all.json")
shutil.copy2(golden_json_path, all_path)
print(f"  All eras: -> {all_path}")
PYEOF

# ---- 3. Download pileup_JSON.txt files ----
echo ""
echo "--- Checking for central pileup_JSON.txt files ---"
echo "Checking: ${PU_BASE_URL}/"

# Try to download the combined pileup JSON
PU_JSON_ALL="${INPUTDIR}/pileup_JSON-2025_all.txt"
PU_JSON_URL_ALL="${PU_BASE_URL}/pileup_JSON-2025_Golden.txt"

HTTP_CODE=$(curl -s -o /dev/null -w "%{http_code}" "${PU_JSON_URL_ALL}" 2>/dev/null || echo "000")

if [ "${HTTP_CODE}" = "200" ]; then
    echo "Central pileup_JSON found! Downloading..."
    curl -sL -o "${PU_JSON_ALL}" "${PU_JSON_URL_ALL}"
    echo "✓ Downloaded: ${PU_JSON_ALL}"

    # Also try per-era files
    for ERA in ${ERAS}; do
        PU_ERA_URL="${PU_BASE_URL}/pileup_JSON-2025${ERA}_Golden.txt"
        PU_ERA_PATH="${INPUTDIR}/pileup_JSON-2025${ERA}_Golden.txt"
        HTTP_CODE_ERA=$(curl -s -o /dev/null -w "%{http_code}" "${PU_ERA_URL}" 2>/dev/null || echo "000")
        if [ "${HTTP_CODE_ERA}" = "200" ]; then
            curl -sL -o "${PU_ERA_PATH}" "${PU_ERA_URL}"
            echo "✓ Era ${ERA}: ${PU_ERA_PATH}"
        else
            echo "  Era ${ERA}: Not available centrally (will use combined file)"
        fi
    done
else
    echo "✗ Central pileup_JSON.txt files NOT yet available for 2025."
    echo "  HTTP status: ${HTTP_CODE}"
    echo ""
    echo "  You have two options:"
    echo "  (a) Generate them yourself using brilcalc:"
    echo "      bash 02_generate_pileup_json_brilcalc.sh"
    echo ""
    echo "  (b) Wait for CMS Lumi POG to publish them at:"
    echo "      ${PU_BASE_URL}/"
    echo ""
    echo "  The pileup_JSON.txt must be placed at:"
    echo "      ${INPUTDIR}/pileup_JSON-2025_all.txt"
    echo "  or per-era files like:"
    echo "      ${INPUTDIR}/pileup_JSON-2025B_Golden.txt"
fi

echo ""
echo "--- Summary of input files ---"
echo "Contents of ${INPUTDIR}:"
ls -la "${INPUTDIR}/"
