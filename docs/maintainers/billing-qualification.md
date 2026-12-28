# Billing qualification runbook

Snapshot checked 2026-12-28 15:51 UTC against `main` at
`9104a12f362195420ab94927e972e27a4b9e2efe`. Worker and Apple harness tests
below ran against billing source `72a26652c31214af5c74aa39b6064350e96e7944`;
the intervening source changes are documentation and PS5-only. Recheck live
state before any deployment, rollout or release action. No account, store,
Cloudflare secret, license-test, track or rollout setting was changed.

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

An earlier task session reported a Play Sandbox trial on two emulators covering
lifetime purchase, all three tip products and restore on the second emulator.
The checkout has no immutable evidence bundle linked for that run; archive and
recheck the retained task output before using the result as release evidence.
The retained trial files are in private task-scoped NFS storage. The folder
contains two AVD configurations, an APK, screenshots and emulator logs. The
copy was verified with `rsync --checksum --dry-run`; it reported only
timestamp-metadata differences, with no content differences. No per-file
checksum manifest was saved. The retained APK's SHA-256 is
`baa997d1ca34ca2c13452a7cc7ed522c5f03bd9329cbe8f19ab97b7fad188d19`, but no
source SHA, build receipt, verified purchase/consume record or Worker response
record was retained. The local ADB host currently reports no attached devices.

## Cloudflare

Read-only Cloudflare API inspection on 2026-12-28 found:

- `pleazyng-billing-test` serves `pleazyng-billing-test.snape.tech`, with the
  `SandboxAccounts` Durable Object and `ACCOUNT_LIMIT` rate limiter. Its
  deployed version was `d4f5dd1a`; logs, traces, previews and workers.dev were
  off.
- `pleazyng-billing` serves `billing.pleazyng.app/*`, with the production
  `Accounts` and `Sandbox` Durable Objects. Its deployed version was
  `caf748bc`; logs, traces, previews and workers.dev were off.
- The sandbox `/health` endpoint returned HTTP 204. Against billing source
  `72a26652c31214af5c74aa39b6064350e96e7944`, `node --test *.test.mjs` passed
  all 25 tests, `python3 smoke.py` passed the public sandbox, session-storage
  and payment-gate checks, and
  `python3 deploy-sandbox.py --dry-run` validated the sandbox-only upload plan.

Verifier and rollout secret values were not read or changed. The production
`BILLING_ROLLOUT` map cannot be recovered from Cloudflare; get the approved
current map from its secret record before any update. Preserve existing
purchases and gifts when adding `tips`. Do not use the isolated sandbox's
automatic tip capability as proof that production tips are enabled.

## Apple

Commit `b9a4107cc2070adc5cd58aca4b3575688f60ee0b` added simulator UI cases for
the trial, lifetime unlock and each tip. Its Native static analysis run
`51687625747` passed. The Apple billing simulator workflow was not run: on
2026-12-28 the MacBook tailnet peer was offline and the broker's private Mac
capacity observation was expired. The MacBook tailnet peer did not answer at
15:43 UTC. A full release workflow, run `52328513387`, started at 15:41 UTC;
at 15:46 UTC it held both KSPLD0 Linux JIT slots, which cannot run Xcode. No
additional billing build was dispatched while those slots were occupied. The
The shared Agent VM MCP status check failed at 15:36 UTC and its screenshot
retry failed at 15:51 UTC, so no Play or App Store UI was opened or changed
that day.

At 15:36 UTC, KSPLD0 ADB showed no attached emulator. The two saved AVD states
remain available in private task storage. No source-bound Play purchase or
restore run was performed during this check.

On `72a26652c31214af5c74aa39b6064350e96e7944`, both Python harness suites
passed 13 tests each (26 total):
`scripts/stores/test_run_apple_tip_storekit_localtest.py` and
`scripts/checks/test_apple_billing_sandbox_build.py`. They validate the local
test harness and sandbox build safeguards; they do not run Xcode or create
StoreKit transactions.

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

1. Resolve the shared Agent VM MCP's SSH/session access on display `:11`.
   Recheck Play Console product availability and resume the two-emulator Play
   purchase/restore flow with the publishing account, a source-bound build and
   retained verification evidence; keep Google Groups and test tracks out of
   the flow.
2. When compatible private Mac capacity is available, run
   `.github/workflows/apple-billing-sandbox.yml` from current `main` and retain
   its LOCALTEST evidence attachments.
3. Keep Apple server verification and cross-device restore marked unqualified
   until a supported Apple Sandbox device flow is completed. The current
   simulator-only scope cannot perform that server sandbox transaction.
4. Before production rollout, verify the existing rollout map through its
   approved secret record, confirm verifier grants, and preserve every active
   store capability while adding `tips` only for stores that passed their
   sandbox gates.
5. Release an app build only after its required store and Worker gates pass.

See the [billing handoff](../../server/cloudflare-billing/README.md) for the
product setup, sandbox procedures, rollout merge and rollback steps.
