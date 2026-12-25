import re
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent


class RenderTest(unittest.TestCase):
    def test_a_sync_cannot_undo_the_emergency_switch(self):
        """Render's next sync replaces every value that render.yaml names."""
        blueprint = (ROOT / "render.yaml").read_text()
        self.assertNotIn("AI_ENABLED", re.findall(r"- key: (\w+)", blueprint))
        server = (ROOT / "backend/src/main/resources/application.yaml").read_text()
        self.assertIn("ai-enabled: ${AI_ENABLED:false}", server)


if __name__ == "__main__":
    unittest.main()
