from pathlib import Path
import subprocess
import unittest


class CardTests(unittest.TestCase):
    def setUp(self):
        self.scripts = Path(__file__).resolve().parents[1]

    def test_selection(self):
        for image, rows in (
            ('rocky', '/dev/sdb3 part 1 ext4 RPIROOT'),
            ('almalinux', '/dev/sdb1 /dev/sdb part 1 vfat CIDATA\n/dev/sdb2 /dev/sdb part 1 ext4 _/'),
        ):
            source = (self.scripts / f'{image}-10.3-pi-prep-sd.sh').read_text()
            selection = source[source.index('if (( $# == 0 ));'):source.index('[[ -t 0 ]]')]
            harness = """
set -euo pipefail
die() { exit 1; }
lsblk() { echo "$inventory"; }
""" + selection + """
echo "$@"
"""
            for inventory, args, expected in (
                (rows, [], rows.splitlines()[-1].split()[0] + ' --password-ssh'),
                ('', [], None),
                (rows.replace(' 1 ', ' 0 '), [], None),
                (rows + '\n' + rows.replace('sdb', 'sdc'), [], None),
                ('', ['/dev/manual'], '/dev/manual'),
            ):
                with self.subTest(image=image, inventory=inventory, args=args):
                    result = subprocess.run(['bash', '-c', harness, 'test', *args],
                                            env={'inventory': inventory}, capture_output=True, text=True)
                    self.assertEqual(result.returncode, int(expected is None))
                    if expected:
                        self.assertEqual(result.stdout.splitlines()[-1], expected)

    def test_unmount_order_and_busy_boot(self):
        for image, label in (('rocky', 'EFI'), ('almalinux', 'CIDATA')):
            source = (self.scripts / f'{image}-10.3-pi-prep-sd.sh').read_text()
            harness = """
set -euo pipefail
part=/dev/sdb2 root=/media/test/root devno=8:18
die() { exit 1; }
lsblk() {
    if [[ $1 == -dnro ]]; then echo sdb; else echo "part 8:17 vfat $label"; fi
}
awk() {
    if [[ $1 == -v ]]; then echo "/media/test/$label"; else command awk "$@"; fi
}
findmnt() { if [[ $4 == "$root" ]]; then echo "$devno"; else echo 8:17; fi; }
umount() { echo "$2"; [[ $busy == 0 ]]; }
""" + source[source.index('unmount_card()'):]
            for busy in (0, 1):
                with self.subTest(image=image, busy=busy):
                    result = subprocess.run(['bash', '-c', harness], capture_output=True, text=True,
                                            env={'label': label, 'busy': str(busy)})
                    self.assertEqual(result.returncode, busy)
                    mounts = [line for line in result.stdout.splitlines() if line.startswith('/')]
                    self.assertEqual(mounts, [f'/media/test/{label}', '/media/test/root'][:2-busy])
