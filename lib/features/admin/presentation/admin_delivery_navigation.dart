import 'package:flutter/widgets.dart';

/// The staff dashboard is the first route after administrator sign-in.
void returnToAdminDashboard(BuildContext context) {
  Navigator.of(context).popUntil((route) => route.isFirst);
}
