import 'package:flutter/material.dart';

import '../../analytics/presentation/analytics_dashboard_screen.dart';
import '../../analytics/presentation/feature_usage_panel.dart';
import '../../analytics/presentation/offline_sync_time_panel.dart';
import '../../auth/data/auth_service.dart';
import '../../auth/presentation/login_screen.dart';
import '../../../views/match_review_card.dart';
import '../domain/admin_dashboard_data.dart';
import '../domain/office_activity.dart';
import '../viewmodel/admin_dashboard_view_model.dart';
import '../../../core/utils/report_age.dart';
import '../../../core/widgets/storage_image.dart';
import 'admin_claim_review_screen.dart';
import 'admin_navigation.dart';

const _yellow = Color(0xFFFEFD05);
const _border = Color(0xFFE2DEDE);
const _grey = Color(0xFF999798);

// A01 - Admin dashboard. First screen after Staff access.
class AdminDashboardScreen extends StatefulWidget {
  const AdminDashboardScreen({
    super.key,
    this.viewModel,
    this.authService = const AuthService(),
    this.loginBuilder,
    this.analyticsBuilder,
    this.registerBuilder,
    this.searchBuilder,
  });

  final AdminDashboardViewModel? viewModel;
  final AuthService authService;
  final WidgetBuilder? loginBuilder;
  final WidgetBuilder? analyticsBuilder;
  final WidgetBuilder? registerBuilder;
  final WidgetBuilder? searchBuilder;

  @override
  State<AdminDashboardScreen> createState() => _AdminDashboardScreenState();
}

class _AdminDashboardScreenState extends State<AdminDashboardScreen> {
  late final AdminDashboardViewModel _viewModel;
  late final bool _ownsViewModel;
  bool _signingOut = false;

  @override
  void initState() {
    super.initState();
    _ownsViewModel = widget.viewModel == null;
    _viewModel =
        widget.viewModel ??
        AdminDashboardViewModel(authService: widget.authService);
    _viewModel.addListener(_showMessage);
    _viewModel.start();
  }

  @override
  void dispose() {
    _viewModel.removeListener(_showMessage);
    if (_ownsViewModel) _viewModel.dispose();
    super.dispose();
  }

  void _showMessage() {
    final message = _viewModel.message;
    if (!mounted || message == null) return;
    _viewModel.clearMessage();
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _open(WidgetBuilder builder) async {
    await Navigator.of(context).push(MaterialPageRoute<void>(builder: builder));
    if (!mounted) return;
    // A registration or a claim review may have changed the numbers.
    await _viewModel.load();
  }

  Future<void> _signOut() async {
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
    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute<void>(
        builder:
            widget.loginBuilder ??
            (context) => LoginScreen(authService: authService),
      ),
      (route) => false,
    );
  }

  Widget _analytics(BuildContext context) =>
      widget.analyticsBuilder?.call(context) ??
      const AnalyticsDashboardScreen(
        signOutOnBack: false,
        additionalPanels: [
          FeatureUsagePanel(),
          MatchReviewCard(),
          OfflineSyncTimePanel(),
        ],
      );

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.white,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _Header(onSignOut: _signingOut ? null : _signOut),
          Expanded(
            child: RefreshIndicator(
              onRefresh: _viewModel.load,
              child: ListenableBuilder(
                listenable: _viewModel,
                builder: (context, _) => _buildBody(context),
              ),
            ),
          ),
        ],
      ),
      bottomNavigationBar: Builder(
        builder: (context) => DecoratedBox(
          decoration: const BoxDecoration(
            border: Border(top: BorderSide(color: _border)),
          ),
          child: BottomNavigationBar(
            currentIndex: 0,
            type: BottomNavigationBarType.fixed,
            backgroundColor: Colors.white,
            elevation: 0,
            selectedItemColor: Colors.black,
            unselectedItemColor: const Color(0xFF9E9E9E),
            selectedFontSize: 11,
            unselectedFontSize: 11,
            onTap: (index) {
              switch (AdminTab.values[index]) {
                case AdminTab.dashboard:
                  _viewModel.load();
                case AdminTab.search:
                  _open(
                    widget.searchBuilder ??
                        (_) => adminTabScreen(AdminTab.search),
                  );
                case AdminTab.register:
                  _open(
                    widget.registerBuilder ??
                        (_) => adminTabScreen(AdminTab.register),
                  );
                case AdminTab.claims:
                  _open((_) => adminTabScreen(AdminTab.claims));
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
              BottomNavigationBarItem(icon: Icon(Icons.add), label: 'Register'),
              BottomNavigationBarItem(icon: Icon(Icons.check), label: 'Claims'),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildBody(BuildContext context) {
    final data = _viewModel.data;
    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(20, 18, 20, 32),
      children: [
        if (_viewModel.isOffline)
          _Notice(
            icon: Icons.cloud_off,
            text: data == null
                ? 'Offline.'
                : 'Offline: showing data saved at ${_time(data.updatedAt)}.',
          )
        else if (_viewModel.showingStoredData && data != null)
          _Notice(
            icon: Icons.history,
            text: 'Showing data saved at ${_time(data.updatedAt)}.',
          ),
        if (_viewModel.pendingSync > 0)
          _Notice(
            icon: Icons.schedule_send,
            text:
                '${_viewModel.pendingSync} found item${_viewModel.pendingSync == 1 ? '' : 's'} '
                'registered offline, waiting to be sent.',
          ),
        Row(
          children: [
            const Text('Today', style: _sectionStyle),
            const Spacer(),
            if (_viewModel.isLoading)
              const SizedBox(
                width: 16,
                height: 16,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
          ],
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: _Metric(
                value: data?.newFoundToday,
                label: 'New found',
                highlighted: true,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: _Metric(value: data?.matchesToday, label: 'Matches'),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: _Metric(value: data?.pendingClaims, label: 'Claims'),
            ),
          ],
        ),
        const SizedBox(height: 26),
        const Text('Quick actions', style: _sectionStyle),
        const SizedBox(height: 12),
        _Action(
          label: 'Register found item',
          primary: true,
          onTap: () => _open(
            widget.registerBuilder ?? (_) => adminTabScreen(AdminTab.register),
          ),
        ),
        const SizedBox(height: 10),
        _Action(
          label: 'Search lost & found records',
          onTap: () => _open(
            widget.searchBuilder ?? (_) => adminTabScreen(AdminTab.search),
          ),
        ),
        const SizedBox(height: 26),
        const Text('Pending claims', style: _sectionStyle),
        const SizedBox(height: 12),
        if (data == null)
          Text(
            _viewModel.errorMessage ?? 'Loading…',
            style: const TextStyle(fontSize: 13, color: _grey),
          )
        else if (data.recentClaims.isEmpty)
          const Text(
            'No pending claims.',
            style: TextStyle(fontSize: 13, color: _grey),
          )
        else
          for (final claim in data.recentClaims)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: _ClaimCard(
                claim: claim,
                isOffline: _viewModel.isOffline,
                onReview: () => _open(
                  (_) => AdminClaimReviewScreen(
                    reportId: claim.reportId,
                    claimId: claim.claimId,
                  ),
                ),
              ),
            ),
        const SizedBox(height: 18),
        _OfficeActivityCard(
          data: data,
          error: _viewModel.errorMessage,
          onAnalytics: () => _open(_analytics),
        ),
      ],
    );
  }

  static String _time(DateTime value) {
    String two(int n) => n.toString().padLeft(2, '0');
    return '${two(value.day)}/${two(value.month)} ${two(value.hour)}:${two(value.minute)}';
  }
}

const _sectionStyle = TextStyle(
  fontSize: 20,
  fontWeight: FontWeight.w500,
  color: Colors.black,
);

class _Header extends StatelessWidget {
  const _Header({required this.onSignOut});

  final VoidCallback? onSignOut;

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: _yellow,
      child: SafeArea(
        bottom: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(22, 10, 12, 12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('uniandes', style: TextStyle(fontSize: 23)),
                    Text(
                      'Admin dashboard',
                      style: TextStyle(
                        fontSize: 24,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    Text('Lost Items Service', style: TextStyle(fontSize: 13)),
                  ],
                ),
              ),
              IconButton(
                tooltip: 'Sign out',
                onPressed: onSignOut,
                icon: const Icon(
                  Icons.arrow_back,
                  size: 26,
                  color: Colors.black,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Notice extends StatelessWidget {
  const _Notice({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        children: [
          Icon(icon, size: 18, color: _grey),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              text,
              style: const TextStyle(fontSize: 13, color: _grey),
            ),
          ),
        ],
      ),
    );
  }
}

class _Metric extends StatelessWidget {
  const _Metric({
    required this.value,
    required this.label,
    this.highlighted = false,
  });

  final int? value;
  final String label;
  final bool highlighted;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 80,
      decoration: BoxDecoration(
        color: highlighted ? _yellow : null,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: highlighted ? _yellow : _border),
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Text(
            value?.toString() ?? '–',
            style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w500),
          ),
          const SizedBox(height: 4),
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 11, color: _grey),
          ),
        ],
      ),
    );
  }
}

class _ClaimCard extends StatelessWidget {
  const _ClaimCard({
    required this.claim,
    required this.isOffline,
    required this.onReview,
  });

  final PendingClaimSummary claim;
  final bool isOffline;
  final VoidCallback onReview;

  @override
  Widget build(BuildContext context) {
    const placeholder = ColoredBox(
      color: Color(0xFFE2DEDE),
      child: Center(child: Icon(Icons.image, color: _grey)),
    );
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: _border),
      ),
      child: Row(
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: SizedBox(
              width: 68,
              height: 68,
              child: claim.photoPath == null || claim.photoPath!.isEmpty
                  ? placeholder
                  : StorageImage(
                      path: claim.photoPath,
                      fit: BoxFit.cover,
                      placeholder: placeholder,
                    ),
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  claim.itemTitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  '${claim.claimantName} · ${reportAge(claim.createdAt)}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 12, color: _grey),
                ),
                const SizedBox(height: 8),
                // Reviewing needs current server data, so it waits for the
                // connection (same rule as the claim review screen).
                Material(
                  color: isOffline ? const Color(0xFFF4F4F4) : _yellow,
                  borderRadius: BorderRadius.circular(6),
                  child: InkWell(
                    onTap: isOffline ? null : onReview,
                    borderRadius: BorderRadius.circular(6),
                    child: const Padding(
                      padding: EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 4,
                      ),
                      child: Text(
                        'Review',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _Action extends StatelessWidget {
  const _Action({
    required this.label,
    required this.onTap,
    this.primary = false,
  });

  final String label;
  final VoidCallback onTap;
  final bool primary;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 46,
      child: primary
          ? FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: Colors.black,
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(8),
                ),
              ),
              onPressed: onTap,
              child: Text(label, style: const TextStyle(fontSize: 15)),
            )
          : OutlinedButton(
              style: OutlinedButton.styleFrom(
                foregroundColor: Colors.black,
                side: const BorderSide(color: Colors.black, width: 1.5),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(8),
                ),
              ),
              onPressed: onTap,
              child: Text(label, style: const TextStyle(fontSize: 14)),
            ),
    );
  }
}

// Sprint 4 BQ: when found items arrive and when students claim them.
class _OfficeActivityCard extends StatelessWidget {
  const _OfficeActivityCard({
    required this.data,
    required this.error,
    required this.onAnalytics,
  });

  final AdminDashboardData? data;
  final String? error;
  final VoidCallback onAnalytics;

  @override
  Widget build(BuildContext context) {
    final activity = data?.activity;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: _border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'When is the office busiest?',
            style: TextStyle(fontSize: 17, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 4),
          Text(
            activity == null || activity.days == 0
                ? 'Found items registered and claims made, by day and time.'
                : 'Found items registered and claims made in the last '
                      '${activity.days} days, by day and time.',
            style: const TextStyle(fontSize: 12, color: _grey),
          ),
          const SizedBox(height: 14),
          if (activity == null)
            Text(
              error ?? 'Loading…',
              style: const TextStyle(fontSize: 13, color: _grey),
            )
          else if (activity.isEmpty ||
              activity.foundBySlot.length != 7 ||
              activity.claimsBySlot.length != 7)
            const Text(
              'There are no found items or claims in this period yet.',
              style: TextStyle(fontSize: 13, color: _grey),
            )
          else ...[
            _Summary(activity: activity),
            const SizedBox(height: 14),
            _Heatmap(activity: activity),
            const SizedBox(height: 14),
            _WeekdayBars(activity: activity),
          ],
          Align(
            alignment: Alignment.centerRight,
            child: TextButton.icon(
              style: TextButton.styleFrom(foregroundColor: Colors.black),
              onPressed: onAnalytics,
              iconAlignment: IconAlignment.end,
              icon: const Icon(Icons.arrow_forward, size: 16),
              label: const Text('All analytics'),
            ),
          ),
        ],
      ),
    );
  }
}

class _Summary extends StatelessWidget {
  const _Summary({required this.activity});

  final OfficeActivity activity;

  @override
  Widget build(BuildContext context) {
    final busiest = activity.busiestSlot!;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: _yellow,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Text(
        'Busiest: ${weekdayLabels[busiest.$1]} ${busiest.$2.label} h  ·  '
        '${activity.totalFound} found, ${activity.totalClaims} claims',
        style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
      ),
    );
  }
}

class _Heatmap extends StatelessWidget {
  const _Heatmap({required this.activity});

  final OfficeActivity activity;

  @override
  Widget build(BuildContext context) {
    final max = activity.maxDemand;
    const blocks = OfficeBlock.values;
    return Column(
      children: [
        Row(
          children: [
            const SizedBox(width: 44),
            for (final block in blocks)
              Expanded(
                child: Text(
                  block.label,
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 11, color: _grey),
                ),
              ),
          ],
        ),
        const SizedBox(height: 4),
        for (var day = 0; day < 7; day++)
          Padding(
            padding: const EdgeInsets.only(bottom: 3),
            child: Row(
              children: [
                SizedBox(
                  width: 44,
                  child: Text(
                    weekdayLabels[day],
                    style: const TextStyle(fontSize: 12),
                  ),
                ),
                for (var b = 0; b < blocks.length; b++)
                  Expanded(
                    child: _Cell(
                      value: activity.demandAt(day, b),
                      max: max,
                      tooltip:
                          '${weekdayLabels[day]} ${blocks[b].label}: '
                          '${activity.foundBySlot[day][b]} found, '
                          '${activity.claimsBySlot[day][b]} claims',
                    ),
                  ),
              ],
            ),
          ),
        const SizedBox(height: 4),
        const Text(
          'Darker = more found items + claims',
          style: TextStyle(fontSize: 11, color: _grey),
        ),
      ],
    );
  }
}

class _Cell extends StatelessWidget {
  const _Cell({required this.value, required this.max, required this.tooltip});

  final int value;
  final int max;
  final String tooltip;

  @override
  Widget build(BuildContext context) {
    final level = max == 0 ? 0.0 : value / max;
    return Tooltip(
      message: tooltip,
      child: Container(
        height: 26,
        margin: const EdgeInsets.symmetric(horizontal: 1.5),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: value == 0
              ? const Color(0xFFF4F4F4)
              : Color.lerp(const Color(0xFFFFFDB0), Colors.black, level * 0.85),
          borderRadius: BorderRadius.circular(4),
        ),
        child: value == 0
            ? null
            : Text(
                '$value',
                style: TextStyle(
                  fontSize: 11,
                  color: level > 0.5 ? Colors.white : Colors.black,
                ),
              ),
      ),
    );
  }
}

class _WeekdayBars extends StatelessWidget {
  const _WeekdayBars({required this.activity});

  final OfficeActivity activity;

  @override
  Widget build(BuildContext context) {
    final found = activity.foundByWeekday();
    final claims = activity.claimsByWeekday();
    var max = 1;
    for (var d = 0; d < 7; d++) {
      if (found[d] > max) max = found[d];
      if (claims[d] > max) max = claims[d];
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Row(
          children: [
            _Legend(color: Colors.black, label: 'Found items'),
            SizedBox(width: 16),
            _Legend(color: Color(0xFFC9C500), label: 'Claims'),
          ],
        ),
        const SizedBox(height: 8),
        SizedBox(
          height: 90,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              for (var d = 0; d < 7; d++)
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          _Bar(
                            height: 64 * found[d] / max,
                            color: Colors.black,
                          ),
                          const SizedBox(width: 2),
                          _Bar(
                            height: 64 * claims[d] / max,
                            color: const Color(0xFFC9C500),
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(
                        weekdayLabels[d],
                        style: const TextStyle(fontSize: 11),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

class _Bar extends StatelessWidget {
  const _Bar({required this.height, required this.color});

  final double height;
  final Color color;

  @override
  Widget build(BuildContext context) {
    // A zero count draws no bar; a small non-zero count stays visible.
    if (height <= 0) return const SizedBox(width: 9);
    return Container(
      width: 9,
      height: height < 2 ? 2 : height,
      decoration: BoxDecoration(
        color: color,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(2)),
      ),
    );
  }
}

class _Legend extends StatelessWidget {
  const _Legend({required this.color, required this.label});

  final Color color;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Container(width: 10, height: 10, color: color),
        const SizedBox(width: 6),
        Text(label, style: const TextStyle(fontSize: 12)),
      ],
    );
  }
}
