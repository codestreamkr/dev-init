"""Exercise bootstrap control flow without installing software or using the network."""
import os
from pathlib import Path
import shlex
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]
SOURCE = (ROOT / 'scripts/macos/bootstrap.sh').read_text()
SOURCE = SOURCE.replace(
    'SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"',
    f'SCRIPT_DIR={shlex.quote(str(ROOT / "scripts/macos"))}',
).rsplit('main "$@"', 1)[0]


class BootstrapTests(unittest.TestCase):
    def run_shell(self, commands):
        with tempfile.TemporaryDirectory() as directory:
            env = dict(os.environ, HOME=directory)
            return subprocess.run(
                ['bash', '-c', SOURCE + '\n' + commands], env=env,
                text=True, capture_output=True,
            )

    def test_no_upgrade_reaches_bundle(self):
        result = self.run_shell('''
            brew() { printf '%s\\n' "$*"; }
            NO_UPGRADE=true
            run_brew_bundle
        ''')
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn('--no-upgrade', result.stdout)
        self.assertNotIn('\nupgrade\n', result.stdout)

    def test_default_updates_existing_packages_including_casks(self):
        result = self.run_shell('''
            brew() { printf '%s\\n' "$*"; }
            run_brew_bundle
        ''')
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn('upgrade --greedy', result.stdout)
        self.assertIn('bundle --file', result.stdout)
        self.assertNotIn('--no-upgrade', result.stdout)

    def test_node_path_persists_once_and_takes_precedence(self):
        result = self.run_shell('''
            brew() { echo /opt/homebrew/opt/node@24; }
            configure_node_lts
            configure_node_lts
            test "${PATH%%:*}" = /opt/homebrew/opt/node@24/bin
            test "$(grep -c 'node@24' "$HOME/.zprofile")" = 1
        ''')
        self.assertEqual(result.returncode, 0, result.stderr)


if __name__ == '__main__':
    unittest.main()
