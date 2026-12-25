"""Exercise first-run validation without any real network requests or installs."""
import hashlib
import importlib.util
from pathlib import Path
from tempfile import TemporaryDirectory
import unittest
from unittest.mock import patch

spec = importlib.util.spec_from_file_location("runtime", Path(__file__).resolve().parents[1] / "Packaging/runtime.py")
setup = importlib.util.module_from_spec(spec)
spec.loader.exec_module(setup)


class TestInstaller(unittest.TestCase):
    def setUp(self):
        folder = TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.root = Path(folder.name)
        self.dest = self.root / "model/weights/test"
        self.payload = b"artificial test fixture"
        patcher = patch.dict(setup.MANIFEST, files={"weights/test": hashlib.sha256(self.payload).hexdigest()})
        patcher.start()
        self.addCleanup(patcher.stop)

    @patch.object(setup.subprocess, "run")
    def test_verified_file_reused(self, run):
        def respond(cmd, **kwargs):
            self.assertIn(setup.MANIFEST["revision"], cmd[-3])
            Path(cmd[-1]).write_bytes(self.payload)
        run.side_effect = respond
        setup.weights(self.root, True)
        setup.weights(self.root, True)
        run.assert_called_once()
        self.assertEqual(self.dest.read_bytes(), self.payload)

    @patch.object(setup.subprocess, "run")
    def test_corrupt_transfer_cannot_replace_prior_file(self, run):
        self.dest.parent.mkdir(parents=True)
        self.dest.write_bytes(b"old")
        with self.assertRaises(SystemExit):
            setup.weights(self.root, True)
        self.assertEqual(self.dest.read_bytes(), b"old")
        self.assertEqual(list(self.dest.parent.iterdir()), [self.dest])

    @patch.object(setup.subprocess, "run")
    def test_verify_never_downloads(self, run):
        with self.assertRaises(SystemExit):
            setup.weights(self.root, False)
        run.assert_not_called()

    def test_traversal(self):
        with patch.dict(setup.MANIFEST, files={"../outside": "abc"}):
            with self.assertRaises(ValueError):
                setup.weights(self.root, True)


if __name__ == "__main__":
    unittest.main()
