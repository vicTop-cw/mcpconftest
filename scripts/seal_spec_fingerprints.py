"""Re-seal spec fingerprints from engine-computed content hashes.

The engine (src/lib/constraints.mbt) is the only place that knows how a spec is
canonicalized, so the new value is taken from `moon run cmd -- verify-specs`
output instead of being recomputed here. Writes both specs/**/spec.json and the
specs/manifest.json index, then re-runs the gate to confirm zero drift.
"""
import json
import os
import re
import subprocess
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
DRIFT = re.compile(r"DRIFT (\S+) : 存储 \S+ != 内容实算 (sha256:[0-9a-f]{64})")


def run_gate():
    p = subprocess.run(
        ["moon", "run", "cmd", "--", "verify-specs"],
        cwd=ROOT, capture_output=True, text=True, encoding="utf-8", errors="replace",
    )
    return p.returncode, (p.stdout or "") + (p.stderr or "")


def spec_path(check_id):
    parts = check_id.split(".")
    return os.path.join(ROOT, "specs", parts[1], "_".join(parts[2:]), "spec.json")


def main():
    code, out = run_gate()
    pairs = DRIFT.findall(out)
    if not pairs and code == 0:
        print("no drift; nothing to seal")
        return 0
    print("sealing %d fingerprints" % len(pairs))
    by_id = dict(pairs)
    for cid, fp in pairs:
        path = spec_path(cid)
        with open(path, encoding="utf-8") as f:
            spec = json.load(f)
        if spec.get("check_id") != cid:
            sys.exit("ABORT: %s holds check_id=%s" % (path, spec.get("check_id")))
        spec["fingerprint"] = fp
        with open(path, "w", encoding="utf-8", newline="\n") as f:
            json.dump(spec, f, ensure_ascii=False, indent=2)
            f.write("\n")
    man_path = os.path.join(ROOT, "specs", "manifest.json")
    with open(man_path, encoding="utf-8") as f:
        manifest = json.load(f)
    sealed = 0
    for entry in manifest:
        cid = entry.get("check_id")
        if cid in by_id:
            entry["fingerprint"] = by_id[cid]
            sealed += 1
        elif cid not in dict(pairs) and entry.get("fingerprint", "").startswith("sha256:"):
            pass
    with open(man_path, "w", encoding="utf-8", newline="\n") as f:
        json.dump(manifest, f, ensure_ascii=False, indent=2)
        f.write("\n")
    print("manifest entries updated: %d/%d" % (sealed, len(manifest)))

    code, out = run_gate()
    if code != 0:
        print("STILL DRIFTING:\n" + "\n".join(out.splitlines()[-14:]))
        return 1
    print("re-check: " + [l for l in out.splitlines() if "GATE:" in l][-1])
    return 0


if __name__ == "__main__":
    sys.exit(main())
