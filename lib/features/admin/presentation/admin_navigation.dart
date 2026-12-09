import 'package:flutter/material.dart';

import '../domain/admin_record_item.dart';
import '../viewmodel/admin_search_records_view_model.dart';
import 'admin_search_records_screen.dart';
import 'register_found_item_screen.dart';

// Tabs of the staff side, as in the Figma (A01-A04).
enum AdminTab { dashboard, search, register, claims }

// Bottom navigation shared by the admin screens.
class AdminBottomNav extends StatelessWidget {
  const AdminBottomNav({super.key, required this.current});

  final AdminTab current;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: const BoxDecoration(
        border: Border(top: BorderSide(color: Color(0xFFE2DEDE))),
      ),
      child: BottomNavigationBar(
        currentIndex: current.index,
        type: BottomNavigationBarType.fixed,
        backgroundColor: Colors.white,
        elevation: 0,
        selectedItemColor: Colors.black,
        unselectedItemColor: const Color(0xFF9E9E9E),
        selectedFontSize: 11,
        unselectedFontSize: 11,
        onTap: (index) =>
            openAdminTab(context, AdminTab.values[index], current),
        items: const [
          BottomNavigationBarItem(
            icon: Icon(Icons.home_outlined),
            activeIcon: Icon(Icons.home),
            label: 'Dashboard',
          ),
          BottomNavigationBarItem(icon: Icon(Icons.search), label: 'Search'),
          BottomNavigationBarItem(icon: Icon(Icons.add), label: 'Register'),
          BottomNavigationBarItem(icon: Icon(Icons.check), label: 'Claims'),
        ],
      ),
    );
  }
}

// The dashboard is the root of the staff side: the other tabs are pushed on
// top of it, and moving between them replaces the current one.
void openAdminTab(BuildContext context, AdminTab tab, AdminTab current) {
  if (tab == current) return;
  final navigator = Navigator.of(context);
  if (tab == AdminTab.dashboard) {
    navigator.popUntil((route) => route.isFirst);
    return;
  }
  final route = MaterialPageRoute<void>(builder: (_) => adminTabScreen(tab));
  if (current == AdminTab.dashboard) {
    navigator.push(route);
  } else {
    navigator.pushReplacement(route);
  }
}

Widget adminTabScreen(AdminTab tab) {
  void onTap(BuildContext context, int index, AdminTab from) =>
      openAdminTab(context, AdminTab.values[index], from);
  return switch (tab) {
    AdminTab.register => const RegisterFoundItemScreen(),
    AdminTab.claims => Builder(
      builder: (context) => AdminSearchRecordsScreen(
        // Claims: lost reports that have a claim to review.
        viewModel: AdminSearchRecordsViewModel()
          ..selectTab(AdminRecordType.lostReport),
        onBottomNavTap: (index) => onTap(context, index, AdminTab.claims),
      ),
    ),
    _ => Builder(
      builder: (context) => AdminSearchRecordsScreen(
        onBottomNavTap: (index) => onTap(context, index, AdminTab.search),
      ),
    ),
  };
}
