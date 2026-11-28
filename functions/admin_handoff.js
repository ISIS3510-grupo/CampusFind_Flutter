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

  function advanceToDelivered(tx, pair, reportId, { createReport = false } = {}) {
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
    if (createReport) tx.create(pair.reportRef, { ...pair.report, ...updates });
    else tx.update(pair.reportRef, updates);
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
      if (claim.value.status === "delivered") {
        const [report, item] = await Promise.all([
          tx.get(db.collection("lostReports").doc(reportId)),
          tx.get(db.collection("foundItems").doc(foundItemId)),
        ]);
        if (!["claimed", "closed"].includes(report.data()?.status) ||
            item.data()?.status !== "claimed") {
          fail("failed-precondition", "Delivery records are inconsistent.");
        }
        return { changed: false, status: "delivered" };
      }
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
    const foundItemId = required(request.data?.foundItemId, "foundItemId");
    const studentEmail = required(request.data?.studentEmail, "studentEmail").toLowerCase();
    if (request.data?.physicalIdVerified !== true ||
        request.data?.ownershipVerified !== true) {
      fail("failed-precondition", "Ownership and physical identity verification are required.");
    }
    if (!/^[^\s@]+@uniandes\.edu\.co$/.test(studentEmail)) {
      fail("invalid-argument", "Institutional email required.");
    }
    // A walk-in recipient only needs an institutional email and staff verification.
    // A valid existing student account can additionally link an existing report.
    let studentUid = null;
    let student;
    try { student = await auth.getUserByEmail(studentEmail); }
    catch (error) {
      if (error.code !== "auth/user-not-found") {
        fail("unavailable", "Student account lookup failed. Please retry.");
      }
    }
    if (student && !student.disabled && student.emailVerified === true &&
        student.email?.toLowerCase() === studentEmail) {
      const studentProfile = await db.collection("users").doc(student.uid).get();
      if (studentProfile.data()?.role === "student" &&
          studentProfile.data()?.email?.toLowerCase() === studentEmail) {
        studentUid = student.uid;
      }
    }
    return db.runTransaction(async (tx) => {
      // The item ID is stable across retries and prevents a second walk-in handoff.
      const deliveryRef = db.collection("walkInDeliveries").doc(foundItemId);
      const existing = await tx.get(deliveryRef);
      if (existing.exists) {
        if (existing.data().studentEmail?.toLowerCase() !== studentEmail) {
          fail("failed-precondition", "This item was delivered to another student.");
        }
        const [report, item] = await Promise.all([
          tx.get(db.collection("lostReports").doc(existing.data().reportId)),
          tx.get(db.collection("foundItems").doc(foundItemId)),
        ]);
        if (!["claimed", "closed"].includes(report.data()?.status) ||
            item.data()?.status !== "claimed") {
          fail("failed-precondition", "Delivery records are inconsistent.");
        }
        return { changed: false, status: "delivered", reportId: existing.data().reportId };
      }
      const itemRef = db.collection("foundItems").doc(foundItemId);
      const itemSnap = await tx.get(itemRef);
      const item = itemSnap.data();
      if (!item) fail("not-found", "Found item is missing.");
      if (item.status !== "available" || item.donationStatus === "donated") {
        fail("failed-precondition", "Item is no longer available.");
      }

      // Only a recorded match or claim links a student's report to this item.
      // Category alone is insufficient evidence for choosing an old report.
      let matches = [];
      let itemClaims = [];
      let ownerReports = [];
      if (studentUid) {
        const snapshots = await Promise.all([
          tx.get(db.collection("matches").where("foundItemId", "==", foundItemId)),
          tx.get(db.collection("claims").where("foundItemId", "==", foundItemId)),
          tx.get(db.collection("lostReports").where("ownerUid", "==", studentUid)),
        ]);
        [matches, itemClaims, ownerReports] = snapshots.map((snapshot) => snapshot.docs);
      }
      const candidateIds = new Set();
      for (const doc of matches) {
        if (doc.data().ownerUid === studentUid) {
          candidateIds.add(doc.data().reportId);
        }
      }
      for (const doc of itemClaims) {
        if (doc.data().claimantUid === studentUid &&
            ["pending", "approved"].includes(doc.data().status)) {
          candidateIds.add(doc.data().reportId);
        }
      }
      const candidates = [];
      for (const id of candidateIds) {
        if (typeof id !== "string" || !id) continue;
        const ref = db.collection("lostReports").doc(id);
        const snap = await tx.get(ref);
        const report = snap.data();
        if (report?.ownerUid === studentUid &&
            report.category === item.category &&
            ["reported", "found", "ready_for_pickup"].includes(report.status)) {
          candidates.push({ id, ref, report });
        }
      }
      if (candidates.length > 1) {
        fail("failed-precondition", "Multiple matching reports need manual review.");
      }
      if (candidates.length === 0 && ownerReports.some((doc) => {
        const report = doc.data();
        return ["reported", "found", "ready_for_pickup"].includes(report.status) &&
          report.category === item.category &&
          String(report.title || "").trim().toLowerCase() ===
            String(item.title || "").trim().toLowerCase();
      })) {
        fail("failed-precondition", "A similar existing report needs manual review.");
      }
      const createdReport = candidates.length === 0;
      const reportId = createdReport ? `walkin_${foundItemId}` : candidates[0].id;
      const reportRef = createdReport
        ? db.collection("lostReports").doc(reportId) : candidates[0].ref;
      if (createdReport && (await tx.get(reportRef)).exists) {
        fail("failed-precondition", "A walk-in report already exists for this item.");
      }
      const report = createdReport ? {
        ownerUid: studentUid || uid, category: item.category, title: item.title,
        description: "", locationName: "", status: "reported", origin: "walk_in",
        foundItemId, walkInRecipientEmail: studentEmail,
        reportedAt: FieldValue.serverTimestamp(),
      } : candidates[0].report;
      const pair = { reportRef, report, itemRef };
      const competing = await competingClaims(tx, reportId, foundItemId);
      if (competing.some((doc) => doc.data().status === "approved")) {
        fail("failed-precondition", "An approved claim requires its own handoff.");
      }
      const timestamp = FieldValue.serverTimestamp();
      tx.create(deliveryRef, {
        reportId, foundItemId, studentEmail,
        ...(studentUid ? { claimantUid: studentUid } : {}), administeredBy: uid,
        physicalIdVerified: true, ownershipVerified: true, deliveredAt: timestamp,
        createdReport,
      });
      for (const doc of competing) {
        if (doc.data().status === "pending") tx.update(doc.ref, {
          status: "rejected", resolvedAt: timestamp, reviewedBy: uid,
          resolutionReason: "walk_in_delivery",
        });
      }
      advanceToDelivered(tx, pair, reportId, { createReport: createdReport });
      return { changed: true, status: "delivered", reportId, createdReport };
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
      const walkIn = await tx.get(db.collection("walkInDeliveries").doc(foundItemId));
      // Walk-ins recorded before the key changed to the item id were stored
      // under "<reportId>_<foundItemId>"; they still allow closing.
      const legacyWalkIn = await tx.get(
        db.collection("walkInDeliveries").doc(`${reportId}_${foundItemId}`));
      const walkInMatches = (walkIn.exists && walkIn.data().reportId === reportId) ||
        legacyWalkIn.exists;
      const deliveredClaim = claims.docs.some((doc) =>
        doc.data().foundItemId === foundItemId && doc.data().status === "delivered");
      if (report.status !== "claimed" || item.data()?.status !== "claimed" ||
          (!deliveredClaim && !walkInMatches)) {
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
