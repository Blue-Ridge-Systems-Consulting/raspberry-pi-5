from pathlib import Path
import subprocess
import unittest

ROOT = Path(__file__).resolve().parents[2]


class UsernameTests(unittest.TestCase):
    def test_username_validation_in_both_scripts(self):
        for image in ('rocky', 'almalinux'):
            source = (ROOT / f'scripts/{image}-10.3-pi-prep-sd.sh').read_text()
            validation = source.split('IFS= read -r -p \'Username to create or update: \'', 1)[1]
            validation = validation.split('existing=$(awk', 1)[0]
            validation = validation[validation.index('[[ $username'):]
            for username, expected in (('alice', True), ('bob-2', True), ('root', False),
                                       ('almalinux', False), ('ALL', False),
                                       ('alice bad', False), ('a;id', False), ('', False)):
                with self.subTest(image=image, username=username):
                    shell = 'username=$1\ndie() { exit 1; }\n' + validation
                    result = subprocess.run(['bash', '-c', shell, 'test', username],
                                            capture_output=True)
                    self.assertEqual(result.returncode == 0, expected)
            self.assertIn('ExecStart=$helper $username ${2:-}', source)
            self.assertIn('sudo -l -U "$username"', source)
            self.assertIn("printf '%s ALL=(ALL:ALL) ALL\\n' \"$username\"", source)
            self.assertIn('"user=$username,host=localhost,addr=127.0.0.1"', source)


if __name__ == '__main__':
    unittest.main()
