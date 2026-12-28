import io
import json
from pathlib import Path
import subprocess
import tempfile
import unittest
from contextlib import redirect_stdout
from unittest.mock import patch

SCRIPT = Path(__file__).resolve().parents[1] / 'rename-usb-nics-on-pi.sh'
MAC = '02:00:00:00:00:0a'
OTHER = '02:00:00:00:00:0b'


class UsbNicTests(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name)
        self.rule = self.root / '70-usb.rules'
        self.backup = self.rule.with_suffix('.rules.bak')
        code = SCRIPT.read_text().split("<<'PYTHON'\n")[1].split('\nPYTHON\n')[0]
        self.ns = {'__name__': 'test'}
        exec(compile(code, str(SCRIPT), 'exec'), self.ns)
        self.ns.update(RULE=self.rule, NET=self.root, run=self.run_command)
        self.calls = []
        self.links = []
        self.routes = []
        self.output = io.StringIO()
        capture = redirect_stdout(self.output)
        capture.__enter__()
        self.addCleanup(capture.__exit__, None, None, None)

    def run_command(self, *args):
        self.calls.append(args)
        if args[0] == 'ip':
            return json.dumps(self.links if 'address' in args else self.routes)
        if args[0] == 'udevadm':
            return ''
        raise AssertionError(args)

    def adapter(self, name='eth1', mac=MAC, **fields):
        self.links.append(dict(ifname=name, address=mac, link_type='ether', **fields))
        device = self.root / name / 'device'
        device.mkdir(parents=True)
        (device / 'subsystem').symlink_to(self.root / 'usb')
        for key, value in [('idVendor', '1234'), ('idProduct', '5678'),
                           ('manufacturer', 'Vendor'), ('product', 'Adapter')]:
            (device / key).write_text(value)

    def invoke(self, *args):
        with patch('sys.argv', [str(SCRIPT), *args]), patch('os.geteuid', return_value=0), \
                patch('shutil.which', return_value=None):
            self.ns['main']()

    def test_entrypoint(self):
        self.assertIn('--rollback', subprocess.check_output([str(SCRIPT), '--help'], text=True))

    def test_inventory_and_dry_run(self):
        self.adapter()
        self.links.append(dict(ifname='end0', address=OTHER, link_type='ether'))
        self.invoke('--list')
        self.invoke('--dry-run', 'lan-a=' + MAC.upper())
        self.assertIn('Vendor', self.output.getvalue())
        self.assertIn('SUBSYSTEMS=="usb"', self.output.getvalue())
        self.assertFalse(self.rule.exists())
        self.assertFalse(any(cmd[0] == 'udevadm' for cmd in self.calls))
        for pair in ('lan-a=' + OTHER, 'end0=' + MAC):
            with self.assertRaises(ValueError):
                self.invoke(pair)

    def test_invalid_or_conflicting_pairs(self):
        self.adapter()
        self.adapter('eth2', OTHER)
        for pairs in [('lan=bad',), ('lan=ff:ff:ff:ff:ff:ff',), ('lo=' + MAC,),
                      ('a:b=' + MAC,), ('a=' + MAC, 'b=' + MAC.upper()),
                      ('a=' + MAC, 'a=' + OTHER)]:
            with self.subTest(pairs=pairs), self.assertRaises(ValueError):
                self.invoke(*pairs)
        self.assertFalse(self.rule.exists())

    def test_management_guard(self):
        self.adapter()
        for field, value in [('master', 'br0'), ('addr_info', [{}])]:
            self.links[0][field] = value
            with self.assertRaisesRegex(ValueError, 'Protected'):
                self.invoke('lan=' + MAC)
            del self.links[0][field]
        self.routes = [{'dev': 'eth1'}]
        with self.assertRaisesRegex(ValueError, 'Protected'):
            self.invoke('lan=' + MAC)

    def test_dependencies(self):
        def inspect(*args):
            if 'RUNNING' in args:
                return 'running'
            if 'UUID' in args:
                return 'profile'
            if 'connection.interface-name' in args:
                return 'eth1'
            if 'DEVICE,STATE' in args:
                return 'eth1:connected'
            if 'list' in args:
                return 'guest'
            return '<domain><devices><interface><source dev="eth2"/></interface></devices></domain>'
        self.ns['run'] = inspect
        busy = set()
        with patch('shutil.which', return_value='installed'):
            self.ns['dependencies']({MAC: 'eth1', OTHER: 'eth2'}, busy)
        self.assertEqual(busy, {'eth1', 'eth2'})
        self.assertIn('profile', self.output.getvalue())
        self.assertIn('guest', self.output.getvalue())

    def test_menu_and_rollback(self):
        self.adapter()
        with patch('sys.stdin.isatty', return_value=True), patch('builtins.input', side_effect=['lan', 'y']):
            self.invoke()
        first = self.rule.read_bytes()
        self.invoke('lan=' + MAC)
        self.assertEqual(self.backup.read_bytes(), b'')
        self.invoke('--rollback')
        self.assertFalse(self.rule.exists())
        self.invoke('--rollback')
        self.assertEqual(self.rule.read_bytes(), first)

    def test_preserve_and_recover(self):
        self.adapter()
        self.adapter('eth2', OTHER)
        self.invoke('lan=' + MAC)
        self.invoke('wan=' + OTHER)
        self.assertEqual(self.ns['parse'](self.rule.read_text()), {MAC: 'lan', OTHER: 'wan'})
        before = self.rule.read_bytes(), self.backup.read_bytes()
        for failure in ('verify', 'control'):
            def fail_once(*args):
                if failure in args:
                    self.ns['run'] = self.run_command
                    raise subprocess.CalledProcessError(1, args)
                return self.run_command(*args)
            self.ns['run'] = fail_once
            with self.assertRaises(subprocess.CalledProcessError):
                self.invoke('new=' + MAC)
            self.assertEqual((self.rule.read_bytes(), self.backup.read_bytes()), before)
        self.rule.write_text('# administrator rules')
        with self.assertRaises(ValueError):
            self.invoke('new=' + MAC)
