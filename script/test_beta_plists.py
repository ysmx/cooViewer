"""Exercise the Xcode build phase without changing this worktree's counter."""
from concurrent.futures import ThreadPoolExecutor
import os
from pathlib import Path
import plistlib
import subprocess
import sys
import tempfile
import unittest


class BetaVersionTests(unittest.TestCase):
    def setUp(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.root = Path(directory.name)
        self.inputs = [self.root / f"{name}.plist" for name in ("app", "thumbnail", "preview")]

    def templates(self, version):
        for source in self.inputs:
            source.write_bytes(plistlib.dumps(dict(CFBundleName=source.stem,
                CFBundleShortVersionString=version, CFBundleVersion=version)))

    def build(self, name):
        env = dict(os.environ, SRCROOT=str(self.root))
        for i, source in enumerate(self.inputs):
            env[f"SCRIPT_INPUT_FILE_{i + 1}"] = str(source)
            env[f"SCRIPT_OUTPUT_FILE_{i}"] = str(self.root / str(name) / source.name)
        subprocess.run([sys.executable, Path(__file__).with_name("generate_beta_plists.py")],
                       env=env, check=True, capture_output=True)
        versions = set()
        for i, source in enumerate(self.inputs):
            info = plistlib.loads(Path(env[f"SCRIPT_OUTPUT_FILE_{i}"]).read_bytes())
            self.assertEqual(info["CFBundleName"], source.stem)
            versions.update((info["CFBundleShortVersionString"], info["CFBundleVersion"]))
        self.assertEqual(len(versions), 1)
        return versions.pop()

    def test_rebuild_and_new_series(self):
        self.templates("1.8.4b1")
        originals = [path.read_bytes() for path in self.inputs]
        self.assertEqual(self.build("Release"), "1.8.4b1")
        self.assertEqual(self.build("Release"), "1.8.4b2")
        self.assertEqual(self.build("Development"), "1.8.4b3")
        self.assertEqual([path.read_bytes() for path in self.inputs], originals)
        self.templates("1.8.5b1")
        self.assertEqual(self.build("Release"), "1.8.5b1")

    def test_continue_existing_beta_series(self):
        self.templates("1.8.3b49")
        self.assertEqual(self.build("Release"), "1.8.3b49")
        self.assertEqual(self.build("Development"), "1.8.3b50")
        self.templates("1.8.3b53")
        self.assertEqual(self.build("Release"), "1.8.3b53")
        self.templates("1.8.3")
        self.assertEqual(self.build("Release"), "1.8.3")

    def test_concurrent_build_roots(self):
        self.templates("1.8.4b1")
        with ThreadPoolExecutor(max_workers=4) as pool:
            self.assertCountEqual(pool.map(self.build, range(8)), [f"1.8.4b{i}" for i in range(1, 9)])

    def test_release_is_stable(self):
        self.templates("1.8.4")
        self.assertEqual(self.build("Release"), "1.8.4")
        self.assertEqual(self.build("Release"), "1.8.4")
        self.assertFalse((self.root / ".beta-builds").exists())

    def test_mismatch_does_not_consume_a_number(self):
        self.templates("1.8.4b1")
        info = plistlib.loads(self.inputs[2].read_bytes())
        info["CFBundleVersion"] = "1.8.3b1"
        self.inputs[2].write_bytes(plistlib.dumps(info))
        with self.assertRaises(subprocess.CalledProcessError):
            self.build("Release")
        self.templates("1.8.4b1")
        self.assertEqual(self.build("Release"), "1.8.4b1")


if __name__ == "__main__":
    unittest.main()
