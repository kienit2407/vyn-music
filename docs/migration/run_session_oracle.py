#!/usr/bin/env python3
"""Compare legacy Session serde against the migration wire fixtures.

Extracts actual frozen declarations; changes only visibility and the already
reviewed explicit mobile compile-selection feature. Does not exercise audio,
native state restoration or write a user's app.ron.
"""
from pathlib import Path
import re
import subprocess
import tempfile

from run_queue_oracle import DEPENDENCY_CHECKPOINT, model, stable, platform_policy, ROOT


def declaration(file, marker, following):
    source = stable(file)
    a = source.index(marker)
    b = source.index(following, a)
    return platform_policy(source[a:b])


def main():
    with tempfile.TemporaryDirectory(prefix="vyn-session-oracle-") as tmp:
        p = Path(tmp)
        (p / "src").mkdir()
        (p / "tests").mkdir()
        core_manifest = stable("crates/vyn_core/Cargo.toml", DEPENDENCY_CHECKPOINT)
        manifest = core_manifest.replace("[dependencies]",
            "[features]\nmobile-queue = []\n\n[dependencies]", 1)
        (p / "Cargo.toml").write_text(manifest)
        (p / "Cargo.lock").write_text(stable(
            "crates/vyn_core/Cargo.lock", DEPENDENCY_CHECKPOINT))
        (p / "src/lib.rs").write_text("pub mod model;\npub mod queue;\npub mod session;\n")
        (p / "src/model.rs").write_text(model())
        queue = declaration("src/ui/queue.rs",
            "/// The song list a queue was started from", "impl QueueList")
        modes = declaration("src/ui/queue.rs",
            "/// Phone shuffle modes operate on the queue itself",
            '#[cfg(any(test, target_os = "ios", target_os = "android"))]\nimpl MobileShuffle')
        (p / "src/queue.rs").write_text(
            queue + modes.replace("pub(super) enum", "pub enum"))
        dto = declaration("src/ui/mod.rs", "/// What's saved between launches",
                          "/// When the sleep timer pauses:")
        dto = dto.replace("struct Session {", "pub struct Session {", 1)
        dto = re.sub(r"^(    )([a-z_][a-z_0-9]*):", r"\1pub \2:", dto, flags=re.M)
        (p / "src/session.rs").write_text(
            'use crate::{model::Track, queue};\npub const SESSION_KEY: &str = "session";\n' + dto)
        current_test = (ROOT / "crates/vyn_core/tests/session_compat.rs").read_text()
        # Run exactly the wire cases only. RestoreDisposition is a newly extracted
        # pure guard, not a legacy API and not included in this frozen oracle.
        marker = "#[test]\nfn invalid_selection_and_new_explicit_filter_remain_ignored()"
        wire_tests = current_test[:current_test.index(marker)]
        wire_tests = wire_tests.replace("RestoreDisposition, ", "")
        wire_tests = re.sub(r"    assert_eq!\(\s*session\.restore_disposition\(false\),\s*"
                            r"RestoreDisposition::Paused\s*\);\n", "", wire_tests)
        assert "RestoreDisposition" not in wire_tests
        (p / "tests/session_compat.rs").write_text(wire_tests)
        for flags in ([], ["--features", "mobile-queue"]):
            result = subprocess.run(["cargo", "+1.100.1", "test", "--locked", "--offline",
                "--manifest-path", str(p / "Cargo.toml"), "--test", "session_compat"] + flags,
                stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
            print(result.stdout, end="")
            if result.returncode != 0 or "3 passed; 0 failed; 0 ignored; 0 measured; 0 filtered out" not in result.stdout:
                raise SystemExit("Frozen legacy session wire oracle failed")
        print("PASS: original desktop and mobile wire fixtures, 3 tests each")


if __name__ == "__main__":
    main()
