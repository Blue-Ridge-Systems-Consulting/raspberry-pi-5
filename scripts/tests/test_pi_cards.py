from pathlib import Path
import subprocess
import unittest
import tempfile


class CardTests(unittest.TestCase):
    def setUp(self):
        self.scripts = Path(__file__).resolve().parents[1]

    def test_selection(self):
        for image, rows in (
            ('rocky', '/dev/sdb3 part 1 ext4 RPIROOT'),
            ('almalinux', '/dev/sdb1 /dev/sdb part 1 vfat CIDATA\n/dev/sdb2 /dev/sdb part 1 ext4 _/'),
        ):
            source = (self.scripts / f'{image}-10.3-pi-prep-sd.sh').read_text()
            selection = source[source.index('if (( $# == 0 ));'):source.index('(( dhcp_only )) || [[ -t 0 ]]')]
            harness = """
set -euo pipefail
die() { exit 1; }
lsblk() { echo "$inventory"; }
""" + source[source.index('dhcp_only=0'):source.index('(( EUID')] + selection + """
echo "$@"
"""
            for inventory, args, expected in (
                (rows, [], rows.splitlines()[-1].split()[0] + ' --password-ssh'),
                (rows, ['--dhcp-only'], rows.splitlines()[-1].split()[0]),
                ('', ['--dhcp-only', '/dev/manual'], '/dev/manual'),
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
""" + source[source.index('unmount_card()'):source.index('configure_dhcp()')] + 'unmount_card'
            for busy in (0, 1):
                with self.subTest(image=image, busy=busy):
                    result = subprocess.run(['bash', '-c', harness], capture_output=True, text=True,
                                            env={'label': label, 'busy': str(busy)})
                    self.assertEqual(result.returncode, busy)
                    mounts = [line for line in result.stdout.splitlines() if line.startswith('/')]
                    self.assertEqual(mounts, [f'/media/test/{label}', '/media/test/root'][:2-busy])

    def test_dhcp_preserves_existing_connections(self):
        for script in self.scripts.glob('*-10.3-pi-prep-sd.sh'):
            source = script.read_text()
            helper = source.split("<<'PY'\n", 1)[1].split('\nPY\n', 1)[0]
            with self.subTest(script=script.name), tempfile.TemporaryDirectory() as root:
                folder = Path(root) / 'etc/NetworkManager/system-connections'
                folder.mkdir(parents=True)
                profile = folder / 'existing.nmconnection'
                for method, status in [('manual', 1), ('auto', 0)]:
                    data = f'[connection]\ntype=ethernet\ninterface-name=end0\n[ipv4]\nmethod={method}\n'
                    profile.write_text(data)
                    result = subprocess.run(['python3', '-I', '-', root, '1'], input=helper,
                                            capture_output=True, text=True)
                    self.assertEqual(result.returncode, status, result.stderr)
                    self.assertEqual(profile.read_text(), data)
                    self.assertEqual(list(folder.iterdir()), [profile])
