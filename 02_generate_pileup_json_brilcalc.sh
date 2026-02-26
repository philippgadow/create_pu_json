#!/bin/bash
# =============================================================================
# Step 2: Generate pileup_JSON.txt using brilcalc + makePileupJSON.py
# =============================================================================
# Usage: bash 02_generate_pileup_json_brilcalc.sh
#
# This script generates per-era pileup_JSON.txt files needed by pileupCalc.py.
# It uses brilcalc to query per-bunch-crossing luminosity, then converts the
# output to the pileup JSON format via makePileupJSON.py.
#
# Requirements:
#   - brilcalc venv (created via: python3 -m venv --system-site-packages brilcalc_env
#     using /cvmfs/cms-bril.cern.ch/brilconda310/bin/python3, then pip install brilws)
#   - CMSSW environment (source 00_setup_env.sh) for makePileupJSON.py
#   - Per-era golden JSONs in inputs/ (run 01_download_inputs.sh)
#   - Grid certificates at /cvmfs/grid.cern.ch/etc/grid-security/certificates
#
# Works from DESY NAF (uses Frontier protocol via -c web).
# =============================================================================
set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${SCRIPT_DIR}/config.sh"
mkdir -p "${INPUTDIR}"

echo "============================================="
echo "Generating pileup_JSON.txt using brilcalc"
echo "============================================="

# ---- Locate brilcalc ----
BRILCALC="${SCRIPT_DIR}/brilcalc_env/bin/brilcalc"
if [ ! -x "${BRILCALC}" ]; then
    echo "✗ brilcalc not found at ${BRILCALC}"
    echo "  Set up brilcalc venv first:"
    echo "    /cvmfs/cms-bril.cern.ch/brilconda310/bin/python3 -m venv --system-site-packages brilcalc_env"
    echo "    ./brilcalc_env/bin/pip install brilws"
    exit 1
fi
echo "✓ brilcalc: ${BRILCALC}"
echo "  version: $(${BRILCALC} --version 2>&1 | head -1)"

# ---- Set up grid certificates for Frontier access ----
export X509_CERT_DIR=/cvmfs/grid.cern.ch/etc/grid-security/certificates

# ---- Locate makePileupJSON.py (requires CMSSW env) ----
CMSSW_LUMIDB_PATH="/cvmfs/cms.cern.ch/${SCRAM_ARCH}/cms/cmssw/${CMSSW_VERSION}/src/RecoLuminosity/LumiDB/scripts"
MAKE_PU_JSON="${CMSSW_LUMIDB_PATH}/makePileupJSON.py"
if [ ! -f "${MAKE_PU_JSON}" ]; then
    echo "✗ makePileupJSON.py not found at ${MAKE_PU_JSON}"
    exit 1
fi
echo "✓ makePileupJSON.py: ${MAKE_PU_JSON}"

# ---- Check CMSSW environment for makePileupJSON.py import ----
CMSSW_AREA="${SCRIPT_DIR}/cmssw_area/${CMSSW_VERSION}"
if [ ! -d "${CMSSW_AREA}" ]; then
    echo "✗ CMSSW area not found: ${CMSSW_AREA}"
    echo "  Run: source 00_setup_env.sh"
    exit 1
fi
echo "✓ CMSSW area: ${CMSSW_AREA}"

# ---- Check golden JSONs ----
GOLDEN_JSON_PATH="${INPUTDIR}/${GOLDEN_JSON_NAME}"
if [ ! -f "${GOLDEN_JSON_PATH}" ]; then
    echo "✗ Golden JSON not found: ${GOLDEN_JSON_PATH}"
    echo "  Run 01_download_inputs.sh first."
    exit 1
fi

# ---- Set up DUST storage for large intermediate CSVs ----
# Per-BX brilcalc CSVs are ~1-3 GB each — far too large for AFS quota.
if [ -z "${DUST_DIR}" ]; then
    DUST_DIR="${WORKDIR:-$(pwd)}/tmp"
fi
mkdir -p "${DUST_DIR}"
echo "✓ DUST storage: ${DUST_DIR}"

echo ""
echo "Generating per-era pileup_JSON.txt files..."
echo "This may take 5-15 minutes per era (brilcalc --xing is slow)."
echo "Large intermediate CSVs will be stored on DUST and cleaned up after conversion."
echo ""

# ---- Process each era ----
FAILED_ERAS=""
for ERA in ${ERAS}; do
    ERA_GOLDEN="${INPUTDIR}/golden_2025${ERA}.json"
    BRILCALC_CSV="${DUST_DIR}/brilcalc_2025${ERA}.csv"
    PU_JSON_OUT="${INPUTDIR}/pileup_JSON-2025${ERA}_Golden.txt"

    if [ -f "${PU_JSON_OUT}" ]; then
        echo "  Era ${ERA}: pileup_JSON already exists, skipping."
        echo "    (delete ${PU_JSON_OUT} to regenerate)"
        continue
    fi

    if [ ! -f "${ERA_GOLDEN}" ]; then
        echo "  Era ${ERA}: No golden JSON found at ${ERA_GOLDEN}, skipping."
        FAILED_ERAS="${FAILED_ERAS} ${ERA}"
        continue
    fi

    # Step 1: Run brilcalc to get per-BX luminosity CSV
    if [ ! -f "${BRILCALC_CSV}" ]; then
        echo "  Era ${ERA}: Running brilcalc (per-BX lumi)..."
        ${BRILCALC} lumi \
            -c web \
            --byls \
            --xing \
            -i "${ERA_GOLDEN}" \
            --output-style csv \
            -o "${BRILCALC_CSV}" \
            2>&1 | tail -5

        if [ ! -f "${BRILCALC_CSV}" ] || [ ! -s "${BRILCALC_CSV}" ]; then
            echo "  ✗ Era ${ERA}: brilcalc failed to produce CSV output"
            FAILED_ERAS="${FAILED_ERAS} ${ERA}"
            continue
        fi
        CSV_LINES=$(wc -l < "${BRILCALC_CSV}")
        echo "  ✓ Era ${ERA}: brilcalc CSV written (${CSV_LINES} lines)"
    else
        echo "  Era ${ERA}: brilcalc CSV already exists, reusing."
    fi

    # Step 2: Convert brilcalc CSV to pileup JSON using makePileupJSON.py
    # This requires CMSSW env (imports RecoLuminosity.LumiDB.LumiConstants)
    echo "  Era ${ERA}: Running makePileupJSON.py..."
    (
        cd "${CMSSW_AREA}"
        source /cvmfs/cms.cern.ch/cmsset_default.sh
        eval $(scramv1 runtime -sh)
        python3 "${MAKE_PU_JSON}" "${BRILCALC_CSV}" "${PU_JSON_OUT}"
    )

    if [ -f "${PU_JSON_OUT}" ] && [ -s "${PU_JSON_OUT}" ]; then
        NUM_RUNS=$(python3 -c "import json; d=json.load(open('${PU_JSON_OUT}')); print(len(d))")
        echo "  ✓ Era ${ERA}: ${PU_JSON_OUT} (${NUM_RUNS} runs)"
        # Clean up the large CSV to save disk space
        if [ -f "${BRILCALC_CSV}" ]; then
            CSV_SIZE=$(du -h "${BRILCALC_CSV}" | cut -f1)
            rm -f "${BRILCALC_CSV}"
            echo "  ✓ Cleaned up ${BRILCALC_CSV} (${CSV_SIZE})"
        fi
    else
        echo "  ✗ Era ${ERA}: makePileupJSON.py failed"
        echo "    CSV kept at: ${BRILCALC_CSV}"
        FAILED_ERAS="${FAILED_ERAS} ${ERA}"
    fi

    echo ""
done

# ---- Merge all eras into combined file ----
echo "Merging per-era pileup JSONs into combined file..."
PU_JSON_ALL="${INPUTDIR}/pileup_JSON-2025_all.txt"

python3 - "${INPUTDIR}" "${PU_JSON_ALL}" "${ERAS}" <<'PYEOF'
import json
import sys
import os

input_dir = sys.argv[1]
output_path = sys.argv[2]
eras = sys.argv[3].split()

combined = {}
for era in eras:
    pu_file = os.path.join(input_dir, f"pileup_JSON-2025{era}_Golden.txt")
    if not os.path.isfile(pu_file):
        print(f"  Skipping era {era}: {pu_file} not found")
        continue
    with open(pu_file) as f:
        data = json.load(f)
    for run, ls_data in data.items():
        if run in combined:
            combined[run].extend(ls_data)
        else:
            combined[run] = list(ls_data)
    print(f"  Added era {era}: {len(data)} runs")

with open(output_path, "w") as f:
    json.dump(combined, f, sort_keys=True)
print(f"  Combined: {len(combined)} total runs -> {output_path}")
PYEOF

# ---- Summary ----
echo ""
echo "============================================="
echo "Summary"
echo "============================================="
echo "Pileup JSON files:"
ls -la "${INPUTDIR}"/pileup_JSON*.txt 2>/dev/null || echo "  (none found)"
echo ""
echo "Intermediate brilcalc CSVs on DUST (cleaned up after successful conversion):"
ls -la "${DUST_DIR}"/brilcalc_2025*.csv 2>/dev/null || echo "  (all cleaned up)"

if [ -n "${FAILED_ERAS}" ]; then
    echo ""
    echo "WARNING: The following eras failed:${FAILED_ERAS}"
    echo "  Check the output above for details."
fi
echo ""
echo "Next step: source 00_setup_env.sh && bash 03_run_pileupCalc.sh"
