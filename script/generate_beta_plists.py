"""Generate all three Info.plists once per Xcode build."""
import fcntl
import os
from pathlib import Path
import plistlib
import re


def next_beta(root, base, start):
    directory = root / ".beta-builds"
    directory.mkdir(exist_ok=True)
    counter = directory / base
    with (directory / "lock").open("a") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        number = max(start, int(counter.read_text()) + 1) if counter.exists() else start
        temporary = directory / "next"
        temporary.write_text(f"{number}\n")
        temporary.replace(counter)
    return f"{base}b{number}"


def main():
    root = Path(os.environ["SRCROOT"])
    templates = [plistlib.loads(Path(os.environ[f"SCRIPT_INPUT_FILE_{i}"]).read_bytes())
                 for i in range(1, 4)]
    keys = ("CFBundleShortVersionString", "CFBundleVersion")
    initial = templates[0][keys[0]]
    match = re.fullmatch(r"(\d+\.\d+\.\d+)(?:b([1-9][0-9]*))?", initial)
    if not match or any(info[k] != initial for info in templates for k in keys):
        raise ValueError("Expected matching x.y.z or x.y.zbN versions in all Info.plist templates")
    # Release tags must still reproduce the version recorded in source.
    version = next_beta(root, match[1], int(match[2])) if match[2] else initial
    print(f"cooViewer v{version}")
    for i, info in enumerate(templates):
        output = Path(os.environ[f"SCRIPT_OUTPUT_FILE_{i}"])
        output.parent.mkdir(parents=True, exist_ok=True)
        for key in keys:
            info[key] = version
        output.write_bytes(plistlib.dumps(info, sort_keys=False))


if __name__ == "__main__":
    main()
