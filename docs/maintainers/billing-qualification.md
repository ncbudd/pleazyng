# Billing qualification runbook

Snapshot checked 2026-12-29 03:13 UTC against `main` at
`57bb3fbf11db4839d669a09769980b71b2524bbf`. Android Play sandbox QA used a
clean APK built from `238c47791193b344f49c482d8606ed50ebaac862`. Cloudflare
Worker tests passed on `efb90553a4127dc19092cd2bf33c703071b0e94c`; the later
`49452e3e2` commit changed no files under `server/cloudflare-billing`. The
Apple simulator candidate is source `6fb0d6281d6da667c7866d81fd7a5d0eafeb16f0`.
Recheck live state before any deployment, rollout or release action. No
password, recovery method, test group, track, license-tester
configuration, Cloudflare secret, or production rollout map was changed. On the
first successful test purchase, Play showed its optional “Require
authentication for purchases?” prompt; “No, thanks” was selected on the
emulator so sandbox testing could continue. That may set the purchase
authentication preference for that emulator; it was not changed again.

## Google Play

The authenticated Play Console app is `org.snapetech.pleazyng`. Its last
read-only console check was 2026-12-24; the shared Agent VM connection failed
on 2026-12-28, so the current console state was not rechecked. On 2026-12-24,
the console showed five one-time products. Each of the three developer tips
had an active `buy` purchase option, with the US prices shown below:

| Product | US price | Console state |
| --- | ---: | --- |
| `pleazyng_developer_tip_small` | $1.99 | Active |
| `pleazyng_developer_tip_medium` | $4.99 | Active |
| `pleazyng_developer_tip_large` | $9.99 | Active |
| `pleazyng_lifetime_unlock` | $2.99 | Active |
| `pleazyng_lifetime_gift` | Not checked | Active |

The tip descriptions say they are optional one-time developer tips and do not
unlock features. No Play test group, track or license-tester configuration was
created or changed. Google's docs say the Play publishing account is
automatically a license tester; a matching-package debug build can be
sideloaded and test payment methods avoid real charges. Confirm the account
shown in the purchase dialog before each test because Play selects the account
that downloaded the app when multiple accounts are present. See Google's
[billing test guide](https://developer.android.com/google/play/billing/test)
and [application licensing guide](https://support.google.com/googleplay/android-developer/answer/6062777).

The source-bound APK is `3.0.64` / version code `225`, package
`org.snapetech.pleazyng`, source `238c47791193b344f49c482d8606ed50ebaac862`
(clean checkout), SHA-256
`fd642f0927a019057ef8584822c7372972bb09b073998f8ffcb1b0b6337fcbcb`. The
headless AVDs were `PleazyngBillingPurchase_20261222` (`emulator-5570`) and
`PleazyngBillingRestoreFresh_20261228` (`emulator-5560`). After clearing app
data on the fresh target, Play ownership restored “Pleazyng unlocked for life”
and all three tip products loaded. The test card showed that the orders were
test orders and would not be charged.

On `emulator-5560`, Small (`$2.89`), Medium (`$6.99`) and Large (`$13.99`)
tips each reached Play’s successful result and Pleazyng’s “Thank you for
supporting Pleazyng” state. The first Small purchase briefly showed `Retry`;
the in-app verification retry completed successfully. Small was then purchased
again and succeeded, showing that the first purchase had been consumed and the
consumable remained purchasable. The app shows success only after the sandbox
Worker verifies the Play token and its provider consumes it. Product prices
are localized Play display prices; the console’s last read-only US base tiers
remain those in the table above.

The sanitized evidence bundle, including the source binding, APK, hashes,
restore screenshot, and cropped purchase-success screenshot, is on the
KSPLS0 NFS share at
`/mnt/datapool_lvm_media/.codex-tasks/pleazyng-billing-apfs-reclaim-20261229/android/`.
The APK and screenshots were read back and SHA-256 checked after copying. No
purchase token, order ID, email address, credential screenshot, test group,
track, or license-tester configuration is in the bundle.

## Cloudflare

Read-only Cloudflare API inspection on 2026-12-28 found:

- `pleazyng-billing-test` serves `pleazyng-billing-test.snape.tech`, with the
  `SandboxAccounts` Durable Object and `ACCOUNT_LIMIT` rate limiter. Its
  deployed version was `d4f5dd1a`; logs, traces, previews and workers.dev were
  off.
- `pleazyng-billing` serves `billing.pleazyng.app/*`, with the production
  `Accounts` and `Sandbox` Durable Objects. Its deployed version was
  `caf748bc`; logs, traces, previews and workers.dev were off.
- The sandbox `/health` endpoint returned HTTP 204 on 2026-12-29. On the
  current checkout, `node --test *.test.mjs` passed all 25 tests, including
  sandbox lifetime restore and verified Play tip consumption. `python3
  smoke.py` passed the public sandbox, session-storage and payment-gate checks.
  `python3 deploy-sandbox.py --dry-run` validated the sandbox-only upload plan;
  no deployment was performed.

Verifier and rollout secret values were not read or changed. The production
`BILLING_ROLLOUT` map cannot be recovered from Cloudflare; get the approved
current map from its secret record before any update. Preserve existing
purchases and gifts when adding `tips`. Do not use the isolated sandbox's
automatic tip capability as proof that production tips are enabled.

## Apple

Commit `b9a4107cc2070adc5cd58aca4b3575688f60ee0b` added simulator UI cases for
the trial, lifetime unlock and each tip. Both Apple harness suites passed 13
tests each (26 total) on this checkout:
`scripts/stores/test_run_apple_tip_storekit_localtest.py` and
`scripts/checks/test_apple_billing_sandbox_build.py` on candidate source
`6fb0d6281d6da667c7866d81fd7a5d0eafeb16f0`. They validate the local test
harness and sandbox build safeguards; they do not run Xcode or create StoreKit
transactions.

Apple billing workflow run `52348027387`, job `161908142263`, was still queued
on source `50a28bd3e1cb05c64f4128398f567dd3f82e9e7e`, with no steps started,
when it was cancelled. Fresh run `52435128104` targets source
`6fb0d6281d6da667c7866d81fd7a5d0eafeb16f0`. Its first 20 minutes were queued
without a job. At 03:13 UTC it has one queued job, `162215169058`, named
`Apple billing sandbox simulator build`, attempt 1, with the expected
run-scoped `gha-52435128104-apple-billing-sandbox` label. No runner is currently
active for that run, and no simulator build or transaction has started.

The authenticated CLI still receives HTTP 403 for public run reads although
the ordinary core quota reports over 4,600 requests remaining. The public
read-only Actions endpoints work. The queue controller and single-job launcher
now fall back to unauthenticated HTTPS GETs for this repository's exact run and
job paths after that rate-limit response. Runner-group inventory and JIT runner
configuration remain authenticated. The focused Apple JIT queue suite passes
49 tests, and the launcher passes `bash -n`. Continue run `52435128104`; do not
dispatch a duplicate.

The KSPLS0 export is live and restricted to the Mac Tailnet client. Its root is
owned by UID/GID `60020:60020` with mode `0700`. On the Mac, the export is
mounted at both `/Volumes/s` and `/Volumes/pleazyng-apple-jit-kspls0`, with
77 TiB free. Local APFS has 9.6 GiB free, above the runner's 4 GiB admission
floor. The strict SSH host-key route was verified, and the owner-only
`~/.config/pleazyng/apple-jit-ssh.env` file is now present for the controller.
An older exact-path cleanup on the KSPLD0 mount was previously blocked in NFS
I/O; that old path was not touched during this work and its current status has
not been rechecked.

When run, the Xcode `LOCALTEST` cases exercise the real app UI and local
StoreKit transactions. They do not qualify App Store Server verification or
Apple cross-device restore. Apple's documentation says a simulated device
cannot sign in to a Sandbox Apple Account; use a physical device for Apple's
server sandbox transaction. StoreKit Testing in Xcode uses local transaction
data and does not exercise App Store server flows. See Apple's [sandbox and
Xcode testing guide](https://developer.apple.com/documentation/storekit/testing-at-all-stages-of-development-with-xcode-and-the-sandbox)
and [StoreKit Testing limitations](https://developer.apple.com/documentation/storekit/testing-in-app-purchases-with-storekit-testing-in-xcode).
App Store product status and verifier permissions remain unverified in this
snapshot. No Apple Sandbox transaction or production rollout is claimed.

## Next gates

1. Provision queued job `162215169058` for run `52435128104` on the private Mac
   slot, then complete the headless iOS Simulator `LOCALTEST` cases and retain
   their evidence. Do not dispatch a duplicate while it is pending.
2. Keep Apple App Store Server verification and Apple cross-device restore
   marked unqualified: the current simulator `LOCALTEST` path uses local
   StoreKit transactions and does not exercise Apple's server sandbox.
3. Before production rollout, verify the existing rollout map through its
   approved secret record, confirm verifier grants, and preserve every active
   store capability while adding `tips` only for stores that passed their
   sandbox gates.
4. Release an app build only after its required store and Worker gates pass.

See the [billing handoff](../../server/cloudflare-billing/README.md) for the
product setup, sandbox procedures, rollout merge and rollback steps.
