# A06 shared Firebase integration (pending deployment)

The shared Firebase source of truth is `ISIS3510-grupo/Proyecto/firebase`. It
was inspected remotely but is not checked out in this workspace. The local
handlers in `functions/admin_handoff.js` and exports in `functions/index.js`
target project `campusfind-26ac2` and region `us-east1`; they have **not** been
deployed. Copy these handlers and exports into the shared repository's
`firebase/functions` before deploying. Keep its existing functions and
analytics jobs intact.

The callable functions are `adminReviewClaim`, `adminDeliverClaim`,
`adminDeliverWalkIn`, and `adminCloseReport`. They check the verified Uniandes
token and `users/{uid}.role == admin` on the server. Transactions check fresh
claim, report, and item states. The client must never write delivery statuses.

## Required shared rule adjustment

The shared `firestore.rules` currently lets a student create a `claims` record
for a report they own even when that report is finalized or the found item is
claimed or donated. Add the following conditions to the existing
`match /claims/{claimId}` **create** rule, preserving its other checks and
`allow update, delete: if false`:

```firestore
&& claimId == request.resource.data.reportId + '_' + request.resource.data.foundItemId
&& getAfter(/databases/$(database)/documents/lostReports/$(request.resource.data.reportId))
   .data.status in ['reported', 'found', 'ready_for_pickup']
&& getAfter(/databases/$(database)/documents/foundItems/$(request.resource.data.foundItemId))
   .data.status == 'available'
&& getAfter(/databases/$(database)/documents/foundItems/$(request.resource.data.foundItemId))
   .data.get('donationStatus', 'none') != 'donated'
```

Keep `foundItemPrivate` and `claimPrivate` restricted. `walkInDeliveries`
should remain denied to all client reads and writes by the existing catch-all
rule; only the Admin SDK writes it. No client claim-update permission is needed.
Test the adjusted rules in the shared repository's emulator rule tests before
deployment. Deploying functions without these rule checks can permit late
pending claims after a delivery.

## Existing data contract

- `foundItemPrivate/{itemId}.privateCharacteristics` is the private item field.
- `reportStatusEvents/{reportId}_{toStatus}` contains `reportId`, `ownerUid`,
  `category`, `fromStatus`, `toStatus`, and server `occurredAt`.
- Reports move `reported → found → ready_for_pickup → claimed → closed`, with
  `statusChangedAt` and the corresponding stage timestamp set by the server.
- Claim status adds `approved`, `rejected`, and `delivered`. `resolvedAt` is
  server generated. Rejected claims leave report status unchanged.
- The existing hourly `claimVerifications` analytics job and BigQuery views
  remain unchanged. A06 displays an advisory comparison based on the same
  word-overlap thresholds; staff confirmation is still required.

After review, deploy the shared functions and rules together, then use
Firebase Emulator Suite with test admin and student accounts to verify claim
creation, rejection, competing claims, duplicate requests, walk-in delivery,
and status events. No production student data should be used for this test.
