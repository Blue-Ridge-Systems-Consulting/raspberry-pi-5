# Rocky and AlmaLinux Pi SD preparation

Adapted the two existing 10.3 SD preparation scripts and their focused tests from the laptop repository into this public Pi utility repository. The README explains the username prompt, optional password-based SSH, first-boot steps, and current verification limits. SELinux handling and the AlmaLinux factory-user SSH restriction are retained; the selected username is used for account and SSH configuration.

Validation: Bash syntax checks, focused Python tests, username and SSH staging checks, and Git diff checks. The original fixed-user Rocky script completed on one card; the public username-selectable versions and first-boot SSH remain unverified. This security-sensitive addition requires human review and is not auto-merged. Rollback is a repository revert.

## 2026-12-15 — Run Pi preparation regression tests and Bash syntax checks

Four Python tests and Bash syntax checks passed locally. CI runs these checks without provisioning any device.

The pull request carries the signed change and hosted check results. Revert the merged change to restore the previous behavior.
