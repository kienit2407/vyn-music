#!/usr/bin/env python3
"""Run a source-level subset of stable/mobile tests, with no UI or native SDK.
Default: frozen v1.0.3 Git objects. --current: same selected modules in checkout.
This harness does not set fake target_os or change tests.
"""
import argparse
import hashlib
import json
import os
from pathlib import Path
import re
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[2]
STABLE = "c4d2b3235a829e02ae1ecddc76b78ca999632435"
MODULES = (
    "mobile/locale_coverage.rs",
    "mobile/src/native_link_route.rs",
    "mobile/src/network_path.rs",
    "mobile/src/private_log.rs",
    "mobile/src/system_text_scale.rs",
    "src/audio/eq.rs",
    "src/audio/limiter.rs",
    "src/audio/spectrum.rs",
    "src/awake/mobile_policy.rs",
    "src/images/foreground.rs",
    "src/theme/animation_policy.rs",
    "src/ui/confirm_motion.rs",
    "src/ui/mobile/detail_dialog_geometry.rs",
    "src/ui/mobile/dock_motion.rs",
    "src/ui/mobile/overlay_drift.rs",
    "src/ui/mobile/resume_motion.rs",
    "src/ui/mobile_disc_touch.rs",
    "src/ui/mobile_radio.rs",
    "src/ui/mobile_seek_touch.rs",
    "src/ui/settings_geometry.rs",
)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--current", action="store_true", help="test current checkout copies")
    parser.add_argument("--rustc", default=os.environ.get("RUSTC", "rustc"))
    args = parser.parse_args()
    version = subprocess.check_output([args.rustc, "--version"], text=True).strip()
    if not version.startswith("rustc 1.100.1 "):
        raise SystemExit(f"Expected pinned Rust 1.100.1, found {version}")
    print(version, flush=True)
    print("Source: current checkout" if args.current else f"Source: Git {STABLE}", flush=True)
    with tempfile.TemporaryDirectory(prefix="vyn-baseline-") as tmp:
        scratch = Path(tmp)
        declarations = []
        for name in MODULES:
            source = (ROOT / name).read_bytes() if args.current else subprocess.check_output(
                ["git", "show", f"{STABLE}:{name}"], cwd=ROOT)
            file = scratch / name
            file.parent.mkdir(parents=True, exist_ok=True)
            file.write_bytes(source)
            print(hashlib.sha256(source).hexdigest(), name, flush=True)
            module = str(Path(name).with_suffix("")).replace("/", "_")
            declarations.append(f"#[path = {json.dumps(name)}]\nmod {module};")
        entry = scratch / "baseline.rs"
        entry.write_text("\n".join(declarations) + "\n")
        executable = scratch / ("baseline.exe" if os.name == "nt" else "baseline")
        subprocess.run([args.rustc, "--edition=2024", "--test", "-A", "dead_code",
                        str(entry), "-o", str(executable)], check=True, cwd=ROOT)
        results = subprocess.run([str(executable), "--test-threads=1"], check=True,
                                 stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
        print(results.stdout, end="")
        counts = re.search(r"(\d+) passed; (\d+) failed; (\d+) ignored; (\d+) measured; "
                           r"(\d+) filtered out", results.stdout)
        if not counts:
            raise SystemExit("Missing test summary")
        passed, failed, ignored, measured, filtered = map(int, counts.groups())
        if (passed < 69 if args.current else passed != 69) or any(
                [failed, ignored, measured, filtered]):
            raise SystemExit(f"Unexpected baseline counts: {counts.group(0)}")
    print("PASS: selected-source baseline; no native runtime verification.")


if __name__ == "__main__":
    main()
