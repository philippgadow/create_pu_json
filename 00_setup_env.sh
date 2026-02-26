#!/bin/bash
# =============================================================================
# Step 0: Set up CMSSW environment
# =============================================================================
# Usage: source 00_setup_env.sh
# This must be sourced (not executed) to set up the environment in the
# current shell.
# =============================================================================
set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${SCRIPT_DIR}/config.sh"

echo "============================================="
echo "Setting up CMSSW environment"
echo "============================================="

# Source CMS software environment
source /cvmfs/cms.cern.ch/cmsset_default.sh

# Grid certificate directory (needed for brilcalc and other grid tools)
export X509_CERT_DIR=/cvmfs/grid.cern.ch/etc/grid-security/certificates

# Create a CMSSW work area if it doesn't exist
CMSSW_AREA="${WORKDIR}/cmssw_area"
if [ ! -d "${CMSSW_AREA}/${CMSSW_VERSION}" ]; then
    echo "Creating CMSSW work area at ${CMSSW_AREA}..."
    mkdir -p "${CMSSW_AREA}"
    cd "${CMSSW_AREA}"
    scramv1 project CMSSW "${CMSSW_VERSION}"
    cd "${CMSSW_VERSION}/src"
    eval $(scramv1 runtime -sh)
    echo "CMSSW environment set up successfully."
else
    echo "Using existing CMSSW area at ${CMSSW_AREA}/${CMSSW_VERSION}"
    cd "${CMSSW_AREA}/${CMSSW_VERSION}/src"
    eval $(scramv1 runtime -sh)
fi

# Verify pileupCalc.py is available
if command -v pileupCalc.py &>/dev/null; then
    echo "✓ pileupCalc.py is available: $(which pileupCalc.py)"
elif [ -f "${PILEUPCALC_SCRIPT}" ]; then
    echo "✓ pileupCalc.py found at: ${PILEUPCALC_SCRIPT}"
else
    echo "✗ WARNING: pileupCalc.py not found!"
    echo "  Expected at: ${PILEUPCALC_SCRIPT}"
fi

# Create output directories
mkdir -p "${INPUTDIR}"
mkdir -p "${OUTPUTDIR}/root"
mkdir -p "${OUTPUTDIR}/json"
mkdir -p "${OUTPUTDIR}/plots"

echo ""
echo "Environment ready. Directories created:"
echo "  Inputs:  ${INPUTDIR}"
echo "  ROOT:    ${OUTPUTDIR}/root"
echo "  JSON:    ${OUTPUTDIR}/json"
echo "  Plots:   ${OUTPUTDIR}/plots"
echo ""

cd "${WORKDIR}"
