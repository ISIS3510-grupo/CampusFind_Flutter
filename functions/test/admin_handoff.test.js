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
    "users/student": { role: "student", email: "student@uniandes.edu.co" },
    "lostReports/report": { ownerUid: "student", category: "electronics", status: "reported" },
    "foundItems/item": { status: "available", donationStatus: "none",
      category: "electronics", title: "Calculator" },
    "matches/match": { reportId: "report", foundItemId: "item", ownerUid: "student" },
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
  const studentAccount = { uid: "student", email: "student@uniandes.edu.co",
    emailVerified: true, disabled: false };
  const handlers = createAdminHandoff({ db, HttpsError,
    auth: { getUserByEmail: async (email) => {
      if (email !== "student@uniandes.edu.co") {
        const error = new Error("User not found"); error.code = "auth/user-not-found";
        throw error;
      }
      return studentAccount;
    } },
    FieldValue: { serverTimestamp: () => "SERVER_TIMESTAMP" } });
  const request = (data, admin = true) => ({ data, auth: admin ? { uid: "admin",
    token: { email_verified: true, email: "admin@uniandes.edu.co" } } : null });
  const ids = { claimId: "claim", reportId: "report", foundItemId: "item" };
  return { docs, handlers, request, ids, studentAccount };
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

test("walk-in identifies student, reuses a matched report and is idempotent", async () => {
  const { docs, handlers, request, ids } = fixture();
  const input = { foundItemId: ids.foundItemId,
    studentEmail: "student@uniandes.edu.co",
    physicalIdVerified: true, ownershipVerified: true };
  assert.equal((await handlers.deliverWalkIn(request(input))).changed, true);
  assert.equal(docs["walkInDeliveries/item"].claimantUid, "student");
  assert.equal(docs["walkInDeliveries/item"].createdReport, false);
  assert.equal(docs["claims/claim"].status, "rejected");
  assert.equal(docs["lostReports/report"].status, "claimed");
  assert.equal((await handlers.deliverWalkIn(request(input))).changed, false);
  await assert.rejects(handlers.deliverWalkIn(request({ ...input,
    studentEmail: "other@uniandes.edu.co" })), { code: "failed-precondition" });
});

test("walk-in accepts an unregistered institutional email without creating an Auth user", async () => {
  const { docs, handlers, request } = fixture();
  const input = { foundItemId: "item",
    studentEmail: "new.student@uniandes.edu.co", physicalIdVerified: true,
    ownershipVerified: true };
  const result = await handlers.deliverWalkIn(request(input));
  assert.equal(result.createdReport, true);
  assert.equal(docs["lostReports/walkin_item"].ownerUid, "admin");
  assert.equal(docs["lostReports/walkin_item"].origin, "walk_in");
  assert.equal(docs["lostReports/walkin_item"].walkInRecipientEmail, input.studentEmail);
  assert.equal(docs["lostReports/walkin_item"].status, "claimed");
  assert.equal(docs["walkInDeliveries/item"].studentEmail, input.studentEmail);
  assert.equal(docs["walkInDeliveries/item"].claimantUid, undefined);
  assert.equal(docs["foundItems/item"].status, "claimed");
  assert.equal((await handlers.deliverWalkIn(request(input))).changed, false);
  for (const status of ["found", "ready_for_pickup", "claimed"]) {
    assert.equal(docs[`reportStatusEvents/walkin_item_${status}`].toStatus, status);
  }
});

test("walk-in creates a marked report when no existing match is unambiguous", async () => {
  const { docs, handlers, request } = fixture();
  delete docs["matches/match"];
  delete docs["claims/claim"];
  delete docs["claims/competitor"];
  const result = await handlers.deliverWalkIn(request({ foundItemId: "item",
    studentEmail: "student@uniandes.edu.co",
    physicalIdVerified: true, ownershipVerified: true }));
  assert.equal(result.reportId, "walkin_item");
  assert.equal(result.createdReport, true);
  assert.equal(docs["lostReports/walkin_item"].origin, "walk_in");
  assert.equal(docs["lostReports/walkin_item"].reportedAt, "SERVER_TIMESTAMP");
  assert.equal(docs["lostReports/walkin_item"].status, "claimed");
  for (const status of ["found", "ready_for_pickup", "claimed"]) {
    assert.equal(docs[`reportStatusEvents/walkin_item_${status}`].toStatus, status);
  }
  assert.equal(docs["foundItems/item"].status, "claimed");
});

test("walk-in preserves historical report timestamps", async () => {
  const { docs, handlers, request } = fixture();
  docs["lostReports/report"].status = "found";
  docs["lostReports/report"].reportedAt = "EARLIER_REPORT_TIME";
  docs["lostReports/report"].foundAt = "EARLIER_FOUND_TIME";
  await handlers.deliverWalkIn(request({ foundItemId: "item",
    studentEmail: "student@uniandes.edu.co",
    physicalIdVerified: true, ownershipVerified: true }));
  assert.equal(docs["lostReports/report"].reportedAt, "EARLIER_REPORT_TIME");
  assert.equal(docs["lostReports/report"].foundAt, "EARLIER_FOUND_TIME");
  assert.equal(docs["reportStatusEvents/report_ready_for_pickup"].fromStatus, "found");
  assert.equal(docs["reportStatusEvents/report_claimed"].fromStatus,
    "ready_for_pickup");
});

test("walk-in rejects ambiguous reports, invalid checks and unavailable items", async () => {
  const { docs, handlers, request } = fixture();
  const input = { foundItemId: "item", studentEmail: "student@uniandes.edu.co",
    physicalIdVerified: true, ownershipVerified: true };
  await assert.rejects(handlers.deliverWalkIn(request(input, false)),
    { code: "permission-denied" });
  await assert.rejects(handlers.deliverWalkIn(request({ ...input,
    physicalIdVerified: false })), { code: "failed-precondition" });
  await assert.rejects(handlers.deliverWalkIn(request({ ...input,
    ownershipVerified: false })), { code: "failed-precondition" });
  await assert.rejects(handlers.deliverWalkIn(request({ ...input,
    studentEmail: "invalid@example.com" })), { code: "invalid-argument" });
  docs["lostReports/other"] = { ownerUid: "student", category: "electronics",
    status: "reported" };
  docs["matches/other"] = { reportId: "other", foundItemId: "item",
    ownerUid: "student" };
  await assert.rejects(handlers.deliverWalkIn(request(input)),
    { code: "failed-precondition" });
  delete docs["matches/other"];
  delete docs["matches/match"];
  delete docs["claims/claim"];
  delete docs["claims/competitor"];
  docs["lostReports/report"].title = "Calculator";
  await assert.rejects(handlers.deliverWalkIn(request(input)),
    { code: "failed-precondition" });
  docs["lostReports/report"].title = "Different item";
  docs["foundItems/item"].status = "donated";
  await assert.rejects(handlers.deliverWalkIn(request(input)),
    { code: "failed-precondition" });
});

test("walk-in does not link an inactive or invalid account to its reports", async () => {
  for (const invalidate of [
    ({ studentAccount }) => { studentAccount.emailVerified = false; },
    ({ studentAccount }) => { studentAccount.disabled = true; },
    ({ docs }) => { docs["users/student"].role = "admin"; },
  ]) {
    const state = fixture();
    invalidate(state);
    const result = await state.handlers.deliverWalkIn(state.request({
      foundItemId: "item", studentEmail: "student@uniandes.edu.co",
      physicalIdVerified: true, ownershipVerified: true,
    }));
    assert.equal(result.createdReport, true);
    assert.equal(state.docs["lostReports/walkin_item"].ownerUid, "admin");
    assert.equal(state.docs["walkInDeliveries/item"].claimantUid, undefined);
  }
});

test("idempotent delivery verifies consistent persisted states", async () => {
  const { docs, handlers, request, ids } = fixture();
  await handlers.deliverClaim(request({ ...ids, ownershipVerified: true,
    physicalIdVerified: true }));
  docs["foundItems/item"].status = "available";
  await assert.rejects(handlers.deliverClaim(request({ ...ids,
    ownershipVerified: true, physicalIdVerified: true })),
  { code: "failed-precondition" });
});

test("closeReport accepts a walk-in stored under the legacy report_item key", async () => {
  const { docs, handlers, request } = fixture();
  docs["lostReports/report"].status = "claimed";
  docs["foundItems/item"].status = "claimed";
  docs["claims/claim"].status = "rejected";
  docs["claims/competitor"].status = "rejected";
  docs["walkInDeliveries/report_item"] = { reportId: "report", foundItemId: "item" };
  const result = await handlers.closeReport(request({ reportId: "report", foundItemId: "item" }));
  assert.equal(result.changed, true);
  assert.equal(docs["lostReports/report"].status, "closed");
});
