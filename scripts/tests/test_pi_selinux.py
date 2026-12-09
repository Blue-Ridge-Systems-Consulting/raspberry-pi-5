import os
from pathlib import Path
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[2]


class PiSelinuxTest(unittest.TestCase):
    def test_image_policy_and_account_backups_are_selected(self):
        for name in ('rocky', 'almalinux'):
            with self.subTest(image=name), tempfile.TemporaryDirectory() as temp:
                root = Path(temp) / 'image'
                etc = root / 'etc'
                contexts = etc / 'selinux/targeted/contexts/files/file_contexts'
                contexts.parent.mkdir(parents=True)
                contexts.touch()
                policy = etc / 'selinux/targeted/policy'
                policy.mkdir(parents=True)
                (policy / 'policy.9').touch()
                (policy / 'policy.35').touch()
                for account in ('passwd', 'shadow', 'group', 'gshadow', 'shadow-'):
                    (etc / account).touch()
                (etc / 'subuid').symlink_to('/outside')
                script = (ROOT / f'scripts/{name}-10.3-pi-prep-sd.sh').read_text()
                start = script.index('contexts=$root/etc/selinux/')
                end = script.index('for cmd in openssl', start)
                section = script[start:end]
                harness = '''set -euo pipefail
root=$1
die() { echo "$*" >&2; exit 1; }
setfiles() { printf '%s\\n' "$@"; }
''' + section
                result = subprocess.run(['bash', '-c', harness, 'test', str(root)],
                                        capture_output=True, text=True, check=True)
                lines = result.stdout.splitlines()
                self.assertIn(str(policy / 'policy.35'), lines)
                self.assertIn(str(etc / 'shadow-'), lines)
                self.assertNotIn(str(etc / 'subuid'), lines)
                self.assertIn('-n', lines)
                self.assertIn('-c', lines)
                label = 'setfiles -F -c "$policy" -r "$root" "$contexts" "${account_paths[@]}"'
                self.assertLess(script.index(label), script.index('usermod --prefix'))
                self.assertIn('setfiles -F -c "$policy" -r "$root" "$contexts" "${label_paths[@]}"', script)


if __name__ == '__main__':
    unittest.main()
