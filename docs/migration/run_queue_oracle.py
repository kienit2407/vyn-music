#!/usr/bin/env python3
"""Run the frozen Vyn 1.0.3 queue/hidden/shuffle tests using standalone Cargo.

The original implementations and test bodies come from the pinned Git tree.
Only Rust compile-selection expressions for the mobile paths become an explicit
feature. No target_os spoofing, service access, GUI crate or mock audio.
"""
from pathlib import Path
import re
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[2]
BASE = "c4d2b3235a829e02ae1ecddc76b78ca999632435"
DEPENDENCY_CHECKPOINT = "4570a051932ac6582dccdabc908a45e74d64a164"


def stable(file, revision=BASE):
    return subprocess.check_output(["git", "show", revision + ":" + file],
                                   cwd=ROOT, text=True)


def platform_policy(source):
    source = re.sub(r'cfg\(any\(test,\s*target_os\s*=\s*"ios",\s*target_os\s*=\s*"android"\)\)',
                    'cfg(any(test, feature = "mobile-queue"))', source)
    for first, second in (("ios", "android"), ("android", "ios")):
        pair = rf'target_os\s*=\s*"{first}",\s*target_os\s*=\s*"{second}"'
        source = re.sub(r'cfg\(not\(any\(' + pair + r'\)\)\)',
                        'cfg(not(feature = "mobile-queue"))', source)
        source = re.sub(r'cfg\(any\(' + pair + r'\)\)',
                        'cfg(feature = "mobile-queue")', source)
    if "target_os" in source:
        raise ValueError("Encountered an unhandled compile-selection gate")
    return source


def model():
    source = stable("src/model.rs")
    domain = source[source.index("#[derive("):source.index("/// A YouTube video thumbnail")]
    # Remove just the renderer method. Queue/Shuffle/Hidden never ask for UV geometry.
    start = domain.index("impl Thumb {")
    end = domain.index("#[derive(", start)
    a = source.index("/// What a card or shelf item opens.")
    b = source.index("#[derive(", source.index("pub enum Target", a))
    return domain[:start] + domain[end:] + source[a:b]


def jam_entry():
    source = stable("src/jam.rs")
    a = source.index("/// An added occurrence of a song in the room's queue.")
    b = source.index("/// The host's queue and playback", a)
    return "use serde::{Deserialize, Serialize};\n" + source[a:b]


def main():
    cargo = ["cargo", "+1.100.1", "test", "--locked", "--offline"]
    with tempfile.TemporaryDirectory(prefix="vyn-frozen-queue-") as tmp:
        project = Path(tmp)
        # Freeze the dependency closure too, so later audio/bridge dependencies do
        # not change the historic source harness.
        manifest = stable("crates/vyn_core/Cargo.toml", DEPENDENCY_CHECKPOINT)
        manifest = manifest.replace("[dependencies]", "[features]\nmobile-queue = []\n\n[dependencies]", 1)
        (project / "Cargo.toml").write_text(manifest)
        (project / "Cargo.lock").write_text(stable(
            "crates/vyn_core/Cargo.lock", DEPENDENCY_CHECKPOINT))
        ui = project / "src/ui"
        ui.mkdir(parents=True)
        (project / "src/lib.rs").write_text("pub mod model;\npub mod jam;\nmod ui;\n")
        (project / "src/model.rs").write_text(model())
        (project / "src/jam.rs").write_text(jam_entry())
        (ui / "mod.rs").write_text("mod queue;\nmod shuffle;\nmod hidden;\n"
                                   "use shuffle::{shuffle, shuffle_to_play};\n")
        for name in ("queue", "shuffle", "hidden"):
            (ui / (name + ".rs")).write_text(platform_policy(stable(f"src/ui/{name}.rs")))
        for expected, flags in ((74, []), (75, ["--features", "mobile-queue"])):
            print(f"Frozen legacy source, expected {expected} unit tests: {flags}", flush=True)
            cmd = cargo + ["--manifest-path", str(project / "Cargo.toml"), "--lib"] + flags
            result = subprocess.run(cmd, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                                    text=True, check=False)
            print(result.stdout, end="")
            match = re.search(r"(\d+) passed; (\d+) failed; (\d+) ignored; "
                              r"(\d+) measured; (\d+) filtered out", result.stdout)
            if result.returncode or not match or tuple(map(int, match.groups())) != (
                    expected, 0, 0, 0, 0):
                raise SystemExit("Legacy queue source gate failed")
    print("PASS: original queue/shuffle/hidden tests in both compile selections; not native QA.")


if __name__ == "__main__":
    main()
