# Rocky and AlmaLinux Pi SD preparation

Adapted the two existing 10.3 SD preparation scripts and their focused tests from the laptop repository into this public Pi utility repository. The README explains the username prompt, optional password-based SSH, first-boot steps, and current verification limits. SELinux handling and the AlmaLinux factory-user SSH restriction are retained; the selected username is used for account and SSH configuration.

Validation: Bash syntax checks, focused Python tests, username and SSH staging checks, and Git diff checks. The original fixed-user Rocky script completed on one card; the public username-selectable versions and first-boot SSH remain unverified. This security-sensitive addition requires human review and is not auto-merged. Rollback is a repository revert.

## 2026-12-15 — Run Pi preparation regression tests and Bash syntax checks

Four Python tests and Bash syntax checks passed locally. CI runs these checks without provisioning any device.

The pull request carries the signed change and hosted check results. Revert the merged change to restore the previous behavior.

## 2026-12-28 — Automatic card preparation

The two standalone scripts now identify a single matching removable card when
called without arguments. This mode requests password SSH for the prompted
username. Explicit partition selection keeps the previous opt-in behavior.
Both scripts refresh SELinux labels after account changes and unmount the
matching boot and root filesystems after successful preparation.

Six regression tests passed, including simulated card selection, unmount
order and busy boot handling. Both scripts passed Bash syntax and ShellCheck
at warning severity. Physical card preparation and first-boot SSH still need
verification. Review the SSH default before merging. Reverting this change
restores the previous scripts for future runs.

## 2026-12-28 — Onboard Ethernet recovery

NetworkManager's server defaults can suppress automatic wired profiles after
an update. Both preparation scripts now stage a persistent DHCP profile for
`end0` offline. The repair-only path bypasses account and SSH setup. Existing
wired profiles take precedence. To reverse a new profile, remove only the
newly created `rocky-onboard.nmconnection` or `almalinux-onboard.nmconnection`
from the card's `/etc/NetworkManager/system-connections/` while offline.

Validation covers automatic selection, repeat runs and existing static
profiles. A physical boot and DHCP lease renewal remain unverified.
