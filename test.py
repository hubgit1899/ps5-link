#!/usr/bin/env python3
"""Exercise the real worker against fake OS commands; never touch live networking."""
import os
from pathlib import Path
import shutil
import subprocess

base = Path(__file__).resolve().parent
for fail in (False, True):
    env = dict(os.environ, FAIL_ACTIVATE="1" if fail else "0")
    result = subprocess.run(["/bin/bash", str(base / "test-worker.sh")], env=env, text=True, capture_output=True)
    root = Path(result.stdout.splitlines()[0])
    try:
        assert root.name.startswith("ps5link-test.") and root.parent == Path("/tmp")
        calls = (root / "calls").read_text()
        states = (root / "states").read_text()
        assert result.returncode == (1 if fail else 0), result.stderr
        assert not result.stderr, result.stderr
        assert (root / "forward").read_text() == "0", "Forwarding not restored"
        assert (root / "token_released").exists(), "PF reference leaked"
        assert not (root / "pf_token").exists()
        assert not (root / "alias").exists(), "IP alias leaked"
        assert not (root / "nat").exists(), "NAT rule leaked"
        for line in calls.splitlines():
            if line.startswith("pfctl") and "-F" in line:
                assert line == "pfctl -a com.apple/ps5link -F nat", "Global PF flush attempted"
        if not fail:
            for expected in ["Reconnect the selected", "Waiting for the Mac", "Wi-Fi must carry", "Turn off macOS"]:
                assert expected in states, states
            assert states.count("ready|") == 5, states
            assert "ifconfig en12 inet 192.168.73.1 netmask" in calls, "Adapter renumbering failed"
            assert states.endswith("stopped|Sharing is off.\n")
        print("PASS:", "failed-start rollback" if fail else "disconnect/reconnect, renumbering, Wi-Fi/VPN changes, safe stop")
    finally:
        shutil.rmtree(root)
