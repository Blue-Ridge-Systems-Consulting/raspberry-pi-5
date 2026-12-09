from pathlib import Path
import subprocess
import tempfile
import unittest

SCRIPT = Path(__file__).resolve().parents[1] / 'rocky-10.3-pi-prep-sd.sh'


class RockySshStagingTest(unittest.TestCase):
    def test_password_dropin_is_staged_offline_only_when_requested(self):
        text = SCRIPT.read_text()
        start = text.index('# Stage Rocky SSH configuration on the card.')
        end = text.index('# The Pi runs this service natively', start)
        section = text[start:end]
        for flag in ('--password-ssh', ''):
            with self.subTest(flag=flag), tempfile.TemporaryDirectory() as temp:
                root = Path(temp)
                (root / 'etc/ssh').mkdir(parents=True)
                command = 'set -euo pipefail\nroot=$1\nusername=alice\n' + section
                subprocess.run(['bash', '-c', command, 'test', temp, flag], check=True)
                dropin = root / 'etc/ssh/sshd_config.d/00-rocky-pi-prep.conf'
                if flag:
                    self.assertIn('Match User alice\n    PasswordAuthentication yes', dropin.read_text())
                else:
                    self.assertFalse(dropin.exists())

    def test_first_boot_validates_prepared_configuration(self):
        text = SCRIPT.read_text()
        self.assertIn('sshd -T -C "user=$username,host=localhost,addr=127.0.0.1"', text)
        self.assertIn('SSH password authentication is not effective for %s', text)
        self.assertNotIn("# rocky-pi-sd-prep: ray password login", text)

if __name__ == '__main__':
    unittest.main()
