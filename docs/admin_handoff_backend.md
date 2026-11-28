# A06/A09 Firebase handoff status

The latest local `functions/admin_handoff.js` and its tests were copied into a
separate checkout of `ISIS3510-grupo/Proyecto` at
`../campusfind_backend_prepare/firebase`. The shared `functions/index.js` now
exports `adminReviewClaim`, `adminDeliverClaim`, `adminDeliverWalkIn`, and
`adminCloseReport` in `us-east1` without replacing other functions.

With user approval, those four Node 22 callables and the reviewed Firestore
rules were selectively deployed to `campusfind-26ac2`. Read-only checks
confirmed all four function names and the live claim safeguard. The live
BigQuery `campusfind_analytics.bq_lost_reports` view excludes reports with
`origin = 'walk_in'`. No code was committed or pushed.

The deployed A06 and A09 workflows have **not** been exercised against test
accounts. The user requested skipping further testing for now. Do not claim
that production delivery succeeds until both flows have been tested with
controlled accounts and records.

## Contract

- Every callable checks a verified Uniandes token and the `users/{uid}`
  administrator profile.
- `adminDeliverClaim` validates the claim, report, and item in a Firestore
  transaction, updates lifecycle timestamps and `reportStatusEvents`, resolves
  competing claims, and is idempotent on retry.
- `adminDeliverWalkIn` accepts an available item ID and Uniandes email, even
  when no Firebase Auth student exists for that address. An active, verified
  student account with a matching profile may link one unambiguous existing
  report. Otherwise it creates an administrator-owned report marked
  `origin: walk_in` with `walkInRecipientEmail`, then records
  `walkInDeliveries/{itemId}`. Staff attest ownership and physical identity;
  no private-detail answer is needed. This revision was selectively deployed
  to `campusfind-26ac2` in `us-east1` after approval.
- Flutter invalidates the A05 item cache after a successful handoff.

## Validation before deployment

- Node 22 backend tests: 30 passed.
- Targeted Firestore claim rule emulator tests: 5 cases passed.
- All four exports loaded under Node 22.
- The full shared rules suite still fails at an existing unrelated
  `analytics/featureUsage` expectation. The targeted claim rules passed.
- `npm audit`: 10 existing transitive findings (1 high, 8 moderate, 1 low).
  No shared dependency was upgraded.
- The BigQuery view change passed a dry run. The live campus location view
  reads found items, so walk-in report creation does not affect it.

## App Check

The Flutter Android app activates the debug provider in development and Play
Integrity in release. The live Flutter Android app has Play Integrity
configured and one registered debug token. Firestore and Authentication App
Check enforcement remain off. The admin callables do not enable App Check
enforcement. App Check warnings and the earlier `NOT_FOUND` callable errors
were separate issues.

See the separate checkout's `firebase/ADMIN_HANDOFF_RELEASE.md` for the
controlled A06/A09 verification scenarios. No production student reports were
used during deployment preparation.
