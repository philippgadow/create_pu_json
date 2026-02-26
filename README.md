# 2025 Pileup Reweighting JSON Production

Produces pileup (PU) reweighting correctionlib JSON files for CMS 2025
Collisions data, following the standard CMS methodology.

> **⚠️ PRELIMINARY**: These weights may be updated when official CMS Lumi POG
> recommendations become available for 2025 data.

## Quick start

```bash
# 0. Set up CMSSW environment (must be sourced, not executed)
source 00_setup_env.sh

# 1. Download golden JSON and per-era golden JSONs
bash 01_download_inputs.sh

# 2. Generate per-era pileup_JSON.txt via brilcalc
#    Requires brilcalc venv (see "brilcalc setup" below).
#    Large intermediate CSVs are written to DUST_DIR and auto-cleaned.
bash 02_generate_pileup_json_brilcalc.sh

# 3. Run pileupCalc.py for all eras and xsec variations
bash 03_run_pileupCalc.sh

# 4. Convert ROOT histograms to correctionlib JSON
python3 04_convert_to_correctionlib.py --also-combined

# 5. Validate and plot
python3 05_validate_and_plot.py --plot
```

## Directory structure

```
create_pu_json/
├── config.sh                          # Central configuration (eras, xsec, paths)
├── 00_setup_env.sh                    # CMSSW environment setup
├── 01_download_inputs.sh              # Download golden JSON + pileup inputs
├── 02_generate_pileup_json_brilcalc.sh  # Generate pileup_JSON.txt via brilcalc
├── 03_run_pileupCalc.sh               # Run pileupCalc.py for all variations
├── 04_convert_to_correctionlib.py     # ROOT → correctionlib JSON conversion
├── 05_validate_and_plot.py            # Validation + plotting
├── .gitignore
├── README.md
├── brilcalc_env/                      # brilconda310 venv (created once, gitignored)
├── cmssw_area/                        # CMSSW work area (created by 00_setup_env.sh, gitignored)
├── inputs/                            # Downloaded input files (gitignored)
│   ├── Cert_*_Golden.json             # Full golden JSON from DQM
│   ├── golden_2025C.json … golden_2025G.json  # Per-era golden JSONs
│   └── pileup_JSON-2025C_Golden.txt …         # Per-era pileup lumi-section info
├── output/                            # All outputs (gitignored)
│   ├── root/                          # pileupCalc.py ROOT histograms
│   ├── json/                          # Final correctionlib JSON
│   │   ├── puWeights_C.json(.gz)
│   │   ├── …
│   │   └── puWeights_CDEFG.json(.gz)  # Combined
│   └── plots/                         # Validation plots (PNG)
└── tmp/                               # Large intermediate files (gitignored)
```

## Configuration

Edit `config.sh` to change:

| Parameter | Default | Description |
|-----------|---------|-------------|
| `CMSSW_VERSION` | `CMSSW_14_2_2` | CMSSW release (must not be `CMSSW_10_2_X`) |
| `GOLDEN_JSON_NAME` | `Cert_Collisions2025_391658_398903_Golden.json` | Latest golden JSON |
| `ERAS` | `C D E F G` | Space-separated era labels (only eras with NanoAOD v15) |
| `MINBIAS_XSEC_NOMINAL` | `69200` | σ\_inel = 69.2 mb (Run 3 recommended) |
| `MINBIAS_XSEC_UP` | `72383` | +4.6% systematic variation |
| `MINBIAS_XSEC_DOWN` | `66017` | −4.6% systematic variation |
| `MAX_PILEUP_BIN` | `100` | Maximum pileup bin |
| `NUM_PILEUP_BINS` | `100` | Number of histogram bins |
| `DUST_DIR` | `${WORKDIR}/tmp` | Large-quota storage for intermediate brilcalc CSVs |

## Era run ranges

Only eras with NanoAOD v15 processing (PPD table, Jan 2026) are included:

| Era | Run range | Int. lumi | Notes |
|-----|-----------|-----------|-------|
| C | 392252–393461 | 21.87 fb⁻¹ | |
| D | 393462–394886 | 25.87 fb⁻¹ | |
| E | 394887–395982 | 14.00 fb⁻¹ | |
| F | 395983–396842 | 26.50 fb⁻¹ | |
| G | 396843–397778 | 22.24 fb⁻¹ | |

Excluded eras:
- **Era B** (391658–392251): Commissioning data, ~0.26 fb⁻¹, no NanoAOD v15.
- **Era H** (397779–398903): Not yet processed in NanoAOD v15 (as of Jan 2026).

> **Note**: Run ranges and luminosities should be cross-checked with
> the official CMS run registry and LUMI POG TWiki.

## MC pileup profile

The MC pileup profile **must match the MC samples used in your analysis**.
The current default is the Summer24 profile:
```
SimGeneral/MixingModule/python/mix_2024_25ns_RunIII2024Summer24_PoissonOOTPU_cfi.py
```

This is the correct profile for the RunIII2024Summer24 MC campaign (e.g.
`TTto2L2Nu/.../RunIII2024Summer24NanoAODv15/...`), which is used in the
current "Winter25" BTV analysis.

If your analysis switches to a different MC campaign, update `MC_MIXING_MODULE`
in `config.sh` or pass `--mc-profile` to step 4. Available profiles:

| Campaign | Mixing module | Mean PU |
|---|---|---|
| RunIII2024Summer24 | `mix_2024_25ns_RunIII2024Summer24_PoissonOOTPU_cfi.py` | ~45 |
| Run3Spring25 | `mix_2025_25ns_Run3pp13p6TeVSpring25_PoissonOOTPU_cfi.py` | ~52 |
| Run3Winter25 (GEN-SIM pilot) | `Run3_2025_LHC_Simulation_fill12p5h_...cfi.py` | ~64 |

## Output format

The output JSON follows the CMS correctionlib schema (version 2), identical to
the official files on CVMFS:
```
/cvmfs/cms-griddata.cern.ch/cat/metadata/LUM/.../puWeights_B.json.gz
```

Each JSON contains a single correction with:
- **Inputs**: `NumTrueInteractions` (float), `weights` (string: "nominal"/"up"/"down")
- **Output**: `weight` (float)
- **Binning**: 100 bins from 0 to 100, with `flow: clamp`

## brilcalc setup

Step 2 requires `brilcalc` to produce per-BX luminosity data.  On DESY NAF
(or other non-lxplus sites), install it once via a brilconda venv:

```bash
/cvmfs/cms-bril.cern.ch/brilconda310/bin/python3 -m venv brilcalc_env
./brilcalc_env/bin/pip install brilws
```

The `02_generate_pileup_json_brilcalc.sh` script automatically picks up
`./brilcalc_env/bin/brilcalc` and uses the Frontier protocol (`-c web`) so
it works from any site with CVMFS access (no Oracle tunnel needed).

## Large file storage

The per-BX brilcalc CSV files can be very large (1–6 GB per era).  To
avoid filling up your AFS quota, intermediate CSVs are written to
`DUST_DIR` (configured in `config.sh`).  By default this is `${WORKDIR}/tmp`.
On sites with limited disk quota (e.g. AFS at DESY), set it to a
large-quota filesystem:

```bash
# DESY NAF example:
export DUST_DIR="/data/dust/user/$USER/pileup"
# CERN lxplus example:
export DUST_DIR="/eos/user/${USER:0:1}/$USER/pileup"
```

Intermediate CSVs are automatically deleted after successful conversion.

## Prerequisites

- CVMFS mounted (`/cvmfs/cms.cern.ch/`)
- CMSSW ≥ 14.2.x (for `pileupCalc.py` and PyROOT)
- Python 3 with `numpy`
- `brilcalc` via brilconda310 venv (see above)
- `matplotlib` + `mplhep` (for CMS-style plotting in step 5, optional)
- Valid VOMS proxy (only for `brilcalc`)

## References

- [CMS Lumi POG TWiki](https://twiki.cern.ch/twiki/bin/view/CMS/PileupJSONFileforData)
- [correctionlib documentation](https://cms-nanoaod.github.io/correctionlib/)
- [Central 2025 certification](https://cms-service-dqmdc.web.cern.ch/CAF/certification/Collisions25/)
- Reference 2024 weights: `/cvmfs/cms-griddata.cern.ch/cat/metadata/LUM/Run3-24CDEReprocessingFGHIPrompt-Summer24-NanoAODv15/2025-12-02/`
