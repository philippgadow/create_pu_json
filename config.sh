#!/bin/bash
# =============================================================================
# Configuration for 2025 Pileup Reweighting JSON Production
# =============================================================================
# Modify this file to match your analysis needs.
# NOTE: These are PRELIMINARY and may be updated when official recommendations
#       from CMS Lumi POG become available.
# =============================================================================

# -- CMSSW setup --
export SCRAM_ARCH=el9_amd64_gcc12
export CMSSW_VERSION=CMSSW_14_2_2

# -- Working directory --
export WORKDIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
export INPUTDIR="${WORKDIR}/inputs"
export OUTPUTDIR="${WORKDIR}/output"

# -- Central URLs --
export CERT_BASE_URL="https://cms-service-dqmdc.web.cern.ch/CAF/certification/Collisions25"
export PU_BASE_URL="${CERT_BASE_URL}/PileUp"

# -- Golden JSON --
# Latest available golden JSON for 2025 (update as new ones become available)
export GOLDEN_JSON_NAME="Cert_Collisions2025_391658_398903_Golden.json"
export GOLDEN_JSON_URL="${CERT_BASE_URL}/${GOLDEN_JSON_NAME}"

# -- 2025 eras (run ranges) --
# Based on CMS 2025 data-taking periods.
# Only eras with NanoAOD v15 processing are included (PPD table, Jan 2026).
# Era B (commissioning, ~0.26 fb⁻¹) and Era H (not yet processed) are excluded.
# Update when new eras become available.
declare -A ERA_RUN_MIN
declare -A ERA_RUN_MAX
ERA_RUN_MIN[C]=392252
ERA_RUN_MAX[C]=393461
ERA_RUN_MIN[D]=393462
ERA_RUN_MAX[D]=394886
ERA_RUN_MIN[E]=394887
ERA_RUN_MAX[E]=395982
ERA_RUN_MIN[F]=395983
ERA_RUN_MAX[F]=396842
ERA_RUN_MIN[G]=396843
ERA_RUN_MAX[G]=397778

# All eras to process (space-separated)
export ERAS="C D E F G"

# -- Pileup calculation parameters --
export MINBIAS_XSEC_NOMINAL=69200   # σ_inel = 69.2 mb (recommended Run 3 value)
export MINBIAS_XSEC_UP=72383        # +4.6% systematic
export MINBIAS_XSEC_DOWN=66017      # -4.6% systematic
export MAX_PILEUP_BIN=100
export NUM_PILEUP_BINS=100
export CALC_MODE="true"

# -- MC pileup profile --
# Must match the pileup mixing used to produce the MC samples in your analysis.
# The "Winter25" BTV analysis currently uses RunIII2024Summer24 MC (e.g.
# TTto2L2Nu/.../RunIII2024Summer24NanoAODv15/...), which was produced with
# mix_2024_25ns_RunIII2024Summer24_PoissonOOTPU_cfi.py (mean PU ≈ 45).
#
# Other available profiles for reference:
#   Spring25: mix_2025_25ns_Run3pp13p6TeVSpring25_PoissonOOTPU_cfi.py (mean PU ≈ 52)
#   LHC Sim:  Run3_2025_LHC_Simulation_fill12p5h_levelling9h_nb2340_xSec80mb_il2p23_cfi.py (mean PU ≈ 64)
export MC_MIXING_MODULE="/cvmfs/cms.cern.ch/el9_amd64_gcc12/cms/cmssw/CMSSW_15_0_18/src/SimGeneral/MixingModule/python/mix_2024_25ns_RunIII2024Summer24_PoissonOOTPU_cfi.py"

# -- CMSSW paths --
export PILEUPCALC_SCRIPT="/cvmfs/cms.cern.ch/el9_amd64_gcc12/cms/cmssw/${CMSSW_VERSION}/src/RecoLuminosity/LumiDB/scripts/pileupCalc.py"

# -- Reference correctionlib file (for validation) --
export REFERENCE_PUWEIGHTS="/cvmfs/cms-griddata.cern.ch/cat/metadata/LUM/Run3-24CDEReprocessingFGHIPrompt-Summer24-NanoAODv15/2025-12-02/puWeights_B.json.gz"

# -- Large file storage (for sites with quota limits) --
# Per-BX brilcalc CSVs can be ~1-3 GB each.
# Set this to a large-quota filesystem (e.g. DUST at DESY, /eos at CERN).
# If unset, the script will use a 'tmp' directory inside the workdir.
export DUST_DIR="${DUST_DIR:-${WORKDIR}/tmp}"

# -- Grid certificates (needed for brilcalc on non-lxplus sites) --
export X509_CERT_DIR="/cvmfs/grid.cern.ch/etc/grid-security/certificates"

# -- brilcalc setup --
export BRILCONDA_PATH="/cvmfs/cms-bril.cern.ch/brilconda3"

echo "Configuration loaded:"
echo "  CMSSW:          ${CMSSW_VERSION}"
echo "  Golden JSON:    ${GOLDEN_JSON_NAME}"
echo "  Eras:           ${ERAS}"
echo "  Nominal xsec:   ${MINBIAS_XSEC_NOMINAL} μb"
echo "  Work dir:       ${WORKDIR}"
