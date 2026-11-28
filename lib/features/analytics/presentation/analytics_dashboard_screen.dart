import 'package:flutter/material.dart';

import '../../admin/presentation/admin_search_records_screen.dart';
import '../../auth/data/auth_service.dart';
import '../../auth/presentation/login_screen.dart';
import '../viewmodel/report_bottleneck_view_model.dart';
import '../viewmodel/report_registration_time_view_model.dart';
import '../viewmodel/search_effectiveness_view_model.dart';
import 'report_bottleneck_panel.dart';
import 'report_registration_time_panel.dart';
import 'search_effectiveness_panel.dart';

// Staff Access opens this screen after admin validation.
class AnalyticsDashboardScreen extends StatefulWidget {
  const AnalyticsDashboardScreen({
    super.key,
    this.reportBottleneckViewModel,
    this.reportRegistrationTimeViewModel,
    this.searchEffectivenessViewModel,
    this.additionalPanels = const [],
    this.authService = const AuthService(),
    this.loginBuilder,
  });

  final ReportBottleneckViewModel? reportBottleneckViewModel;
  final ReportRegistrationTimeViewModel? reportRegistrationTimeViewModel;
  final SearchEffectivenessViewModel? searchEffectivenessViewModel;
  final List<Widget> additionalPanels;
  final AuthService authService;
  final WidgetBuilder? loginBuilder;

  @override
  State<AnalyticsDashboardScreen> createState() =>
      _AnalyticsDashboardScreenState();
}

class _AnalyticsDashboardScreenState extends State<AnalyticsDashboardScreen> {
  bool _signingOut = false;

  Future<void> _returnToLogin() async {
    if (_signingOut) return;
    setState(() => _signingOut = true);
    try {
      await widget.authService.signOut();
    } catch (_) {
      if (!mounted) return;
      setState(() => _signingOut = false);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Unable to sign out. Please try again.')),
      );
      return;
    }
    if (!mounted) return;
    final authService = widget.authService;
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute<void>(
        builder:
            widget.loginBuilder ??
            (context) => LoginScreen(authService: authService),
      ),
      (route) => false,
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          tooltip: 'Back',
          onPressed: _signingOut ? null : _returnToLogin,
        ),
        title: const Text('Analytics'),
        backgroundColor: Colors.white,
        foregroundColor: Colors.black,
        surfaceTintColor: Colors.transparent,
        actions: [
          IconButton(
            icon: const Icon(Icons.search),
            tooltip: 'Search records',
            onPressed: () {
              Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => const AdminSearchRecordsScreen(),
                ),
              );
            },
          ),
        ],
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 720),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  ReportBottleneckPanel(
                    viewModel: widget.reportBottleneckViewModel,
                  ),
                  const SizedBox(height: 20),
                  ReportRegistrationTimePanel(
                    viewModel: widget.reportRegistrationTimeViewModel,
                  ),
                  const SizedBox(height: 20),
                  SearchEffectivenessPanel(
                    viewModel: widget.searchEffectivenessViewModel,
                  ),
                  for (final panel in widget.additionalPanels)
                    Padding(
                      padding: const EdgeInsets.only(top: 20),
                      child: panel,
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
      bottomNavigationBar: BottomNavigationBar(
        currentIndex: 0, // 'Dashboard' tab is active on AnalyticsDashboard
        type: BottomNavigationBarType.fixed,
        backgroundColor: Colors.white,
        selectedItemColor: Colors.black,
        unselectedItemColor: const Color(0xFF9E9E9E),
        selectedFontSize: 11,
        unselectedFontSize: 11,
        onTap: (index) {
          if (index == 1) {
            Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => const AdminSearchRecordsScreen(),
              ),
            );
          }
        },
        items: const [
          BottomNavigationBarItem(
            icon: Icon(Icons.home_outlined),
            activeIcon: Icon(Icons.home),
            label: 'Dashboard',
          ),
          BottomNavigationBarItem(
            icon: Icon(Icons.search),
            label: 'Search',
          ),
          BottomNavigationBarItem(
            icon: Icon(Icons.add),
            label: 'Register',
          ),
          BottomNavigationBarItem(
            icon: Icon(Icons.check),
            label: 'Claims',
          ),
        ],
      ),
    );
  }
}
