# PhoneStock implementation plan

Updated 2026-12-14. This plan tracks the remaining work after the self-hosted server and typed sync extension. See [IMPLEMENTATION_STATUS.md](IMPLEMENTATION_STATUS.md) for evidence and limitations.

## Priorities

1. **Produce and install mobile builds.** The branch `copilot/phone-stock-ci` is pushed to public repository `aymennab/Phone-Stock`. Download Android debug/release APK and release AAB artifacts once the corrected CI run succeeds, then verify signing compatibility before updating the installed app. Run the signed macOS IPA job with Apple signing configuration, upload it to App Store Connect, and test through TestFlight. The first Android job failed before compilation at SDK license setup; the corrected run was queued at last check.
2. **PostgreSQL verification on Windows or a usable container host.** Run Alembic revisions 0001–0004, concurrent sale tests, image upload/retrieval, and the backup restore test against a disposable PostgreSQL 17 instance. Current workspace's Docker CLI maps to Podman but its runtime directory is read-only.
3. **Finish typed sync correctness.** Verify sales, reservations, expenses, images, activity and device inspection snapshots in two real Drift databases. Add durable activity import for pre-existing local audit rows and safe deletion/tombstone behavior. Exercise retries after process kill and server restart.
4. **Legacy import.** Current client queues existing local devices, inspections, sales, reservations, expenses, and local image files once per installation/store. Validate a copy of each existing phone database first; expose import totals and a recoverable report for conflicts/missing files; handle local activity history.
5. **Business conflict review.** Run competing reservation/sale and same-expense edits across members. Ensure every conflict kind has a safe allowed resolution, all original rows remain, and confirmed versus pending sale labels are correct.
6. **Image recovery.** Verify large files, interrupted transfer, duplicate retry, primary/order metadata, corrupt local copy replacement, and offline camera/gallery retention. Exercise checksums on both Android and iOS.
7. **Operational recovery and release hardening.** Run Windows scripts, firewall/VPN, daily backup, isolated restore, and a recovery drill. Add pagination if warranted, persistent login rate limiting, TLS/certificate provisioning, migration backup enforcement, and English UI review.

## Dependencies

- PostgreSQL and Windows checks require the Dell running Windows 11, Docker Desktop, and test data distinct from production.
- Android/iOS image and secure-storage verification requires physical devices or emulators.
- Full multi-client scenario testing requires two independent app databases and two authorized member identities.
- Do not install a release build over a phone with valuable legacy data until that phone has a verified backup and its import results have been checked.
