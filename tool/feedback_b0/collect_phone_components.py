"""Read bounded foreground-component samples; never save raw dumpsys/UI/credentials.

Open the native probe, reproduce the selector, then run with the explicit adb serial.
This does not pair, install, restart, clear, join Wi-Fi or touch the board.
"""
import argparse
from datetime import datetime, timezone
import hashlib
import json
from pathlib import Path
import re
import subprocess
import time


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--adb", default=r"D:/Androidstudio2/platform-tools/adb.exe")
    parser.add_argument("--serial", required=True)
    parser.add_argument("--attempt-id", required=True)
    parser.add_argument("--samples", type=int, default=15, choices=range(1, 31))
    parser.add_argument("--output", required=True, type=Path)
    args = parser.parse_args()
    if args.output.exists():
        parser.error("output must not exist")
    observations = []
    for index in range(args.samples):
        sample = {"observed_utc": datetime.now(timezone.utc).isoformat(), "components": [], "status": "unknown"}
        try:
            result = subprocess.run([args.adb, "-s", args.serial, "shell", "dumpsys", "activity", "activities"], capture_output=True, text=True, encoding="utf-8", errors="replace", timeout=8, check=True)
            components = set()
            for line in result.stdout.splitlines():
                if not any(key in line for key in ("mResumedActivity", "topResumedActivity")):
                    continue
                components.update(re.findall(r"\b([a-zA-Z][\w.]*/[a-zA-Z.$][\w.$]*)\b", line))
            sample.update(components=sorted(components), status="observed" if components else "component_unavailable")
        except (OSError, subprocess.SubprocessError):
            sample["status"] = "read_failed"
        observations.append(sample)
        if index + 1 < args.samples:
            time.sleep(1)
    report = {"schema_version": 1, "attempt_id": args.attempt_id, "phone_ref": hashlib.sha256(args.serial.encode()).hexdigest()[:16], "read_only": True, "samples": observations, "limitation": "foreground component observation only; no RF or root-cause claim"}
    args.output.parent.mkdir(parents=True, exist_ok=True)
    args.output.write_text(json.dumps(report, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    print(str(args.output.resolve()))


if __name__ == "__main__":
    main()
