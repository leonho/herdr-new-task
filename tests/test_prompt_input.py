import os
import pathlib
import pty
import select
import subprocess
import tempfile
import unittest


ROOT = pathlib.Path(__file__).resolve().parents[1]
PROMPT_INPUT = ROOT / "scripts" / "prompt-input.py"


class PromptInputTests(unittest.TestCase):
    def run_input(self, keys):
        master, slave = pty.openpty()
        with tempfile.TemporaryDirectory() as temp_dir:
            agent_output = pathlib.Path(temp_dir) / "agent"
            process = subprocess.Popen(
                [
                    "python3",
                    str(PROMPT_INPUT),
                    "--agent-output",
                    str(agent_output),
                ],
                stdin=slave,
                stdout=subprocess.PIPE,
                stderr=subprocess.PIPE,
            )
            os.close(slave)

            # Wait until raw mode is active before sending input to the pty.
            ready, _, _ = select.select([process.stderr], [], [], 2)
            self.assertTrue(ready, "prompt reader did not become ready")
            initial_ui = process.stderr.read(8)

            os.write(master, keys)
            stdout, remaining_ui = process.communicate(timeout=2)
            os.close(master)
            agent = agent_output.read_text() if agent_output.exists() else None
            return process.returncode, stdout, agent, initial_ui + remaining_ui

    def test_claude_is_the_default(self):
        status, prompt, agent, _ = self.run_input(b"ship it\r")

        self.assertEqual(status, 0)
        self.assertEqual(prompt, b"ship it")
        self.assertEqual(agent, "claude")

    def test_tab_cycles_through_agents_and_wraps(self):
        cases = ((1, "codex"), (2, "pi"), (3, "claude"))

        for tab_count, expected_agent in cases:
            with self.subTest(tab_count=tab_count):
                status, prompt, agent, _ = self.run_input(
                    (b"\t" * tab_count) + b"implement this\r"
                )
                self.assertEqual(status, 0)
                self.assertEqual(prompt, b"implement this")
                self.assertEqual(agent, expected_agent)

    def test_tab_in_bracketed_paste_is_prompt_content(self):
        status, prompt, agent, _ = self.run_input(
            b"\x1b[200~one\ttwo\x1b[201~\r"
        )

        self.assertEqual(status, 0)
        self.assertEqual(prompt, b"one\ttwo")
        self.assertEqual(agent, "claude")

    def test_cancel_does_not_write_agent(self):
        status, prompt, agent, _ = self.run_input(b"\t\x1b")

        self.assertEqual(status, 130)
        self.assertEqual(prompt, b"")
        self.assertIsNone(agent)

    def test_switch_redraws_one_indicator_and_preserves_prompt(self):
        status, prompt, agent, ui = self.run_input(b"before\tafter\r")

        latest_screen = ui.rsplit(b"\x1b[2J\x1b[H", 1)[1]
        self.assertEqual(status, 0)
        self.assertEqual(prompt, b"beforeafter")
        self.assertEqual(agent, "codex")
        self.assertEqual(latest_screen.count(b"Agent (tab to switch):"), 1)
        self.assertIn(b"\x1b[7m codex \x1b[0m", latest_screen)
        self.assertIn(b"beforeafter", latest_screen)


if __name__ == "__main__":
    unittest.main()
