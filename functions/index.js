"use strict";

const { initializeApp } = require("firebase-admin/app");
const { getFirestore, FieldValue } = require("firebase-admin/firestore");
const { onDocumentCreated } = require("firebase-functions/v2/firestore");
const logger = require("firebase-functions/logger");
const { onCall, HttpsError } = require("firebase-functions/v2/https");
const { createMatchingHandlers } = require("./possible_matching");
const { createAdminHandoff } = require("./admin_handoff");
const { getAuth } = require("firebase-admin/auth");

initializeApp();
const handlers = createMatchingHandlers({
  db: getFirestore(),
  serverTimestamp: () => FieldValue.serverTimestamp(),
  logger,
});

exports.onLostReportCreated = onDocumentCreated(
  { document: "lostReports/{reportId}", retry: true },
  handlers.onLostReportCreated,
);

exports.onFoundItemCreated = onDocumentCreated(
  { document: "foundItems/{foundItemId}", retry: true },
  handlers.onFoundItemCreated,
);

const adminHandoff = createAdminHandoff({
  db: getFirestore(), auth: getAuth(), FieldValue, HttpsError,
});
exports.adminReviewClaim = onCall({ region: "us-east1" }, adminHandoff.reviewClaim);
exports.adminDeliverClaim = onCall({ region: "us-east1" }, adminHandoff.deliverClaim);
exports.adminDeliverWalkIn = onCall({ region: "us-east1" }, adminHandoff.deliverWalkIn);
exports.adminCloseReport = onCall({ region: "us-east1" }, adminHandoff.closeReport);
