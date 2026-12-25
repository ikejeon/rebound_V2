import os
import shutil
import subprocess
import tempfile
import unittest
from pathlib import Path

SCRIPT = Path(__file__).with_name("backup.sh")


class BackupTest(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.root = Path(folder.name)
        for name in ("scripts", "bin"):
            (self.root / name).mkdir()
        shutil.copy(SCRIPT, self.root / "scripts")
        docker = self.root / "bin" / "docker"
        docker.write_text("#!/bin/sh\necho dump\n")
        docker.chmod(0o755)

    def backup(self, output):
        path = f"{self.root / 'bin'}:{os.environ['PATH']}"
        command = [self.root / "scripts" / "backup.sh", output]
        environment = os.environ | {"PATH": path}
        return subprocess.run(command, env=environment, capture_output=True).returncode

    def test_creates_the_folder_on_a_fresh_copy(self):
        self.assertEqual(0, self.backup(".local/rebound-backup.dump"))
        self.assertEqual("dump\n", (self.root / ".local/rebound-backup.dump").read_text())

    def test_never_overwrites_a_backup(self):
        (self.root / "old.dump").write_text("old")
        self.assertNotEqual(0, self.backup("old.dump"))
        self.assertEqual("old", (self.root / "old.dump").read_text())


if __name__ == "__main__":
    unittest.main()
