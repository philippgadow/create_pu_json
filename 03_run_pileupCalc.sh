#!/bin/bash
# =============================================================================
# Step 3: Run pileupCalc.py for all eras and xsec variations
# =============================================================================
# Usage: source 00_setup_env.sh && bash 03_run_pileupCalc.sh
#
# Prerequisites:
#   - CMSSW environment set up (source 00_setup_env.sh)
#   - Golden JSONs in inputs/ (run 01_download_inputs.sh)
#   - pileup_JSON-2025{ERA}_Golden.txt in inputs/ (run 02_generate_pileup_json_brilcalc.sh)
# =============================================================================
set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${SCRIPT_DIR}/config.sh"

echo "============================================="
echo "Running pileupCalc.py"
echo "============================================="
echo "  calcMode:      ${CALC_MODE}"
echo "  maxPileupBin:  ${MAX_PILEUP_BIN}"
echo "  numPileupBins: ${NUM_PILEUP_BINS}"
echo "  Xsec nominal:  ${MINBIAS_XSEC_NOMINAL} μb"
echo "  Xsec up:       ${MINBIAS_XSEC_UP} μb (+4.6%)"
echo "  Xsec down:     ${MINBIAS_XSEC_DOWN} μb (-4.6%)"
echo ""

# ---- Check prerequisites ----
if [ -z "${CMSSW_BASE}" ]; then
    echo "✗ CMSSW environment not set up!"
    echo "  Run: source 00_setup_env.sh"
    exit 1
fi

# Find pileupCalc.py
PILEUPCALC=""
if command -v pileupCalc.py &>/dev/null; then
    PILEUPCALC="pileupCalc.py"
elif [ -f "${PILEUPCALC_SCRIPT}" ]; then
    PILEUPCALC="python3 ${PILEUPCALC_SCRIPT}"
else
    echo "✗ pileupCalc.py not found!"
    exit 1
fi
echo "Using: ${PILEUPCALC}"

mkdir -p "${OUTPUTDIR}/root"

# ---- Define xsec variations ----
declare -A XSEC_VARIATIONS
XSEC_VARIATIONS[nominal]=${MINBIAS_XSEC_NOMINAL}
XSEC_VARIATIONS[up]=${MINBIAS_XSEC_UP}
XSEC_VARIATIONS[down]=${MINBIAS_XSEC_DOWN}

# ---- Process each era ----
for ERA in ${ERAS}; do
    echo ""
    echo "=== Era 2025${ERA} ==="

    # Find the golden JSON for this era
    ERA_GOLDEN="${INPUTDIR}/golden_2025${ERA}.json"
    if [ ! -f "${ERA_GOLDEN}" ]; then
        echo "  ✗ Golden JSON not found: ${ERA_GOLDEN}"
        echo "    Skipping era ${ERA}."
        continue
    fi

    # Find the pileup JSON (try era-specific first, then combined)
    PU_JSON=""
    if [ -f "${INPUTDIR}/pileup_JSON-2025${ERA}_Golden.txt" ]; then
        PU_JSON="${INPUTDIR}/pileup_JSON-2025${ERA}_Golden.txt"
    elif [ -f "${INPUTDIR}/pileup_JSON-2025_all.txt" ]; then
        PU_JSON="${INPUTDIR}/pileup_JSON-2025_all.txt"
    else
        echo "  ✗ No pileup_JSON.txt found for era ${ERA}!"
        echo "    Expected: ${INPUTDIR}/pileup_JSON-2025${ERA}_Golden.txt"
        echo "    Or:       ${INPUTDIR}/pileup_JSON-2025_all.txt"
        echo "    Run 01_download_inputs.sh or 02_generate_pileup_json_brilcalc.sh first."
        continue
    fi
    echo "  Golden JSON: ${ERA_GOLDEN}"
    echo "  Pileup JSON: ${PU_JSON}"

    # Run for each xsec variation
    for VAR in nominal up down; do
        XSEC=${XSEC_VARIATIONS[${VAR}]}
        OUTPUT_ROOT="${OUTPUTDIR}/root/dataPileupHistogram-2025${ERA}_Golden-${XSEC}ub.root"

        if [ -f "${OUTPUT_ROOT}" ]; then
            echo "  ${VAR} (${XSEC} μb): already exists, skipping."
            continue
        fi

        echo "  ${VAR} (${XSEC} μb): running pileupCalc.py..."
        ${PILEUPCALC} \
            -i "${ERA_GOLDEN}" \
            --inputLumiJSON "${PU_JSON}" \
            --calcMode "${CALC_MODE}" \
            --minBiasXsec "${XSEC}" \
            --maxPileupBin "${MAX_PILEUP_BIN}" \
            --numPileupBins "${NUM_PILEUP_BINS}" \
            --verbose \
            "${OUTPUT_ROOT}" \
            2>&1 | grep -v "^$"

        if [ -f "${OUTPUT_ROOT}" ]; then
            echo "  ✓ ${VAR}: ${OUTPUT_ROOT}"
        else
            echo "  ✗ ${VAR}: FAILED to create output!"
        fi
    done
done

# ---- Also produce combined all-eras histograms ----
echo ""
echo "=== Combined (all eras) ==="
ALL_GOLDEN="${INPUTDIR}/golden_2025_all.json"
PU_JSON_ALL=""
if [ -f "${INPUTDIR}/pileup_JSON-2025_all.txt" ]; then
    PU_JSON_ALL="${INPUTDIR}/pileup_JSON-2025_all.txt"
fi

if [ -f "${ALL_GOLDEN}" ] && [ -n "${PU_JSON_ALL}" ] && [ -f "${PU_JSON_ALL}" ]; then
    for VAR in nominal up down; do
        XSEC=${XSEC_VARIATIONS[${VAR}]}
        OUTPUT_ROOT="${OUTPUTDIR}/root/dataPileupHistogram-2025_all-${XSEC}ub.root"

        if [ -f "${OUTPUT_ROOT}" ]; then
            echo "  ${VAR} (${XSEC} μb): already exists, skipping."
            continue
        fi

        echo "  ${VAR} (${XSEC} μb): running pileupCalc.py..."
        ${PILEUPCALC} \
            -i "${ALL_GOLDEN}" \
            --inputLumiJSON "${PU_JSON_ALL}" \
            --calcMode "${CALC_MODE}" \
            --minBiasXsec "${XSEC}" \
            --maxPileupBin "${MAX_PILEUP_BIN}" \
            --numPileupBins "${NUM_PILEUP_BINS}" \
            --verbose \
            "${OUTPUT_ROOT}" \
            2>&1 | grep -v "^$"

        if [ -f "${OUTPUT_ROOT}" ]; then
            echo "  ✓ ${VAR}: ${OUTPUT_ROOT}"
        else
            echo "  ✗ ${VAR}: FAILED!"
        fi
    done
else
    echo "  Skipping combined: inputs not available."
    echo "  Need: ${ALL_GOLDEN} and ${INPUTDIR}/pileup_JSON-2025_all.txt"
fi

echo ""
echo "============================================="
echo "Done. ROOT output files:"
ls -la "${OUTPUTDIR}/root/"*.root 2>/dev/null || echo "  (no ROOT files found)"
