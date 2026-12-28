# USB Ethernet naming

## Objective
Make stable naming safe to preview, install and reverse on Pi hosts.

## Existing behavior
One command replaces all rules, including when a malformed MAC reaches the renderer.

## Proposed behavior
Inventory USB Ethernet, review dependencies, validate and atomically update managed mappings.

## Constraints
Preserve the standalone Bash entry point, positional pairs and dry runs. No live renames or reboots.

## Security considerations
Restrict rules to USB, reject collisions and protect routed, addressed, enslaved and in-use interfaces.

## Implementation milestones
Add discovery and checks, transactional installation, rollback, fixtures and operator instructions.

## Validation
Exercise simulated adapters, dependencies, conflicts and failure recovery. Verify generated rules with udevadm.

## Rollback considerations
Restore the previous rules under lock. Revert this PR to restore the previous utility.

## Decisions made during implementation
Keep Python standard library logic inside the downloadable script. Treat missing inspection tools explicitly.

## Final outcome
Implemented and validated locally with 13 passing tests and a real udevadm verification. Hardware reboot and live network behavior remain untested.
