"use strict";

// These handlers run only behind authenticated callable functions. The client
// never writes report, claim, item, or lifecycle event statuses directly.
function createAdminHandoff({ db, auth, FieldValue, HttpsError }) {
  const fail = (code, message) => { throw new HttpsError(code, message); };
  const required = (value, name) => {
    if (typeof value !== "string" || !value.trim()) fail("invalid-argument", `${name} is required.`);
    return value.trim();
  };

  async function adminUid(request) {
    const uid = request.auth?.uid;
    if (!uid || !request.auth.token.email_verified ||
        !String(request.auth.token.email || "").toLowerCase().endsWith("@uniandes.edu.co")) {
      fail("permission-denied", "Verified staff sign-in is required.");
    }
    const profile = await db.collection("users").doc(uid).get();
    if (profile.data()?.role !== "admin") fail("permission-denied", "Administrator access is required.");
    return uid;
  }

  function event(tx, reportId, report, fromStatus, toStatus) {
    tx.create(db.collection("reportStatusEvents").doc(`${reportId}_${toStatus}`), {
      reportId, ownerUid: report.ownerUid, category: report.category,
      fromStatus, toStatus, occurredAt: FieldValue.serverTimestamp(),
    });
  }

  async function readClaim(tx, claimId, reportId, foundItemId) {
    const ref = db.collection("claims").doc(claimId);
    const snap = await tx.get(ref);
    const value = snap.data();
    if (!value || value.reportId !== reportId || value.foundItemId !== foundItemId) {
      fail("failed-precondition", "Claim does not match the report and item.");
    }
    return { ref, value };
  }

  async function readPair(tx, reportId, foundItemId) {
    const reportRef = db.collection("lostReports").doc(reportId);
    const itemRef = db.collection("foundItems").doc(foundItemId);
    const [report, item] = await Promise.all([tx.get(reportRef), tx.get(itemRef)]);
    if (!report.exists || !item.exists) fail("not-found", "Report or found item is missing.");
    if (!["reported", "found", "ready_for_pickup"].includes(report.data().status)) {
      fail("failed-precondition", "Report is already finalized.");
    }
    if (item.data().status !== "available" || item.data().donationStatus === "donated") {
      fail("failed-precondition", "Item is no longer available.");
    }
    return { reportRef, report: report.data(), itemRef };
  }

  async function competingClaims(tx, reportId, foundItemId) {
    const [byReport, byItem] = await Promise.all([
      tx.get(db.collection("claims").where("reportId", "==", reportId)),
      tx.get(db.collection("claims").where("foundItemId", "==", foundItemId)),
    ]);
    const unique = new Map();
    for (const doc of [...byReport.docs, ...byItem.docs]) unique.set(doc.id, doc);
    return [...unique.values()];
  }

  function advanceToDelivered(tx, pair, reportId) {
    const timestamp = FieldValue.serverTimestamp();
    let status = pair.report.status;
    const updates = { status: "claimed", statusChangedAt: timestamp,
      claimedAt: timestamp };
    if (status === "reported") {
      updates.foundAt = timestamp;
      event(tx, reportId, pair.report, status, "found");
      status = "found";
    }
    if (status === "found") {
      updates.readyForPickupAt = timestamp;
      event(tx, reportId, pair.report, status, "ready_for_pickup");
      status = "ready_for_pickup";
    }
    event(tx, reportId, pair.report, status, "claimed");
    tx.update(pair.reportRef, updates);
    tx.update(pair.itemRef, { status: "claimed" });
  }

  async function reviewClaim(request) {
    const uid = await adminUid(request);
    const claimId = required(request.data?.claimId, "claimId");
    const reportId = required(request.data?.reportId, "reportId");
    const foundItemId = required(request.data?.foundItemId, "foundItemId");
    const decision = request.data?.decision;
    if (!["approved", "rejected"].includes(decision)) fail("invalid-argument", "Invalid decision.");
    if (decision === "approved" && request.data?.ownershipVerified !== true) {
      fail("failed-precondition", "Staff must compare ownership evidence.");
    }
    return db.runTransaction(async (tx) => {
      const claim = await readClaim(tx, claimId, reportId, foundItemId);
      if (claim.value.status === decision) return { changed: false, status: decision };
      if (claim.value.status !== "pending") fail("failed-precondition", "Claim is already resolved.");
      const pair = await readPair(tx, reportId, foundItemId);
      if (claim.value.claimantUid !== pair.report.ownerUid) {
        fail("failed-precondition", "Claimant does not own the report.");
      }
      if (decision === "approved") {
        const competing = await competingClaims(tx, reportId, foundItemId);
        if (competing.some((doc) => doc.id !== claimId && doc.data().status === "approved")) {
          fail("failed-precondition", "Another claim is already approved.");
        }
      }
      tx.update(claim.ref, {
        status: decision, resolvedAt: FieldValue.serverTimestamp(), reviewedBy: uid,
      });
      if (decision === "approved" && pair.report.status === "reported") {
        const timestamp = FieldValue.serverTimestamp();
        tx.update(pair.reportRef, { status: "found", statusChangedAt: timestamp, foundAt: timestamp });
        event(tx, reportId, pair.report, "reported", "found");
      }
      return { changed: true, status: decision };
    });
  }

  async function deliverClaim(request) {
    const uid = await adminUid(request);
    const claimId = required(request.data?.claimId, "claimId");
    const reportId = required(request.data?.reportId, "reportId");
    const foundItemId = required(request.data?.foundItemId, "foundItemId");
    if (request.data?.physicalIdVerified !== true || request.data?.ownershipVerified !== true) {
      fail("failed-precondition", "Ownership and physical identity checks are required.");
    }
    return db.runTransaction(async (tx) => {
      const claim = await readClaim(tx, claimId, reportId, foundItemId);
      if (claim.value.status === "delivered") return { changed: false, status: "delivered" };
      if (!["pending", "approved"].includes(claim.value.status)) {
        fail("failed-precondition", "Claim is already resolved.");
      }
      const pair = await readPair(tx, reportId, foundItemId);
      if (claim.value.claimantUid !== pair.report.ownerUid) {
        fail("failed-precondition", "Claimant does not own the report.");
      }
      const competing = await competingClaims(tx, reportId, foundItemId);
      if (competing.some((doc) => doc.id !== claimId && doc.data().status === "approved")) {
        fail("failed-precondition", "Another claim is already approved.");
      }
      const timestamp = FieldValue.serverTimestamp();
      tx.update(claim.ref, {
        status: "delivered", resolvedAt: timestamp, deliveredAt: timestamp,
        reviewedBy: uid, physicalIdVerifiedBy: uid, ownershipVerifiedBy: uid,
      });
      for (const doc of competing) {
        if (doc.id !== claimId && doc.data().status === "pending") {
          tx.update(doc.ref, { status: "rejected", resolvedAt: timestamp,
            reviewedBy: uid, resolutionReason: "item_delivered_elsewhere" });
        }
      }
      advanceToDelivered(tx, pair, reportId);
      return { changed: true, status: "delivered" };
    });
  }

  async function deliverWalkIn(request) {
    const uid = await adminUid(request);
    const reportId = required(request.data?.reportId, "reportId");
    const foundItemId = required(request.data?.foundItemId, "foundItemId");
    const studentEmail = required(request.data?.studentEmail, "studentEmail").toLowerCase();
    if (request.data?.physicalIdVerified !== true || request.data?.ownershipVerified !== true) {
      fail("failed-precondition", "Ownership and physical identity checks are required.");
    }
    if (!studentEmail.endsWith("@uniandes.edu.co")) fail("invalid-argument", "Institutional email required.");
    const reportBefore = await db.collection("lostReports").doc(reportId).get();
    if (!reportBefore.exists) fail("not-found", "Report is missing.");
    const student = await auth.getUser(reportBefore.data().ownerUid);
    if (!student.emailVerified || student.email?.toLowerCase() !== studentEmail) {
      fail("failed-precondition", "Student email does not match the report owner.");
    }
    return db.runTransaction(async (tx) => {
      const deliveryId = `${reportId}_${foundItemId}`;
      const deliveryRef = db.collection("walkInDeliveries").doc(deliveryId);
      const existing = await tx.get(deliveryRef);
      if (existing.exists) return { changed: false, status: "delivered" };
      const pair = await readPair(tx, reportId, foundItemId);
      if (pair.report.ownerUid !== student.uid) fail("failed-precondition", "Report owner changed.");
      const competing = await competingClaims(tx, reportId, foundItemId);
      if (competing.some((doc) => doc.data().status === "approved")) {
        fail("failed-precondition", "An approved claim requires its own handoff.");
      }
      const timestamp = FieldValue.serverTimestamp();
      tx.create(deliveryRef, {
        reportId, foundItemId, claimantUid: student.uid, administeredBy: uid,
        physicalIdVerified: true, ownershipVerified: true, deliveredAt: timestamp,
      });
      for (const doc of competing) {
        if (doc.data().status === "pending") tx.update(doc.ref, {
          status: "rejected", resolvedAt: timestamp, reviewedBy: uid,
          resolutionReason: "walk_in_delivery",
        });
      }
      advanceToDelivered(tx, pair, reportId);
      return { changed: true, status: "delivered" };
    });
  }

  async function closeReport(request) {
    const uid = await adminUid(request);
    const reportId = required(request.data?.reportId, "reportId");
    const foundItemId = required(request.data?.foundItemId, "foundItemId");
    return db.runTransaction(async (tx) => {
      const ref = db.collection("lostReports").doc(reportId);
      const snap = await tx.get(ref);
      const report = snap.data();
      if (!report) fail("not-found", "Report is missing.");
      if (report.status === "closed") return { changed: false, status: "closed" };
      const item = await tx.get(db.collection("foundItems").doc(foundItemId));
      const claims = await tx.get(db.collection("claims").where("reportId", "==", reportId));
      const walkIn = await tx.get(db.collection("walkInDeliveries").doc(`${reportId}_${foundItemId}`));
      const deliveredClaim = claims.docs.some((doc) =>
        doc.data().foundItemId === foundItemId && doc.data().status === "delivered");
      if (report.status !== "claimed" || item.data()?.status !== "claimed" ||
          (!deliveredClaim && !walkIn.exists)) {
        fail("failed-precondition", "Only a delivered report can be closed.");
      }
      const timestamp = FieldValue.serverTimestamp();
      tx.update(ref, { status: "closed", statusChangedAt: timestamp, closedAt: timestamp });
      event(tx, reportId, report, "claimed", "closed");
      return { changed: true, status: "closed" };
    });
  }

  return { reviewClaim, deliverClaim, deliverWalkIn, closeReport };
}

module.exports = { createAdminHandoff };
