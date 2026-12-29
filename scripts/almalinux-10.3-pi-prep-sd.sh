#!/usr/bin/env bash
# Run on Fedora against the Linux rootfs of a freshly flashed AlmaLinux Pi card.
# The CIDATA boot partition and its cloud-init settings are left untouched.
set -euo pipefail
set +x
export PATH=/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C
umask 077

die() { printf 'ERROR: %s\n' "$*" >&2; exit 1; }

usage() {
    printf 'Usage: sudo bash %s [ /dev/SD_ROOT_PARTITION [--password-ssh] ]\n' "${0##*/}"
    printf 'Normal setup also configures persistent onboard DHCP (end0).\n'
    printf 'For DHCP repair only: sudo bash %s --dhcp-only [ /dev/SD_ROOT_PARTITION ]\n' "${0##*/}"
    printf 'With no arguments, detect one removable AlmaLinux Pi card and enable password SSH for the selected user only.\n'
    printf 'With an explicit partition, add --password-ssh to request password SSH for the selected user.\n'
}

if [[ ${1:-} == -h || ${1:-} == --help ]]; then usage; exit 0; fi
dhcp_only=0
if [[ ${1:-} == --dhcp-only ]]; then
    dhcp_only=1
    shift
    (( $# <= 1 )) || { usage >&2; exit 2; }
fi
(( $# <= 2 )) || { usage >&2; exit 2; }
[[ -z ${2:-} || $2 == --password-ssh ]] || { usage >&2; exit 2; }
(( EUID == 0 )) || die "Run on Fedora using sudo."

if (( $# == 0 )); then
    candidates=$(lsblk -nrpo NAME,PKNAME,TYPE,RM,FSTYPE,LABEL |
        awk '$3=="part" && $4=="1" {
            if ($5=="vfat" && $6=="CIDATA") boot[$2]=1
            if ($5=="ext4" && $6=="_/") parent[$1]=$2
        } END {
            for (part in parent) if (boot[parent[part]]) print part
        }') ||
        die "Could not inspect removable drives."
    [[ -n $candidates ]] || die "No removable AlmaLinux Pi card found. Insert the flashed card and retry."
    if [[ $candidates == *$'\n'* ]]; then
        printf 'Matching partitions:\n%s\n' "$candidates" >&2
        die "Multiple cards found. Leave only the intended card connected and retry."
    fi
    if (( dhcp_only )); then
        set -- "$candidates"
        printf 'Detected %s. Repairing onboard DHCP only.\n' "$1"
    else
        set -- "$candidates" --password-ssh
        printf 'Detected %s. Requesting password SSH for the selected user only.\n' "$1"
    fi
fi
(( dhcp_only )) || [[ -t 0 ]] || die "Run directly in a terminal so you can enter the password."

part=$(realpath -e -- "$1") || die "Device not found: $1"
[[ -b $part ]] || die "$part is not a block device."
[[ $(lsblk -dnro TYPE -- "$part") == part ]] || die "Pass the root partition, not the whole disk."
devno=$(lsblk -dnro MAJ:MIN -- "$part")
[[ $devno =~ ^[0-9]+:[0-9]+$ ]] || die "Could not identify the partition."
[[ $devno != "$(findmnt -nro MAJ:MIN -T /)" ]] || die "That is the running system's root partition."
[[ $(lsblk -dnro RO -- "$part") == 0 ]] || die "$part is read-only at the device level. Check the SD adapter lock."

unit=almalinux-pi-complete-ssh.service
helper=/usr/local/sbin/almalinux-pi-complete-ssh
root=
own_mount=0
temp_mount=0
restore_opts=
cleanup() {
    rc=$?
    trap - EXIT
    if (( own_mount )); then
        if ! umount -- "$root"; then
            printf 'Could not unmount %s. Close any open files, then run sudo umount %q before pulling the card.\n' "$root" "$root" >&2
            exit 1
        fi
    elif [[ -n $restore_opts ]]; then
        if ! mount -o "remount,$restore_opts" -- "$part" "$root"; then
            printf 'Could not restore the read-only mount. Eject the card before unplugging it.\n' >&2
            rc=1
        fi
    fi
    if (( temp_mount )); then rmdir -- "$root" || rc=1; fi
    exit "$rc"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

# Reuse Fedora's existing mount when there is exactly one full-volume mount.
mapfile -t mounted < <(awk -v dev="$devno" '$3==dev { print $4, $5, $6 }' /proc/self/mountinfo)
(( ${#mounted[@]} <= 1 )) || die "The partition is mounted in multiple places. Unmount those and rerun."
if (( ${#mounted[@]} )); then
    read -r subpath encoded original_opts <<< "${mounted[0]}"
    [[ $subpath == / ]] || die "The existing mount is not the whole partition. Unmount it and rerun."
    printf -v root '%b' "$encoded"
    [[ $root != / && $root != /boot && $root != /boot/efi && $root != /home ]] ||
        die "Refusing to edit a partition mounted in a system location."
    printf 'Checking existing mount %s\n' "$root"
else
    root=$(mktemp -d /run/almalinux-pi-sd.XXXXXXXX)
    temp_mount=1
    printf 'Mounting %s at %s to identify the image\n' "$part" "$root"
    mount -o ro,nosuid,nodev,noexec -- "$part" "$root" || die "Could not mount the partition."
    own_mount=1
    original_opts=ro,nosuid,nodev,noexec
fi

[[ -d $root/etc && ! -L $root/etc && -d $root/usr && ! -L $root/usr ]] ||
    die "This is not the Linux root partition."
release=$root/usr/lib/os-release
[[ -f $release && ! -L $release ]] &&
    grep -Eq '^ID="?almalinux"?$' "$release" &&
    grep -Eq '^VERSION_ID="?10\.3"?$' "$release" ||
    die "The selected partition does not contain AlmaLinux 10.3."
# AArch64 ELF machine number 183, stored little-endian.
read -r machine_lo machine_hi < <(od -An -t u1 -j 18 -N 2 -- "$root/usr/bin/bash") ||
    die "Could not read the image architecture."
[[ $machine_lo == 183 && $machine_hi == 0 ]] || die "This is not a AlmaLinux aarch64 image."

make_writable() {
    [[ $(findmnt -nro MAJ:MIN -M "$root") == "$devno" ]] || die "Root mount changed."
    case ",$original_opts," in
        *,ro,*)
            rw_opts=$(printf '%s' "$original_opts" | sed -E 's/(^|,)ro(,|$)/\1rw\2/')
            if ! mount -o "remount,$rw_opts" -- "$part" "$root"; then
                die "Could not mount the card read/write. Check the lock tab or filesystem before retrying."
            fi
            if (( ! own_mount )); then restore_opts=$original_opts; fi
            ;;
    esac
    [[ ,$(findmnt -nro OPTIONS -M "$root"), == *,rw,* ]] || die "The partition is not mounted read/write."
}

# Unmount only the CIDATA sibling of the selected root, never a host boot volume.
unmount_card() {
    local disk layout boot_dev boot_path
    local -a boot_devices boot_mounts
    disk=$(lsblk -dnro PKNAME -- "$part") || die "Could not identify the card."
    [[ -n $disk ]] || die "Missing parent disk for $part."
    layout=$(lsblk -nro TYPE,MAJ:MIN,FSTYPE,LABEL -- "/dev/$disk") ||
        die "Could not inspect the card partitions."
    mapfile -t boot_devices < <(awk '$1=="part" && $3=="vfat" && $4=="CIDATA" {print $2}' <<< "$layout")
    (( ${#boot_devices[@]} <= 1 )) || die "Multiple CIDATA partitions. Unmount the card manually."
    if (( ${#boot_devices[@]} )); then
        boot_dev=${boot_devices[0]}
        mapfile -t boot_mounts < <(awk -v dev="$boot_dev" '$3==dev {print $5}' /proc/self/mountinfo)
        (( ${#boot_mounts[@]} <= 1 )) || die "Multiple CIDATA mounts. Unmount the card manually."
        if (( ${#boot_mounts[@]} )); then
            printf -v boot_path '%b' "${boot_mounts[0]}"
            [[ $boot_path == /run/media/*/CIDATA || $boot_path == /media/*/CIDATA ]] ||
                die "Unexpected CIDATA mount at $boot_path. Unmount the card manually."
            [[ $(findmnt -nro MAJ:MIN -M "$boot_path") == "$boot_dev" ]] ||
                die "CIDATA mount changed. Do not remove the card yet."
            umount -- "$boot_path" || die "Could not unmount $boot_path. Do not remove the card yet."
        fi
    fi
    [[ $(findmnt -nro MAJ:MIN -M "$root") == "$devno" ]] ||
        die "Root mount changed. Do not remove the card yet."
    umount -- "$root" || die "Could not unmount $root. Do not remove the card yet."
    own_mount=0
    restore_opts=
    printf 'The SD card filesystems are unmounted.\n'
}

configure_dhcp() {
    # An explicit profile survives NetworkManager-config-server's no-auto-default=*.
    python3 -I - "$root" "$dhcp_only" <<'PY'
import configparser
import os
from pathlib import Path
import subprocess
import sys
import tempfile

root = Path(sys.argv[1])
repair = sys.argv[2] == '1'
directory = root / 'etc/NetworkManager/system-connections'
target = directory / 'almalinux-onboard.nmconnection'


def preserve(reason):
    print(reason + ' Preserving the existing network configuration.', file=sys.stderr)
    sys.exit(1 if repair else 0)


def inspect_profiles():
    for base in (directory, root / 'usr/lib/NetworkManager/system-connections'):
        if base.resolve() != base:
            sys.exit('Unexpected NetworkManager directory symlink.')
        if not base.exists():
            continue
        for path in base.iterdir():
            if path.is_symlink() or not path.is_file():
                preserve('Unexpected connection file.')
            if path.name.startswith('.') or path.name.endswith('~'):
                continue
            cfg = configparser.ConfigParser(interpolation=None, strict=False)
            try:
                cfg.read_string(path.read_text())
                conn = cfg['connection']
                kind = conn['type']
            except (ValueError, configparser.Error, KeyError):
                preserve('Could not classify a saved connection.')
            iface = conn.get('interface-name', '')
            if iface == 'end0' or path == target or (not iface and kind in ('ethernet', '802-3-ethernet')):
                if (iface == 'end0' and kind in ('ethernet', '802-3-ethernet')
                        and conn.getboolean('autoconnect', fallback=True)
                        and cfg.get('ipv4', 'method', fallback='') == 'auto'
                        and not conn.get('controller') and not conn.get('master')):
                    print('An automatic end0 DHCP profile already exists. Keeping it.')
                    sys.exit(0)
                preserve('A saved connection may already control end0.')


inspect_profiles()
if not directory.is_dir():
    sys.exit('Missing NetworkManager system-connections directory.')
data = subprocess.check_output([
    'nmcli', '--offline', 'connection', 'add', 'type', 'ethernet',
    'ifname', 'end0', 'con-name', 'almalinux-onboard', 'connection.autoconnect', 'yes',
    'ipv4.method', 'auto', 'ipv6.method', 'auto'])
with tempfile.TemporaryDirectory(dir=directory) as staging:
    pending = Path(staging) / target.name
    pending.write_bytes(data)
    pending.chmod(0o600)
    if os.geteuid() != 0:
        sys.exit('Root ownership required.')
    subprocess.run(['chcon', '--reference=' + str(directory), str(pending)], check=True)
    if b':NetworkManager_etc_rw_t:' not in os.getxattr(pending, 'security.selinux'):
        sys.exit('Unexpected SELinux label for NetworkManager profiles.')
    os.link(pending, target)
print('Installed persistent DHCP for onboard Ethernet (end0).')
PY
}

if (( dhcp_only )); then
    make_writable
    configure_dhcp
    sync -f "$root"
    unmount_card
    exit 0
fi

for file in passwd group shadow gshadow; do
    [[ -f $root/etc/$file && ! -L $root/etc/$file ]] || die "Missing or unexpected /etc/$file."
done
grep -q '^wheel:' "$root/etc/group" || die "The image does not have the wheel group."
IFS= read -r -p 'Username to create or update: ' username </dev/tty || die "Username entry cancelled."
[[ $username =~ ^[a-z_][a-z0-9_-]{0,30}$ && $username != root && $username != almalinux ]] ||
    die "Use a lowercase username (letters, numbers, underscores or hyphens); root and almalinux are reserved."
existing=$(awk -F: -v user="$username" '$1==user {print $3}' "$root/etc/passwd")
[[ -z $existing || ( $existing =~ ^[0-9]+$ && $existing -ge 1000 && $existing -ne 65534 ) ]] || die "An existing account must be a non-system account."
if [[ -n $existing ]]; then
    awk -F: -v user="$username" '$1==user && $7 !~ /\/(nologin|false)$/ {ok=1} END {exit !ok}' "$root/etc/passwd" ||
        die "The selected account does not have a login shell."
fi
[[ -n $existing || ( ! -e $root/home/$username && ! -L $root/home/$username ) ]] ||
    die "An unowned home directory already exists for $username."

# Refuse to proceed on a nonstock SSH layout that would ignore our drop-in.
sshd_main=$root/etc/ssh/sshd_config
if [[ -f $sshd_main ]]; then
    awk 'tolower($1)=="match" {exit} tolower($1)=="include" {
        for (i=2; i<=NF; i++)
            if ($i=="/etc/ssh/sshd_config.d/*.conf") {ok=1; exit}
    } END {exit !ok}' "$sshd_main" ||
        die "The image does not include /etc/ssh/sshd_config.d/*.conf globally."
fi

contexts=$root/etc/selinux/targeted/contexts/files/file_contexts
policy=
collect_account_paths() {
    local name file
    account_paths=()
    for name in passwd shadow group gshadow subuid subgid; do
        for file in "$root/etc/$name" "$root/etc/$name-"; do
            if [[ -e $file && ! -L $file ]]; then account_paths+=("$file"); fi
        done
    done
}
if [[ -r $contexts ]]; then
    command -v setfiles >/dev/null ||
        die "Install policycoreutils on Fedora first (sudo dnf install policycoreutils)."
    policy=$(find "$root/etc/selinux/targeted/policy" -maxdepth 1 -type f -name 'policy.[0-9]*' -print | sort -V | tail -n 1)
    [[ -n $policy && -r $policy ]] || die "The image's compiled SELinux policy is missing."
    collect_account_paths
    setfiles -n -c "$policy" -r "$root" "$contexts" "${account_paths[@]}" ||
        die "Could not validate the image's SELinux policy."
else
    grep -Eiq '^[[:space:]]*SELINUX=disabled[[:space:]]*$' "$root/etc/selinux/config" ||
        die "The image's SELinux labeling policy is missing."
fi
for cmd in openssl useradd usermod chpasswd systemctl; do
    command -v "$cmd" >/dev/null || die "Missing Fedora command: $cmd"
done

printf 'Verified AlmaLinux 10.3 aarch64 on %s.\n' "$part"
while true; do
    IFS= read -r -s -p "New password for $username: " pass </dev/tty || die "Password entry cancelled."
    printf '\n'
    IFS= read -r -s -p "Retype password for $username: " confirm </dev/tty || die "Password entry cancelled."
    printf '\n'
    if [[ -n $pass && $pass == "$confirm" ]]; then break; fi
    printf 'Passwords must be nonempty and match. Try again.\n' >&2
done
hash=$(printf '%s\n' "$pass" | openssl passwd -6 -stdin)
unset pass confirm
[[ $hash == '$6$'* ]] || die "Could not hash the password."

make_writable
configure_dhcp

if [[ -n $policy ]]; then
    setfiles -F -c "$policy" -r "$root" "$contexts" "${account_paths[@]}" ||
        die "Could not label the image's account files."
fi

if [[ -n $existing ]]; then
    usermod --prefix "$root" --append --groups wheel "$username"
else
    useradd --prefix "$root" --create-home --shell /bin/bash --groups wheel "$username"
fi
# Account tools can replace files with new inodes before chpasswd runs.
if [[ -n $policy ]]; then
    collect_account_paths
    setfiles -F -c "$policy" -r "$root" "$contexts" "${account_paths[@]}"
fi
printf '%s:%s\n' "$username" "$hash" | chpasswd --prefix "$root" --encrypted
[[ $(awk -F: -v user="$username" '$1==user {print $2}' "$root/etc/shadow") == "$hash" ]] ||
    die "Could not verify the password was written."
unset hash
user_gid=$(awk -F: -v user="$username" '$1==user {print $4}' "$root/etc/passwd")
awk -F: -v gid="$user_gid" -v user="$username" '$1=="wheel" && ($3==gid || index("," $4 ",", "," user ",")) {good=1} END {exit !good}' "$root/etc/group" ||
    die "Could not verify wheel membership."

# Alma's stock image has a console account with a known factory password.
# Deny its SSH login before the first boot, without changing its console login.
ssh_dir=$root/etc/ssh
drop_dir=$ssh_dir/sshd_config.d
drop_file=$drop_dir/00-almalinux-pi-prep.conf
label_ssh=$drop_file
if [[ ! -d $ssh_dir ]]; then
    label_ssh=$ssh_dir
elif [[ ! -d $drop_dir ]]; then
    label_ssh=$drop_dir
fi
install -d -m 0755 -- "$drop_dir"
drop_tmp=$(mktemp "$drop_dir/.pi-prep.XXXXXXXX")
{
    printf '# Managed by almalinux-10.3-pi-prep-sd.sh\nDenyUsers almalinux\n'
    if [[ ${2:-} == --password-ssh ]]; then
        printf '\nMatch User %s\n    PasswordAuthentication yes\n' "$username"
    fi
} > "$drop_tmp"
mv -fT -- "$drop_tmp" "$drop_file"

# The Pi runs this service natively, so no ARM executables run on Fedora.
install -d -m 0755 -- "$root/usr/local/sbin" "$root/etc/systemd/system"
cat > "$root$helper" <<'HELPER'
#!/usr/bin/env bash
set -euo pipefail
export PATH=/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C
username=${1:-}
[[ $username =~ ^[a-z_][a-z0-9_-]{0,30}$ && $username != root && $username != almalinux ]] || exit 1

missing=()
for pkg in sudo openssh-server; do
    if ! rpm -q "$pkg" >/dev/null; then missing+=("$pkg"); fi
done
if (( ${#missing[@]} )); then
    dnf -y install "${missing[@]}"
fi
# Normally AlmaLinux already lets wheel use sudo. If not, grant it to the selected user alone.
if ! sudo -l -U "$username" -u root -- /usr/bin/id -u >/dev/null; then
    rule=/etc/sudoers.d/90-almalinux-pi-"$username"
    printf '%s ALL=(ALL:ALL) ALL\n' "$username" | install -m 0440 /dev/stdin "$rule"
    restorecon "$rule"
    if ! visudo -c || ! sudo -l -U "$username" -u root -- /usr/bin/id -u >/dev/null; then
        rm -f -- "$rule"
        printf 'Could not grant sudo to %s.\n' "$username" >&2
        exit 1
    fi
fi

ssh-keygen -A
sshd -t
factory=$(sshd -T -C user=almalinux,host=localhost,addr=127.0.0.1)
if ! awk 'tolower($1)=="denyusers" {for(i=2;i<=NF;i++) if($i=="almalinux") ok=1} END {exit !ok}' <<< "$factory"; then
    printf 'Factory-user SSH block is missing from the effective SSH configuration.\n' >&2
    exit 1
fi
if [[ ${2:-} == --password-ssh ]]; then
    user_config=$(sshd -T -C "user=$username,host=localhost,addr=127.0.0.1")
    if ! grep -Fixq 'passwordauthentication yes' <<< "$user_config"; then
        printf 'SSH password authentication is not effective for %s. Check the SSH configuration.\n' "$username" >&2
        exit 1
    fi
fi

if systemctl is-active --quiet firewalld.service; then
    iface=$(ip route show default | awk 'NR==1 {for (i=1;i<NF;i++) if ($i=="dev") {print $(i+1); break}}')
    zone=
    if [[ -n $iface ]]; then
        zone=$(firewall-cmd --get-zone-of-interface="$iface" 2>/dev/null) || zone=
    fi
    if [[ -z $zone || $zone == 'no zone' ]]; then zone=$(firewall-cmd --get-default-zone); fi
    firewall-cmd --permanent --zone="$zone" --add-service=ssh
    firewall-cmd --zone="$zone" --add-service=ssh
fi
if systemctl is-active --quiet sshd.service; then
    systemctl reload sshd.service
fi
systemctl enable --now sshd.service
systemctl is-active --quiet sshd.service
systemctl disable almalinux-pi-complete-ssh.service
HELPER
chmod 0755 -- "$root$helper"

unit_path=$root/etc/systemd/system/$unit
cat > "$unit_path" <<UNIT
[Unit]
Description=Complete AlmaLinux Pi SSH setup staged from Fedora
Wants=network-online.target
After=multi-user.target network-online.target cloud-init.target cloud-final.service firewalld.service

[Service]
Type=oneshot
ExecStart=$helper $username ${2:-}

[Install]
WantedBy=multi-user.target
UNIT
chmod 0644 -- "$unit_path"

systemctl --root="$root" enable "$unit"
systemctl --root="$root" is-enabled --quiet "$unit"

if [[ -r $contexts ]]; then
    label_paths=("$label_ssh" "$root$helper" "$unit_path" "$root/etc/systemd/system/multi-user.target.wants/$unit")
    collect_account_paths
    label_paths+=("${account_paths[@]}")
    if [[ -z $existing ]]; then label_paths+=("$root/home/$username"); fi
    setfiles -F -c "$policy" -r "$root" "$contexts" "${label_paths[@]}"
fi
sync -f "$root"

printf '\nWritten to the SD card: %s, the new password hash, and wheel membership.\n' "$username"
printf 'The Pi finishes SSH setup after cloud-init and installs missing packages if needed.\n'
printf 'The factory almalinux account is blocked from SSH. Its console login is unchanged.\n'
if [[ ${2:-} == --password-ssh ]]; then
    printf 'SSH password login is requested only for %s. The root SSH policy is unchanged.\n' "$username"
else
    printf 'No SSH password override for %s was installed.\n' "$username"
fi

unmount_card
