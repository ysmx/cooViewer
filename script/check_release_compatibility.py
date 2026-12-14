"""Check the v1.7.1 deployment contract for every executable and embedded library."""
import pathlib
import plistlib
import re
import subprocess
import sys

app = pathlib.Path(sys.argv[1])


def check_binary(binary, targets, *, exact=False):
    arches = subprocess.check_output(["lipo", "-archs", binary], text=True).split()
    if set(arches) != set(targets):
        sys.exit(f"{binary}: unexpected architectures {arches}, expected {list(targets)}")
    for arch, expected in targets.items():
        commands = subprocess.check_output(["otool", "-arch", arch, "-l", binary], text=True)
        match = re.search(r"cmd LC_(?:BUILD_VERSION|VERSION_MIN_MACOSX)\n[^\n]*\n(?:\s*platform [^\n]+\n)?\s*(?:minos|version) ([\d.]+)", commands)
        if not match:
            sys.exit(f"{binary}: missing macOS deployment target for {arch}")
        actual = match.group(1)
        if (exact and actual != expected) or tuple(map(int, actual.split("."))) > tuple(map(int, expected.split("."))):
            sys.exit(f"{binary}: {arch} minimum {actual}, expected {expected}")
        print(f"{binary.name}: {arch} macOS {actual}")


for name in ("cooViewer", "cooViewerPreview", "cooViewerThumbnail"):
    bundle = app if name == "cooViewer" else app / "Contents/PlugIns" / (name + ".appex")
    minimum = "10.14" if bundle == app else "10.15"
    info = plistlib.loads((bundle / "Contents/Info.plist").read_bytes())
    if info["LSMinimumSystemVersion"] != minimum:
        sys.exit(f"{name}: LSMinimumSystemVersion must be {minimum}")
    targets = {"x86_64": minimum, "arm64": "11.0"}
    check_binary(bundle / "Contents/MacOS" / info["CFBundleExecutable"], targets, exact=True)
    for framework in (bundle / "Contents/Frameworks").glob("*.framework"):
        check_binary(framework / framework.stem, targets)

# Mojave versions before 10.14.4 need the bundled Swift runtime.
runtime = app / "Contents/Frameworks"
if not (runtime / "libswiftCore.dylib").is_file():
    sys.exit("Missing Swift runtime for macOS 10.14")
for library in runtime.glob("libswift*.dylib"):
    check_binary(library, {"x86_64": "10.14"})
