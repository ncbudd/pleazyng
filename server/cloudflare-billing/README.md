# Pleazyng billing on Cloudflare

As of 2026-12-16, the `pleazyng-billing` Worker serves
`billing.pleazyng.app/*`. The LG Paymentwall sandbox stays separate from native store billing. A SQLite-backed Durable Object stores random session IDs,
expiry times and test delivery flags. Sessions expire after ten minutes and
the next checkout prunes expired rows. The table holds at most 2,000 sessions.
The sandbox table never stores accounts or production claims.

The test callback accepts only the configured Paymentwall source network
and a valid version 3 signature. Only positive test events for known,
unexpired sandbox sessions can change their delivery flag. Replays are
idempotent. The public health check reports Worker availability. Also test a
new sandbox checkout and poll its status to verify storage.

## Deploy and verify

1. Run `node --test *.test.mjs` here with Node 24 and Go installed.
   `go run render.go` renders the sandbox from the existing Go checkout
   template with placeholders. Keep its source and Worker tests in sync.
2. Provide `CLOUDFLARE_ACCOUNT_ID` and `CLOUDFLARE_ACCOUNT_API_TOKEN` via
   the deployment environment. Pipe the project key followed by the signing
   secret on two separate lines from the approved secret store into
   `python3 deploy.py` with Python requests installed. Disable shell tracing.
   Never place secrets in command arguments, source, logs or test fixtures.
   Use `--initial` only to create the SQLite class on the first upload.
   Uploads replace the script on any existing route. Keep previews and
   workers.dev disabled. Use the previous Worker version for code rollback.
3. Keep a proxied AAAA record at the discard address `100::`, a route
   for the entire hostname and fail-open disabled. No origin is required.
   Keep query logging off. Check Workers and Durable Objects usage alongside
   other applications sharing the free account. Exhaustion can interrupt
   checkouts and callbacks. No subscription upgrade is automatic.
4. Run `bash ../deploy/timeways-billing/check-ingress.sh` and `python3 smoke.py`. The latter fetches
   `/paymentwall/lg/sandbox`, reads the data-sandbox-uid attribute and requests
   `/paymentwall/lg/sandbox/status?uid=...`. Expect sandbox true and delivered
   false. An unsigned callback must fail, and entitlement must return 503.
   A provider-issued test transaction remains a separate release gate.

## Recovery and scope

The previous [Timeways installation](../../docs/maintainers/timeways-billing-handoff.md)
is cold standby. To revert, first verify its configuration and provider gates,
enable and start the billing socket and dedicated connector, verify tunnel
health and restore the proxied billing tunnel CNAME while the Worker route
still takes precedence. Only then remove the Worker route and repeat the
ingress and sandbox tests. Existing test sessions do not transfer.
Never start the old home connector for recovery.

## Native accounts and email gifts

This Worker owns only Pleazyng /account/v1/. Pipstead has moved to
snapetech-org/pipstead/server/cloudflare-billing. The cutover is complete. See that
repository's HANDOFF.md for route checks. Never transfer or delete the shared class.
Preserve `PIPSTEAD_APPLE`, `PIPSTEAD_PLAY`, `RESEND_KEY` and `GIFT_FROM` on
`pleazyng-billing`. Do not remove, replace, move or copy these bindings.
The dedicated Pipstead Worker receives independent credentials from the owner.
Keep the encrypted deployment secrets and the database signing seed intact.
Use the existing production script with `--keep-secrets --upgrade-v1` only
for the first migration from sandbox v1. Later uploads use `--keep-secrets`.
Do not restore a version without the Accounts class after this migration.

Use Worker secret bindings PLEAZYNG_APPLE and PLEAZYNG_PLAY. Each is a JSON object. Apple needs the In-App Purchase
private_key (PEM), issuer and keyId. Google needs client_email and private_key
from a purchase verification service account with consume permission for gifts.
Use distinct least-privilege keys, never release signing credentials.
Keep the store credentials separate from the rollout. Only after purchase,
refund, restore, deletion and account recovery checks, set the Worker secret
BILLING_ROLLOUT to a JSON map keyed by the exact store binding names. For
example, `{"PLEAZYNG_APPLE":"purchases"}` enables lifetime purchases on that
storefront. Legacy `"gifts"` mode still enables purchases and gifts after gift
qualification. Capability arrays can keep features independent, such as
`{"PLEAZYNG_APPLE":["tips"]}` or `{"PLEAZYNG_PLAY":["purchases","tips"]}`.
The `tips` capability verifies one-time consumables and does not issue access
grants. Gifts require RESEND_KEY (sending only, scoped to the sender domain) and
GIFT_FROM (verified sender). Replacing the map replaces all selections. Omitted
stores, malformed maps and unknown capabilities are disabled.
Never re-download or replace signing keys to change this map. Legacy flags
inside credential JSON do not enable sales. Rotate uploaded Google certificates
before their expiration dates in IAM. Verify their OAuth access before switching.
Turn gifts off before disabling a store so pending deliveries can finish.
Check provider acceptance and bounces. Do not log email links or receipts.

Lifetime access uses the store-localized price based on US$2.99. Use the app
name followed by _lifetime_unlock (non-consumable) or _lifetime_gift
(consumable). Create `pleazyng_developer_tip_small`,
`pleazyng_developer_tip_medium`, and `pleazyng_developer_tip_large` as
one-time consumables in App Store Connect and Play Console, with localized
titles and prices. Suggested US base tiers are $1.99, $4.99 and $9.99,
respectively. The app surfaces them in Settings under **Support
Pleazyng**, including for users who already have lifetime access. The sheet
states that tips do not unlock features. Google purchase verification needs
consume permission for tip SKUs as well as gifts. Test tips using the provider
sandbox before adding `tips` to a production rollout. Verify gift order IDs,
claim links, duplicate claims, retry after mail failure, refunds and offline
grant refresh separately. Only production transactions are accepted.
Do not enable live LG payments on these routes.

## Gift claim security

Recipients sign in only inside the installed app. In the lifetime account
screen, request a gift pairing code. Enter it on the HTTPS claim page from
the email. It is scoped to the app, store and current session. A newer code,
sign-out or session revocation invalidates it. Pairing expires after ten
minutes. The email link and pairing code are both needed. Neither is an
account password, a recovery code or a session credential. Do not send a
pairing code to support. Refresh access in the app after claiming.

The browser cannot call native account operations. The claim page removes
the link fragment from history immediately, uses a per-response CSP nonce,
and sends no credentials, referrers or third-party requests. Never enable
request-body collection or URL logging for this service. Preserve the
Worker's closed route on quota exhaustion. Keep live account and purchase
verification secrets out of previews and app signing workflows.
