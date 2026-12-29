# Pi SD preparation publication

## Objective
Share the existing Rocky and AlmaLinux 10.3 SD preparation scripts in this public repository.

## Existing behavior
The source scripts are maintained in owensreo/september-2026-nexus-laptop and create a fixed `ray` account, optionally enabling SSH password login. This repository has no SD preparation scripts.

## Proposed behavior
Adapt the source scripts to prompt for a validated username, carry it through account and first-boot SSH setup, and document prerequisites and verification limits.

## Constraints and security considerations
Preserve the existing SELinux, first-boot SSH and AlmaLinux factory-user protections while validating and propagating the chosen account name. No secrets or personal configuration values are added. This change requires human review and must not be auto-merged.

## Implementation milestones
- Copy source scripts and tests; document use and limitations.
- Validate syntax and tests, review the complete diff, and open a signed PR.

## Validation
Run shell syntax checks, focused Python tests, Git whitespace checks, and verify the username flows through generated configuration. The original fixed-user Rocky script completed card preparation previously; the username-selectable copies and first-boot SSH have not been verified end to end.

## Rollback considerations
Revert the PR to remove these files and documentation. The PR does not execute the scripts or change any existing Pi.

## Decisions made during implementation
Prompt for a validated username as requested. Reserved and system accounts are rejected; only the selected user receives the optional SSH override.

## Final outcome
Prepared for human review; publication does not establish first-boot functionality.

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
