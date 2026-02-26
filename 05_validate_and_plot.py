#!/usr/bin/env python3
"""
Step 5: Validate and plot pileup reweighting JSON files.

Checks the correctionlib JSON structure, prints weight statistics, and
optionally produces comparison plots of the data/MC pileup distributions
and the resulting weights.

Usage:
    python3 05_validate_and_plot.py [--eras B C D] [--reference PATH]
    python3 05_validate_and_plot.py --plot   # also produce plots
"""

import argparse
import gzip
import json
import os
import sys

import numpy as np


def load_puweights(json_path: str) -> dict:
    """Load a correctionlib puWeights JSON (plain or gzipped)."""
    if json_path.endswith(".gz"):
        with gzip.open(json_path, "rt") as f:
            return json.load(f)
    else:
        with open(json_path) as f:
            return json.load(f)


def validate_json(data: dict, label: str) -> bool:
    """Validate the structure of a correctionlib puWeights JSON."""
    ok = True

    # Schema version
    if data.get("schema_version") != 2:
        print(f"  ✗ [{label}] schema_version should be 2, "
              f"got {data.get('schema_version')}")
        ok = False

    corrections = data.get("corrections", [])
    if len(corrections) == 0:
        print(f"  ✗ [{label}] No corrections found!")
        return False

    corr = corrections[0]

    # Check inputs
    input_names = [inp["name"] for inp in corr.get("inputs", [])]
    if "NumTrueInteractions" not in input_names:
        print(f"  ✗ [{label}] Missing input 'NumTrueInteractions'")
        ok = False
    if "weights" not in input_names:
        print(f"  ✗ [{label}] Missing input 'weights'")
        ok = False

    # Check output
    if corr.get("output", {}).get("name") != "weight":
        print(f"  ✗ [{label}] Output name should be 'weight'")
        ok = False

    # Check data structure
    cat_data = corr.get("data", {})
    if cat_data.get("nodetype") != "category":
        print(f"  ✗ [{label}] Top-level nodetype should be 'category'")
        ok = False

    content = cat_data.get("content", [])
    keys_found = {item["key"] for item in content}
    for required_key in ["nominal", "up", "down"]:
        if required_key not in keys_found:
            print(f"  ✗ [{label}] Missing category key '{required_key}'")
            ok = False

    # Check binning within each category
    for item in content:
        key = item["key"]
        val = item["value"]
        if val.get("nodetype") != "binning":
            print(f"  ✗ [{label}/{key}] Nodetype should be 'binning'")
            ok = False
            continue

        edges = val.get("edges", [])
        weights = val.get("content", [])
        if len(edges) != len(weights) + 1:
            print(f"  ✗ [{label}/{key}] len(edges)={len(edges)} != "
                  f"len(content)+1={len(weights)+1}")
            ok = False

        w = np.array(weights)
        if np.any(np.isnan(w)):
            print(f"  ✗ [{label}/{key}] Contains NaN values!")
            ok = False
        if np.any(np.isinf(w)):
            print(f"  ✗ [{label}/{key}] Contains Inf values!")
            ok = False
        if np.any(w < 0):
            print(f"  ✗ [{label}/{key}] Contains negative weights!")
            ok = False

        print(f"  {'✓' if ok else '✗'} [{label}/{key}] "
              f"bins={len(weights)}, "
              f"range=[{edges[0]:.0f}, {edges[-1]:.0f}], "
              f"weights: min={w.min():.4f}, max={w.max():.4f}, "
              f"mean={w.mean():.4f}")

    return ok


def extract_weights(data: dict) -> dict:
    """Extract weight arrays from a correctionlib JSON."""
    corr = data["corrections"][0]
    result = {}
    for item in corr["data"]["content"]:
        key = item["key"]
        result[key] = np.array(item["value"]["content"])
    return result


def plot_weights(json_files: dict, output_dir: str):
    """
    Produce validation plots for each era.
    Requires matplotlib and mplhep.
    """
    try:
        import matplotlib
        matplotlib.use("Agg")
        import matplotlib.pyplot as plt
        import mplhep as hep
        plt.style.use(hep.style.CMS)
    except ImportError as e:
        print(f"  matplotlib/mplhep not available ({e}), skipping plots.")
        return

    os.makedirs(output_dir, exist_ok=True)

    for label, json_path in sorted(json_files.items()):
        data = load_puweights(json_path)
        weights = extract_weights(data)
        edges = np.array(data["corrections"][0]["data"]["content"][0]["value"]["edges"])
        centers = 0.5 * (edges[:-1] + edges[1:])

        fig, ax = plt.subplots(figsize=(10, 8))
        ax.plot(centers, weights["nominal"], "k-", linewidth=2, label="Nominal")
        ax.fill_between(
            centers,
            weights["down"],
            weights["up"],
            alpha=0.3,
            color="royalblue",
            label=r"$\pm 4.6\%$ xsec variation",
        )
        ax.set_xlabel("Number of true interactions")
        ax.set_ylabel("Pileup weight")
        ax.legend()
        ax.set_xlim(0, 80)
        y_max = min(np.max(weights["nominal"][:70]) * 1.5, 10)
        ax.set_ylim(0, y_max)

        hep.cms.label("Preliminary", data=True, year="2025", loc=0, ax=ax)
        ax.text(0.95, 0.95, f"Era {label}", transform=ax.transAxes,
                ha="right", va="top", fontsize=22)

        plot_path = os.path.join(output_dir, f"puWeights_{label}.png")
        fig.savefig(plot_path, dpi=150, bbox_inches="tight")
        plt.close(fig)
        print(f"  ✓ Plot saved: {plot_path}")

    # ---- Overlay plot of all eras ----
    if len(json_files) > 1:
        fig, ax = plt.subplots(figsize=(10, 8))
        colors = plt.cm.tab10(np.linspace(0, 1, len(json_files)))
        for idx, (label, json_path) in enumerate(sorted(json_files.items())):
            data = load_puweights(json_path)
            weights = extract_weights(data)
            edges = np.array(
                data["corrections"][0]["data"]["content"][0]["value"]["edges"]
            )
            centers = 0.5 * (edges[:-1] + edges[1:])
            ax.plot(centers, weights["nominal"], linewidth=1.5,
                    color=colors[idx], label=f"Era {label}")

        ax.set_xlabel("Number of true interactions")
        ax.set_ylabel("Pileup weight (nominal)")
        ax.legend(ncol=2)
        ax.set_xlim(0, 80)
        ax.set_ylim(0, None)

        hep.cms.label("Preliminary", data=True, year="2025", loc=0, ax=ax)

        plot_path = os.path.join(output_dir, "puWeights_all_eras_comparison.png")
        fig.savefig(plot_path, dpi=150, bbox_inches="tight")
        plt.close(fig)
        print(f"  ✓ Plot saved: {plot_path}")

    # ---- Combined pileup profile plot ----
    combined_label = "".join(sorted(json_files.keys()))
    combined_json = os.path.join(
        os.path.dirname(list(json_files.values())[0]),
        f"puWeights_{combined_label}.json.gz",
    )
    if not os.path.isfile(combined_json):
        combined_json = combined_json.replace(".json.gz", ".json")
    if os.path.isfile(combined_json):
        data = load_puweights(combined_json)
        weights = extract_weights(data)
        edges = np.array(
            data["corrections"][0]["data"]["content"][0]["value"]["edges"]
        )
        centers = 0.5 * (edges[:-1] + edges[1:])

        fig, ax = plt.subplots(figsize=(10, 8))
        ax.plot(centers, weights["nominal"], "k-", linewidth=2, label="Nominal")
        ax.fill_between(
            centers,
            weights["down"],
            weights["up"],
            alpha=0.3,
            color="royalblue",
            label=r"$\pm 4.6\%$ xsec variation",
        )
        ax.set_xlabel("Number of true interactions")
        ax.set_ylabel("Pileup weight")
        ax.legend()
        ax.set_xlim(0, 80)
        y_max = min(np.max(weights["nominal"][:70]) * 1.5, 10)
        ax.set_ylim(0, y_max)

        hep.cms.label("Preliminary", data=True, year="2025", loc=0, ax=ax)
        ax.text(0.95, 0.95, f"Combined (Eras {combined_label})",
                transform=ax.transAxes, ha="right", va="top", fontsize=22)

        plot_path = os.path.join(output_dir, f"puWeights_{combined_label}.png")
        fig.savefig(plot_path, dpi=150, bbox_inches="tight")
        plt.close(fig)
        print(f"  ✓ Plot saved: {plot_path}")


def main():
    parser = argparse.ArgumentParser(
        description="Validate and plot pileup reweighting JSON files"
    )
    _default_eras = os.environ.get("ERAS", "C D E F G").split()
    parser.add_argument(
        "--eras", nargs="+", default=_default_eras,
        help=f"Era labels to validate (default from $ERAS: {' '.join(_default_eras)})",
    )
    parser.add_argument(
        "--json-dir", default=None,
        help="Directory containing correctionlib JSON files",
    )
    parser.add_argument(
        "--reference", default=None,
        help="Reference puWeights JSON for comparison (e.g. from CVMFS)",
    )
    parser.add_argument(
        "--plot", action="store_true",
        help="Produce validation plots",
    )
    args = parser.parse_args()

    workdir = os.path.dirname(os.path.abspath(__file__))
    json_dir = args.json_dir or os.path.join(workdir, "output", "json")
    plot_dir = os.path.join(workdir, "output", "plots")

    print("=" * 60)
    print("Validating pileup reweighting JSON files")
    print("=" * 60)
    print(f"  JSON dir: {json_dir}")
    print()

    all_ok = True
    json_files = {}

    for era in args.eras:
        # Try both .json and .json.gz
        json_path = os.path.join(json_dir, f"puWeights_{era}.json")
        json_gz_path = json_path + ".gz"

        if os.path.isfile(json_gz_path):
            fpath = json_gz_path
        elif os.path.isfile(json_path):
            fpath = json_path
        else:
            print(f"  - Era {era}: not found, skipping.")
            continue

        print(f"--- Era {era}: {os.path.basename(fpath)} ---")
        data = load_puweights(fpath)
        era_ok = validate_json(data, era)
        all_ok = all_ok and era_ok
        json_files[era] = fpath

    # ---- Validate reference if provided ----
    if args.reference and os.path.isfile(args.reference):
        print()
        print(f"--- Reference: {os.path.basename(args.reference)} ---")
        ref_data = load_puweights(args.reference)
        validate_json(ref_data, "reference")

    # ---- Produce plots ----
    if args.plot and json_files:
        print()
        print("--- Producing plots ---")
        plot_weights(json_files, plot_dir)

    # ---- Final status ----
    print()
    print("=" * 60)
    if all_ok and json_files:
        print("✓ All validations passed!")
    elif not json_files:
        print("✗ No JSON files found to validate.")
        print(f"  Check {json_dir}/ for puWeights_*.json files.")
    else:
        print("✗ Some validations FAILED. Check the output above.")

    print()
    print("REMINDER: These pileup weights are PRELIMINARY.")
    print("          Update when official CMS 2025 recommendations are released.")

    return 0 if (all_ok and json_files) else 1


if __name__ == "__main__":
    sys.exit(main())
