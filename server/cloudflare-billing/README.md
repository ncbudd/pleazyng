# Pleazyng billing on Cloudflare

As of 2026-12-16, the `pleazyng-billing` Worker serves
`billing.pleazyng.app/*`. Its only public billing feature is the LG
Paymentwall sandbox. A SQLite-backed Durable Object stores random session IDs,
expiry times and test delivery flags. Sessions expire after ten minutes and
the next checkout prunes expired rows. The table holds at most 2,000 sessions.
No account, payment credential, entitlement or gift is stored here.

The test callback accepts only the configured Paymentwall source network
and a valid version 3 signature. Only positive test events for known,
unexpired sandbox sessions can change their delivery flag. Replays are
idempotent. The public health check reports Worker availability. Also test a
new sandbox checkout and poll its status to verify storage.

## Deploy and verify

1. Run `node --test worker.test.mjs` here with Node 24 and Go installed.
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

The Go service remains the reference for disabled features. Before enabling
live payments, gifts or accounts, implement and qualify persistent ownership,
recovery, revocation, store verification, account authentication and backup
on the chosen runtime. No configuration switch enables them on this Worker.
