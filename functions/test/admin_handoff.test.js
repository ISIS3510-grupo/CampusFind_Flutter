"use strict";

const test = require("node:test");
const assert = require("node:assert/strict");
const { createAdminHandoff } = require("../admin_handoff");

class HttpsError extends Error {
  constructor(code, message) { super(message); this.code = code; }
}

function fixture() {
  const docs = {
    "users/admin": { role: "admin" },
    "lostReports/report": { ownerUid: "student", category: "electronics", status: "reported" },
    "foundItems/item": { status: "available", donationStatus: "none" },
    "claims/claim": { reportId: "report", foundItemId: "item",
      claimantUid: "student", status: "pending" },
    "claims/competitor": { reportId: "report", foundItemId: "item",
      claimantUid: "student", status: "pending" },
  };
  const snapshot = (path) => ({ id: path.split("/").at(-1), ref: ref(path),
    exists: Boolean(docs[path]), data: () => docs[path] });
  const ref = (path) => ({ path, get: async () => snapshot(path) });
  const collection = (path) => ({ doc: (id) => ref(`${path}/${id}`),
    where: (field, op, value) => ({ path, field, value }) });
  const db = { collection, runTransaction: async (handler) => {
    const writes = [];
    const tx = {
      get: async (target) => target.field
        ? { docs: Object.keys(docs).filter((path) => path.startsWith(`${target.path}/`) &&
            docs[path][target.field] === target.value).map(snapshot) }
        : snapshot(target.path),
      update: (target, value) => writes.push(["update", target.path, value]),
      set: (target, value) => writes.push(["set", target.path, value]),
      create: (target, value) => writes.push(["create", target.path, value]),
    };
    const result = await handler(tx);
    for (const [type, path, value] of writes) {
      if (type === "create" && docs[path]) throw new Error("already exists");
      docs[path] = type === "update" ? { ...docs[path], ...value } : value;
    }
    return result;
  } };
  const handlers = createAdminHandoff({ db, HttpsError,
    auth: { getUser: async (uid) => ({ uid, email: "student@uniandes.edu.co",
      emailVerified: true }) },
    FieldValue: { serverTimestamp: () => "SERVER_TIMESTAMP" } });
  const request = (data, admin = true) => ({ data, auth: admin ? { uid: "admin",
    token: { email_verified: true, email: "admin@uniandes.edu.co" } } : null });
  const ids = { claimId: "claim", reportId: "report", foundItemId: "item" };
  return { docs, handlers, request, ids };
}

test("approval records found transition and preserves pending competitor", async () => {
  const { docs, handlers, request, ids } = fixture();
  const result = await handlers.reviewClaim(request({ ...ids, decision: "approved",
    ownershipVerified: true }));
  assert.equal(result.changed, true);
  assert.equal(docs["claims/claim"].status, "approved");
  assert.equal(docs["lostReports/report"].status, "found");
  assert.equal(docs["lostReports/report"].foundAt, "SERVER_TIMESTAMP");
  assert.equal(docs["reportStatusEvents/report_found"].toStatus, "found");
  assert.equal(docs["claims/competitor"].status, "pending");
});

test("delivery registers each stage, resolves competitors and is idempotent", async () => {
  const { docs, handlers, request, ids } = fixture();
  const input = request({ ...ids, ownershipVerified: true, physicalIdVerified: true });
  assert.equal((await handlers.deliverClaim(input)).changed, true);
  assert.equal(docs["lostReports/report"].status, "claimed");
  assert.equal(docs["foundItems/item"].status, "claimed");
  assert.equal(docs["claims/claim"].status, "delivered");
  assert.equal(docs["claims/competitor"].status, "rejected");
  for (const [status, field] of [["found", "foundAt"],
    ["ready_for_pickup", "readyForPickupAt"], ["claimed", "claimedAt"]]) {
    assert.equal(docs[`reportStatusEvents/report_${status}`].toStatus, status);
    assert.equal(docs["lostReports/report"][field], "SERVER_TIMESTAMP");
  }
  assert.equal((await handlers.deliverClaim(input)).changed, false);
  assert.equal((await handlers.closeReport(request(ids))).changed, true);
  assert.equal(docs["lostReports/report"].status, "closed");
  assert.equal(docs["lostReports/report"].closedAt, "SERVER_TIMESTAMP");
  assert.equal(docs["reportStatusEvents/report_closed"].toStatus, "closed");
});

test("rejection leaves report reported", async () => {
  const { docs, handlers, request, ids } = fixture();
  await handlers.reviewClaim(request({ ...ids, decision: "rejected" }));
  assert.equal(docs["claims/claim"].status, "rejected");
  assert.equal(docs["lostReports/report"].status, "reported");
  assert.equal(Object.keys(docs).filter((key) => key.startsWith("reportStatusEvents/" )).length, 0);
});

test("unauthorized, unchecked, conflicting and unavailable deliveries fail", async () => {
  const { docs, handlers, request, ids } = fixture();
  const input = { ...ids, ownershipVerified: true, physicalIdVerified: true };
  await assert.rejects(handlers.deliverClaim(request(input, false)), { code: "permission-denied" });
  await assert.rejects(handlers.deliverClaim(request({ ...input, physicalIdVerified: false })),
    { code: "failed-precondition" });
  docs["claims/competitor"].status = "approved";
  await assert.rejects(handlers.deliverClaim(request(input)), { code: "failed-precondition" });
  docs["claims/competitor"].status = "pending";
  docs["foundItems/item"].status = "donated";
  await assert.rejects(handlers.deliverClaim(request(input)), { code: "failed-precondition" });
});

test("walk-in verifies owner email, delivers atomically and is idempotent", async () => {
  const { docs, handlers, request, ids } = fixture();
  const input = { reportId: ids.reportId, foundItemId: ids.foundItemId,
    studentEmail: "student@uniandes.edu.co", ownershipVerified: true,
    physicalIdVerified: true };
  await assert.rejects(handlers.deliverWalkIn(request({ ...input,
    studentEmail: "other@uniandes.edu.co" })), { code: "failed-precondition" });
  assert.equal((await handlers.deliverWalkIn(request(input))).changed, true);
  assert.equal(docs["walkInDeliveries/report_item"].claimantUid, "student");
  assert.equal(docs["claims/claim"].status, "rejected");
  assert.equal(docs["lostReports/report"].status, "claimed");
  assert.equal((await handlers.deliverWalkIn(request(input))).changed, false);
});
