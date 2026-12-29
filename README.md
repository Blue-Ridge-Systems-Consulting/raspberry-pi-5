<p align="center">
  <img src="assets/blue-ridge-systems-consulting-logo.svg" alt="Blue Ridge Systems Consulting Logo" width="360" />
</p>

# Raspberry Pi 5 Utility Scripts

Practical Raspberry Pi 5 scripts for small infrastructure boxes, homelab hosts, exit-node VMs, and lightweight Linux maintenance.

This repo is built around a simple idea: keep the Pi useful, predictable, and low-drama. No giant orchestration stack. No mystery knobs. Just scripts that solve real little gremlins before they turn into late-night goblin hunts.

## Included Scripts

| Script | Purpose |
|---|---|
| [`malware-scanning/install-br-lite-malware-scan.sh`](malware-scanning/install-br-lite-malware-scan.sh) | Installs a lightweight YARA + Linux Malware Detect scanner with a systemd timer. |
| [`malware-scanning/uninstall-br-lite-malware-scan.sh`](malware-scanning/uninstall-br-lite-malware-scan.sh) | Removes the lightweight scanner, timer, logs, aliases, and optional leftovers. |
| [`scripts/rename-usb-nics-on-pi.sh`](scripts/rename-usb-nics-on-pi.sh) | Pins USB Ethernet adapters to stable names by MAC address so they survive reboot ordering changes. |
| [`scripts/rocky-10.3-pi-prep-sd.sh`](scripts/rocky-10.3-pi-prep-sd.sh) | Prepares a Rocky Linux 10.3 Pi SD card on a Fedora computer. |
| [`scripts/almalinux-10.3-pi-prep-sd.sh`](scripts/almalinux-10.3-pi-prep-sd.sh) | Prepares an AlmaLinux 10.3 Pi SD card on a Fedora computer. |

---

# Prepare a Rocky or AlmaLinux Pi SD Card

Run these scripts on a Fedora computer against the Linux root partition of a freshly flashed **10.3 aarch64** image. They prompt for a username and password, create or update that account, and add it to the `wheel` group for sudo. Usernames must start with a lowercase letter or underscore and contain only lowercase letters, digits, underscores, or hyphens (up to 31 characters). Existing accounts must have a login shell and UID 1000 or higher (excluding UID 65534); `root` and `almalinux` are reserved. AlmaLinux's factory `almalinux` account is blocked from SSH by its script.

Insert one flashed card and run the matching command. **Running without arguments requests SSH password login for the username you enter.**

```bash
sudo bash scripts/rocky-10.3-pi-prep-sd.sh
sudo bash scripts/almalinux-10.3-pi-prep-sd.sh
```

Automatic detection requires one removable ext4 root labeled `RPIROOT` for Rocky or `_/` alongside FAT `CIDATA` for AlmaLinux. Both scripts verify the distribution, version and architecture before account setup.

To skip the password SSH override, identify the Linux root with `lsblk -p -o NAME,SIZE,FSTYPE,LABEL,MOUNTPOINTS` and append its path to the command. Explicit selection also accepts `--password-ssh` after the path.

Wait for the unmount confirmation before removing the card. If unmounting fails, close open files and eject all card partitions manually.

The scripts stage configuration on the card; on first boot a service on the Pi completes SSH setup, including installing missing packages, generating host keys, and enabling SSH. That service needs network access if packages are missing.

### Restore Raspberry Pi onboard DHCP

Normal SD preparation now includes persistent DHCP for `end0`. On Fedora,
use Python 3, `nmcli --offline` and SELinux labeling tools. To repair an
existing 10.3 card without changing accounts or SSH, run the matching command.

```bash
sudo bash scripts/rocky-10.3-pi-prep-sd.sh --dhcp-only
sudo bash scripts/almalinux-10.3-pi-prep-sd.sh --dhcp-only
```

The scripts preserve existing connections and stop repair if a saved profile
may conflict. Wait for the unmount confirmation before removing the card.
Connect the onboard Ethernet port and check the router for its DHCP lease.

The original fixed-username Rocky script completed SD preparation on one card. These public, username-selectable versions, Rocky first-boot SSH, and AlmaLinux card preparation have not yet been tested end to end. Fedora may print SELinux regex-version warnings while reading the image's policy; check the script's final output for completion.

---

# Blue Ridge Lightweight Malware Scanner

`malware-scanning/install-br-lite-malware-scan.sh` installs a low-impact YARA + LMD scanner intended for Raspberry Pi and lightweight Linux hosts.

It is intentionally conservative. It scans high-signal host paths and avoids the heavy stuff that usually causes pain on small systems: containers, VM images, caches, media, archives, and large files.

## What It Does

The installer:

- Installs required packages using `dnf` or `apt-get`.
- Installs or updates Linux Malware Detect.
- Creates custom lightweight YARA rules.
- Writes the scanner to `/usr/local/sbin/br-lite-malware-scan.sh`.
- Creates a systemd service and timer.
- Runs automatically every 6 hours.
- Adds convenience aliases to the invoking user’s `.bashrc` when available.
- Runs an initial scan after install.

The scanner focuses on:

- `/tmp`
- `/var/tmp`
- `/dev/shm`
- `/usr/local/bin`
- `/usr/local/sbin`
- `/opt`
- `/home`

It skips common high-cost or noisy paths, including:

- Container storage
- Docker / Podman / containerd paths
- libvirt and VM paths
- VM disk images such as `.qcow2`, `.vmdk`, `.vdi`, `.iso`, `.img`, `.raw`
- Archives such as `.tar`, `.zip`, `.gz`, `.xz`, `.7z`
- Media files such as `.mp4`, `.mov`, `.mkv`, `.mp3`, `.flac`
- Files 25 MB or larger
- Older files outside the recent scan window

## Install

Clone the repo:

```bash
git clone https://github.com/owensreo/raspberry-pi-5.git
cd raspberry-pi-5
```

Run the installer:

```bash
chmod +x malware-scanning/install-br-lite-malware-scan.sh
sudo ./malware-scanning/install-br-lite-malware-scan.sh
```

Or run directly from GitHub:

```bash
curl -fsSL https://raw.githubusercontent.com/owensreo/raspberry-pi-5/main/malware-scanning/install-br-lite-malware-scan.sh -o install-br-lite-malware-scan.sh
chmod +x install-br-lite-malware-scan.sh
sudo ./install-br-lite-malware-scan.sh
```

## Check Status

```bash
sudo systemctl status br-lite-malware-scan.timer --no-pager
sudo systemctl status br-lite-malware-scan.service --no-pager
```

View the log:

```bash
sudo tail -n 160 /var/log/br-lite-malware-scan.log
```

If the installer added aliases to your shell profile, open a new shell or run `source ~/.bashrc`, then use:

```bash
malware-lite
lmd-reports
```

## Run a Manual Scan

```bash
sudo systemctl start br-lite-malware-scan.service
```

Then check the log:

```bash
sudo tail -n 160 /var/log/br-lite-malware-scan.log
```

## Uninstall

Default uninstall removes the known scanner files, systemd unit, timer, log, aliases, and LMD install paths:

```bash
chmod +x malware-scanning/uninstall-br-lite-malware-scan.sh
sudo ./malware-scanning/uninstall-br-lite-malware-scan.sh
```

Deep cleanup mode searches for old custom YARA/LMD scanner leftovers when service names are unknown:

```bash
sudo ./malware-scanning/uninstall-br-lite-malware-scan.sh --deep
```

Audit first without removing anything:

```bash
sudo ./malware-scanning/uninstall-br-lite-malware-scan.sh --deep --dry-run
```

Remove package-managed YARA too:

```bash
sudo ./malware-scanning/uninstall-br-lite-malware-scan.sh --deep --remove-yara
```

The uninstaller writes a report to:

```text
/root/br-lite-malware-uninstall-YYYY-MM-DD-HHMMSS.txt
```

## Notes and Limits

This is a lightweight host scanner, not a full EDR platform. It is meant to catch suspicious shell droppers, base64 execution patterns, miner strings, and common persistence behavior without beating up a Raspberry Pi.

For servers with high-risk exposure, public workloads, multi-user shell access, or compliance requirements, pair this with normal hardening: updates, firewall rules, SSH key hygiene, least privilege, backups, logging, and a real incident response plan.

---

# Stable USB NIC Names on Raspberry Pi

`rename-usb-nics-on-pi.sh` gives USB Ethernet adapters stable Linux interface names by MAC address.

This is useful when a Raspberry Pi has multiple USB Ethernet dongles and the kernel changes interface names after reboot. For example, a USB NIC that was `eth1` one day might become `eth2` or `enu1c2` after the next boot. If a VM is attached directly to that interface using libvirt/Cockpit/macvtap, the VM can bind to the wrong NIC or fail until manually fixed.

The fix: pin each USB NIC to a stable name such as `usb-lan-a`, `exit-node-a`, or `private-lan`.

## Inspect and name adapters

On Rocky Linux 10.3, AlmaLinux 10.3 or Fedora, use Bash, Python 3.9+, iproute,
sysfs and systemd with `udevadm verify`. Install `nmcli` and `virsh` for
NetworkManager and system libvirt inspection. Run from a local console.

```bash
sudo ./scripts/rename-usb-nics-on-pi.sh --list
sudo ./scripts/rename-usb-nics-on-pi.sh
```

The menu shows the current interface, permanent MAC when available, manufacturer
and model. Enter a name for each available adapter or press Enter to skip it.
Review the complete rules and enter **y** to install. Use short, unique names
like `usb-lan-a`. Avoid names the kernel may assign to another interface.

For an explicit mapping, substitute the MAC from the inventory. Preview first.
The second command installs immediately.

```bash
sudo ./scripts/rename-usb-nics-on-pi.sh --dry-run usb-lan-a=02:11:22:33:44:55
sudo ./scripts/rename-usb-nics-on-pi.sh usb-lan-a=02:11:22:33:44:55
```

Mappings are merged by MAC. The script refuses ambiguous assignments, unknown
rule formats and changes to interfaces with IP addresses, routes, upper devices,
active NetworkManager connections or detected running VM bindings. Even an
IPv6 link-local address protects an adapter. Plan downtime and use a separate
management path for an in-use adapter. No interface is brought down by the script.

Review printed profile and VM references for names you plan to change.
Missing tools produce warnings. Failed inspection commands stop the operation.
Check custom networking, session libvirt and indirect network definitions separately.
The script reloads udev rules only. After reviewing dependencies, reboot at a
convenient time and verify the MAC-to-name mapping with `ip -br link`.

## Roll back a naming change

```bash
sudo ./scripts/rename-usb-nics-on-pi.sh --dry-run --rollback
sudo ./scripts/rename-usb-nics-on-pi.sh --rollback
```

The last configuration is stored beside the rules in
`/etc/udev/rules.d/70-rename-usb-nics-on-pi.rules.bak`. An empty backup
represents first installation. Rollback swaps the mappings with that backup,
using USB-only rules even for legacy entries. The same interface protections
apply. If reloading fails, the script attempts to restore the previous files
and reload them. Resolve any reported errors before rebooting.

## Libvirt / Cockpit Note

If a VM uses a direct/macvtap NIC, update the VM NIC source once after the stable names exist.

For example, change the VM NIC source from:

```text
eth2
```

to:

```text
usb-lan-b
```

Then verify:

```bash
sudo virsh domiflist VM_NAME
sudo virsh list --all
```

The `macvtap0`, `macvtap1`, and similar numbers may still change between reboots. That is normal. The important part is that the VM’s `Source` stays pinned to the stable interface name.

---

## Branding

This repository includes Blue Ridge Systems Consulting branding assets. See [`BRANDING.md`](BRANDING.md) for logo and brand usage guidance.

---

## Security Audit

<a href="https://app.aikido.dev/audit-report/external/WUuAYeTGe5MdKOz7TJTyBMJl/request" target="_blank">
    <img src="https://app.aikido.dev/assets/badges/full-light-theme.svg" alt="Aikido Security Audit Report" height="40" />    
</a>

This repository is regularly scanned by **Aikido Security** to help identify potential security issues and support ongoing code quality improvements.

[![Nexus ARM](https://img.shields.io/badge/Optimized%20for-Raspberry%20Pi-C51A4A?style=for-the-badge&logo=raspberrypi&logoColor=white)](https://www.raspberrypi.com/)
