# USB Ethernet naming on Raspberry Pi

## 2026-12-28 — Safer rule installation

The standalone utility now inventories USB Ethernet adapters and offers a
naming menu alongside explicit mappings. It rejects malformed input and
collisions, protects detected management and live VM interfaces, and reports
NetworkManager and system libvirt references for operator review.

The installer verifies proposed rules, preserves a one-step backup and
replaces files atomically. A reload failure triggers recovery. The utility
leaves reboot timing and any profile or VM edits to the operator.

## Verification and limits

All 13 repository tests passed locally, including seven USB NIC tests.
Bash syntax, ShellCheck and Git whitespace checks passed. Fedora's udevadm
verified the generated rules during a temporary installation. The laptop had
no USB Ethernet adapter. Tests simulated adapter discovery, dependencies,
rollback and reload failures. Physical Pi reboot, live VM connectivity and
Rocky Linux 10.3 and AlmaLinux 10.3 hardware runs remain unverified.

See the [operator guide](../../README.md#stable-usb-nic-names-on-raspberry-pi)
for preview and rollback commands. Reverting the code does not undo rules
already installed on a host.
