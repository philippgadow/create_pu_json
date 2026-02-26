#!/usr/bin/env python3
"""
Step 4: Convert ROOT pileup histograms to correctionlib JSON.

Reads the data pileup distributions from ROOT files produced by pileupCalc.py,
normalises them against the MC pileup profile, and produces correctionlib-
compatible JSON files (schema_version 2).

Usage:
    source 00_setup_env.sh
    python3 04_convert_to_correctionlib.py --also-combined [--eras B C D ...] [--mc-profile PATH]

The output JSON files are placed in output/json/ and follow the same structure
as the official puWeights files on CVMFS.
"""

import argparse
import gzip
import json
import os
import sys
import importlib.util

import numpy as np


# =========================================================================
# MC pileup profile extraction
# =========================================================================

def extract_mc_profile_from_mixing_module(mixing_module_path: str) -> np.ndarray:
    """
    Extract the MC pileup probability distribution from a CMSSW mixing module
    Python config file.  Works by importing the file (after stubbing cms) and
    reading mix.input.nbPileupEvents.probValue.
    """
    # Read the file and extract probValue directly with regex (safest approach)
    import re
    with open(mixing_module_path) as f:
        content = f.read()

    # Find the probValue array
    match = re.search(
        r'probValue\s*=\s*cms\.vdouble\(\s*([\s\S]*?)\)',
        content,
    )
    if not match:
        raise ValueError(f"Could not find probValue in {mixing_module_path}")

    values_str = match.group(1)
    values = [float(v.strip()) for v in values_str.split(',') if v.strip()]
    profile = np.array(values)

    # Normalise to unit area
    total = profile.sum()
    if total > 0:
        profile = profile / total

    return profile


def get_mc_profile(mc_profile_path: str, nbins: int = 100) -> np.ndarray:
    """
    Return MC pileup profile as a numpy array of length *nbins*.
    If the mixing module has fewer entries, pad with zeros.
    If more, truncate.
    """
    profile = extract_mc_profile_from_mixing_module(mc_profile_path)
    if len(profile) < nbins:
        profile = np.pad(profile, (0, nbins - len(profile)))
    elif len(profile) > nbins:
        profile = profile[:nbins]
    return profile


# =========================================================================
# ROOT histogram reading
# =========================================================================

def read_root_histogram(root_path: str, hist_name: str = "pileup") -> np.ndarray:
    """
    Read a TH1 from a ROOT file and return its bin contents as a numpy array.
    Uses ROOT (PyROOT) which is available inside the CMSSW environment.
    """
    import ROOT
    ROOT.gROOT.SetBatch(True)

    f = ROOT.TFile.Open(root_path, "READ")
    if not f or f.IsZombie():
        raise FileNotFoundError(f"Cannot open ROOT file: {root_path}")

    h = f.Get(hist_name)
    if not h:
        raise KeyError(f"Histogram '{hist_name}' not found in {root_path}")

    nbins = h.GetNbinsX()
    contents = np.array([h.GetBinContent(i + 1) for i in range(nbins)])
    f.Close()
    return contents


# =========================================================================
# Weight calculation
# =========================================================================

def compute_weights(data_hist: np.ndarray, mc_profile: np.ndarray) -> np.ndarray:
    """
    Compute pileup reweighting factors: weight[i] = data_norm[i] / mc_norm[i].
    Bins where MC is zero get weight = 1.0 (safe default).
    """
    # Normalise both to unit area
    data_sum = data_hist.sum()
    mc_sum = mc_profile.sum()

    if data_sum == 0:
        print("WARNING: data histogram is empty!", file=sys.stderr)
        return np.ones_like(mc_profile)

    data_norm = data_hist / data_sum
    mc_norm = mc_profile / mc_sum if mc_sum > 0 else mc_profile

    weights = np.where(mc_norm > 0, data_norm / mc_norm, 1.0)

    # Cap extreme weights to avoid instabilities
    MAX_WEIGHT = 1000.0
    n_capped = np.sum(weights > MAX_WEIGHT)
    if n_capped > 0:
        print(f"WARNING: capping {n_capped} bins with weight > {MAX_WEIGHT}",
              file=sys.stderr)
        weights = np.minimum(weights, MAX_WEIGHT)

    return weights


# =========================================================================
# correctionlib JSON construction
# =========================================================================

def build_correctionlib_json(
    era_label: str,
    weights_nominal: np.ndarray,
    weights_up: np.ndarray,
    weights_down: np.ndarray,
    nbins: int = 100,
    max_pu: float = 100.0,
) -> dict:
    """
    Build a correctionlib-compatible JSON dict (schema_version 2) matching
    the official CMS pileup weights format.
    """
    edges = list(np.linspace(0.0, max_pu, nbins + 1))

    def make_binning(weights_arr):
        return {
            "nodetype": "binning",
            "input": "NumTrueInteractions",
            "flow": "clamp",
            "edges": edges,
            "content": [float(w) for w in weights_arr],
        }

    correction = {
        "name": f"Collisions25_{era_label}_goldenJSON",
        "version": 0,
        "inputs": [
            {
                "name": "NumTrueInteractions",
                "type": "real",
                "description": "Number of true interactions",
            },
            {
                "name": "weights",
                "type": "string",
                "description": "nominal, up, or down",
            },
        ],
        "output": {
            "name": "weight",
            "type": "real",
            "description": "Event weight for pileup reweighting",
        },
        "data": {
            "nodetype": "category",
            "input": "weights",
            "content": [
                {"key": "nominal", "value": make_binning(weights_nominal)},
                {"key": "up", "value": make_binning(weights_up)},
                {"key": "down", "value": make_binning(weights_down)},
            ],
        },
    }

    return {
        "schema_version": 2,
        "corrections": [correction],
    }


# =========================================================================
# Main
# =========================================================================

def main():
    parser = argparse.ArgumentParser(
        description="Convert pileupCalc.py ROOT output to correctionlib JSON"
    )
    _default_eras = os.environ.get("ERAS", "C D E F G").split()
    parser.add_argument(
        "--eras", nargs="+", default=_default_eras,
        help=f"Era labels to process (default from $ERAS: {' '.join(_default_eras)})",
    )
    parser.add_argument(
        "--mc-profile",
        default=None,
        help="Path to MC mixing module .py file. "
             "Defaults to the Run3_2025 profile in CMSSW.",
    )
    parser.add_argument(
        "--root-dir",
        default=None,
        help="Directory containing ROOT output from pileupCalc.py",
    )
    parser.add_argument(
        "--json-dir",
        default=None,
        help="Directory for output correctionlib JSON files",
    )
    parser.add_argument(
        "--xsec-nominal", type=int, default=69200,
        help="Nominal minBiasXsec (μb)",
    )
    parser.add_argument(
        "--xsec-up", type=int, default=72383,
        help="Up variation minBiasXsec (μb)",
    )
    parser.add_argument(
        "--xsec-down", type=int, default=66017,
        help="Down variation minBiasXsec (μb)",
    )
    parser.add_argument(
        "--nbins", type=int, default=100,
        help="Number of pileup bins",
    )
    parser.add_argument(
        "--max-pu", type=float, default=100.0,
        help="Maximum pileup bin edge",
    )
    parser.add_argument(
        "--also-combined", action="store_true",
        help="Also produce a combined all-eras JSON",
    )
    args = parser.parse_args()

    # Resolve directories
    workdir = os.path.dirname(os.path.abspath(__file__))
    root_dir = args.root_dir or os.path.join(workdir, "output", "root")
    json_dir = args.json_dir or os.path.join(workdir, "output", "json")
    os.makedirs(json_dir, exist_ok=True)

    # Resolve MC profile
    mc_profile_path = args.mc_profile
    if mc_profile_path is None:
        # Use the MC_MIXING_MODULE env var if set (from config.sh), else default
        mc_profile_path = os.environ.get(
            "MC_MIXING_MODULE",
            "/cvmfs/cms.cern.ch/el9_amd64_gcc12/cms/cmssw/CMSSW_15_0_18"
            "/src/SimGeneral/MixingModule/python/"
            "mix_2024_25ns_RunIII2024Summer24_PoissonOOTPU_cfi.py"
        )
    if not os.path.isfile(mc_profile_path):
        print(f"ERROR: MC mixing module not found: {mc_profile_path}")
        print("  Use --mc-profile to specify the correct path.")
        sys.exit(1)

    print("=" * 60)
    print("Converting ROOT pileup histograms to correctionlib JSON")
    print("=" * 60)
    print(f"  MC profile:   {mc_profile_path}")
    print(f"  ROOT dir:     {root_dir}")
    print(f"  JSON dir:     {json_dir}")
    print(f"  Eras:         {' '.join(args.eras)}")
    print(f"  Bins:         {args.nbins} (0 to {args.max_pu})")
    print()

    # Load MC profile
    mc_profile = get_mc_profile(mc_profile_path, args.nbins)
    print(f"  MC profile loaded: {len(mc_profile)} bins, "
          f"sum={mc_profile.sum():.6f}")
    print()

    xsec_map = {
        "nominal": args.xsec_nominal,
        "up": args.xsec_up,
        "down": args.xsec_down,
    }

    # Process each era
    processed_eras = []
    for era in args.eras:
        print(f"--- Era 2025{era} ---")

        # Find ROOT files for this era
        data_hists = {}
        all_found = True
        for var_name, xsec in xsec_map.items():
            root_file = os.path.join(
                root_dir,
                f"dataPileupHistogram-2025{era}_Golden-{xsec}ub.root",
            )
            if not os.path.isfile(root_file):
                print(f"  ✗ {var_name} ROOT file not found: {root_file}")
                all_found = False
                continue
            try:
                data_hists[var_name] = read_root_histogram(root_file)
                print(f"  ✓ {var_name}: loaded {len(data_hists[var_name])} bins "
                      f"(integral={data_hists[var_name].sum():.2f})")
            except Exception as e:
                print(f"  ✗ {var_name}: Error reading {root_file}: {e}")
                all_found = False

        if not all_found or len(data_hists) != 3:
            print(f"  Skipping era {era}: not all ROOT files available.")
            print()
            continue

        # Compute weights
        weights = {}
        for var_name in ["nominal", "up", "down"]:
            weights[var_name] = compute_weights(data_hists[var_name], mc_profile)
            nonzero = np.sum(weights[var_name] != 1.0)
            print(f"  Weights {var_name}: min={weights[var_name].min():.4f}, "
                  f"max={weights[var_name].max():.4f}, "
                  f"non-trivial bins={nonzero}")

        # Build correctionlib JSON
        clib_json = build_correctionlib_json(
            era_label=era,
            weights_nominal=weights["nominal"],
            weights_up=weights["up"],
            weights_down=weights["down"],
            nbins=args.nbins,
            max_pu=args.max_pu,
        )

        # Write output (both gzipped and plain)
        json_path = os.path.join(json_dir, f"puWeights_{era}.json")
        json_gz_path = json_path + ".gz"

        json_str = json.dumps(clib_json, indent=2)
        with open(json_path, "w") as f:
            f.write(json_str)
        with gzip.open(json_gz_path, "wt") as f:
            f.write(json_str)

        print(f"  ✓ Written: {json_path}")
        print(f"  ✓ Written: {json_gz_path}")
        print()
        processed_eras.append(era)

    # ---- Combined all-eras JSON ----
    if args.also_combined and len(processed_eras) > 1:
        print(f"--- Combined (eras {''.join(processed_eras)}) ---")
        combined_label = "".join(processed_eras)

        # Load and sum all era ROOT histograms
        combined_hists = {}
        for var_name, xsec in xsec_map.items():
            combined_hists[var_name] = np.zeros(args.nbins)
            for era in processed_eras:
                root_file = os.path.join(
                    root_dir,
                    f"dataPileupHistogram-2025{era}_Golden-{xsec}ub.root",
                )
                h = read_root_histogram(root_file)
                combined_hists[var_name] += h

        combined_weights = {}
        for var_name in ["nominal", "up", "down"]:
            combined_weights[var_name] = compute_weights(
                combined_hists[var_name], mc_profile
            )
            print(f"  Weights {var_name}: "
                  f"min={combined_weights[var_name].min():.4f}, "
                  f"max={combined_weights[var_name].max():.4f}")

        clib_json = build_correctionlib_json(
            era_label=combined_label,
            weights_nominal=combined_weights["nominal"],
            weights_up=combined_weights["up"],
            weights_down=combined_weights["down"],
            nbins=args.nbins,
            max_pu=args.max_pu,
        )

        json_path = os.path.join(json_dir, f"puWeights_{combined_label}.json")
        json_gz_path = json_path + ".gz"
        json_str = json.dumps(clib_json, indent=2)
        with open(json_path, "w") as f:
            f.write(json_str)
        with gzip.open(json_gz_path, "wt") as f:
            f.write(json_str)
        print(f"  ✓ Written: {json_path}")
        print(f"  ✓ Written: {json_gz_path}")
        print()

    # ---- Summary ----
    print("=" * 60)
    print("Summary")
    print("=" * 60)
    print(f"  Processed eras: {', '.join(processed_eras) or 'none'}")
    print(f"  Output JSON dir: {json_dir}")
    if processed_eras:
        print("\n  Output files:")
        for fn in sorted(os.listdir(json_dir)):
            fpath = os.path.join(json_dir, fn)
            size = os.path.getsize(fpath)
            print(f"    {fn}  ({size} bytes)")
    else:
        print("\n  No eras were processed. Check that ROOT files exist in:")
        print(f"    {root_dir}")

    print()
    print("NOTE: These pileup weights are PRELIMINARY.")
    print("      They may be updated when official CMS recommendations")
    print("      become available for 2025 data.")


if __name__ == "__main__":
    main()
