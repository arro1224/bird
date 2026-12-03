"""Freeze local build inputs and explicitly supplied evidence, without contacting a board.

Usage: python tool/feedback_b0/capture_baseline.py --output outputs/<fresh-dir>/baseline.json
Optional --apk PATH records SHA256, package/version and public signing certificate.
No private keystores, production files or credentials are inspected.
"""
from __future__ import annotations

import argparse
import hashlib
import json
from pathlib import Path
import re
import subprocess
from datetime import datetime, timezone


ROOT = Path(__file__).resolve().parents[2]


def git(*args: str) -> str:
    return subprocess.check_output(["git", "-c", "core.quotepath=false", *args], cwd=ROOT, text=True, encoding="utf-8").strip()


def sha(path: Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as stream:
        for chunk in iter(lambda: stream.read(1024 * 1024), b""):
            digest.update(chunk)
    return digest.hexdigest()


def apk_identity(path: Path) -> dict:
    result = {"path": str(path.resolve()), "sha256": sha(path), "bytes": path.stat().st_size}
    props = (ROOT / "android/local.properties").read_text(encoding="utf-8")
    sdk = Path(re.search(r"(?m)^sdk.dir=(.+)$", props)[1].replace("\\\\", "\\").replace("\\:", ":"))
    versions = sorted((sdk / "build-tools").glob("*"), key=lambda p: tuple(int(v) for v in re.findall(r"\d+", p.name)), reverse=True)
    if not versions:
        result["inspection"] = "blocked_no_build_tools"
        return result
    tools = versions[0]
    # Invoke the public Java verifier directly, avoiding shell-built path commands.
    java = Path(r"D:/Androidstudio2/jbr/bin/java.exe")
    if not java.exists():
        java = Path(r"C:/Program Files/Android/Android Studio/jbr/bin/java.exe")
    if not java.exists():
        import shutil
        found = shutil.which("java")
        if found:
            java = Path(found)
    try:
        badging = subprocess.check_output([str(tools / "aapt.exe"), "dump", "badging", str(path.resolve())], text=True, encoding="utf-8", errors="replace", stderr=subprocess.STDOUT)
        signature = subprocess.check_output([str(java), "-jar", str(tools / "lib/apksigner.jar"), "verify", "--print-certs", str(path.resolve())], text=True, encoding="utf-8", errors="replace", stderr=subprocess.STDOUT)
        package = re.search(r"package: name='([^']+)' versionCode='(\d+)' versionName='([^']+)'", badging)
        cert = re.search(r"certificate SHA-256 digest:\s*([0-9a-fA-F]{64})", signature)
        if not package or not cert:
            raise ValueError("Identity output missing")
        result.update(package_id=package[1], version_code=int(package[2]), version_name=package[3], certificate_sha256=cert[1].lower(), inspection="verified")
    except (OSError, subprocess.CalledProcessError, ValueError):
        result["inspection"] = "blocked_identity_verification_failed"
    return result


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--output", required=True, type=Path)
    parser.add_argument("--apk", action="append", default=[], type=Path)
    args = parser.parse_args()
    output = args.output.resolve()
    if not output.is_relative_to(ROOT) or output.exists():
        parser.error("output must be a new file within this workspace")
    paths = git("ls-files", "--cached", "--others", "--exclude-standard", "--", "lib", "android", "tool/release", "pubspec.yaml", "pubspec.lock").splitlines()
    sources = {}
    for name in sorted(set(paths)):
        path = ROOT / name
        if path.name.lower() == "key.properties" or path.suffix.lower() in {".keystore", ".jks"}:
            continue
        sources[name] = sha(path) if path.is_file() else "deleted"
    fingerprint = hashlib.sha256("".join(f"{name}\t{value}\n" for name, value in sources.items()).encode()).hexdigest()
    original_lock = subprocess.check_output(["git", "show", "HEAD:pubspec.lock"], cwd=ROOT)
    current_lock = (ROOT / "pubspec.lock").read_bytes()
    normalize = lambda value: value.replace(b"\r\n", b"\n").replace(b"https://pub.dev", b"https://pub.flutter-io.cn")
    report = {
        "schema_version": 1, "captured_at_utc": datetime.now(timezone.utc).isoformat(),
        "branch": git("branch", "--show-current"), "head": git("rev-parse", "HEAD"),
        "working_tree_clean": not bool(git("status", "--porcelain")),
        "source_scope": "lib/android/tool-release/pubspec; no output artifacts or private keys",
        "source_fingerprint": fingerprint, "source_count": len(sources), "sources": sources,
        "lockfile_only_host_mirror_changes": normalize(original_lock) == normalize(current_lock),
        "apks": [apk_identity(path) for path in args.apk],
        "production_board": {"status": "not_connected_or_inspected", "api_source": None, "network_source": None, "root_helper": None, "model": None,
                             "gate": "capture live service paths/configuration and hashes before deployment; preserve 2048 preview and capacity patches"},
        "release_gate": {"v13_cover_upgrade": "pending_original_certificate_and_migration_test", "integration_179_cover_upgrade": "pending_matching_package_and_certificate", "new_backend_deployed": "unverified", "saved_sta_enabled": "must_remain_false_until_joint_acceptance"},
    }
    output.parent.mkdir(parents=True, exist_ok=True)
    output.write_text(json.dumps(report, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    print(json.dumps({"output": str(output), "head": report["head"], "source_count": len(sources), "source_fingerprint": fingerprint, "apk_identities": report["apks"]}, ensure_ascii=False))


if __name__ == "__main__":
    main()
