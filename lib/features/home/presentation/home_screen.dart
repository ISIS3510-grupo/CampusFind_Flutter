import '../../matching/domain/persisted_match_repository.dart';

import 'package:campusfind_flutter/core/widgets/storage_image.dart';
import 'package:flutter/material.dart';

import '../../../core/data/found_item_repository.dart';
import '../../../core/data/lost_report_repository.dart';
import '../../../core/utils/report_age.dart';
import '../../reports/presentation/report_item_screen.dart';
import '../../auth/data/auth_service.dart';
import '../../auth/presentation/login_screen.dart';
import '../../drop_off/presentation/drop_off_instructions_screen.dart';
import '../../matching/data/persisted_match_repository_impl.dart';
import '../../matching/presentation/match_alert_screen.dart';
import '../domain/active_report_item.dart';
import '../viewmodel/home_view_model.dart';
import '../../analytics/data/firestore_feature_usage_tracker.dart';
import '../../analytics/domain/app_feature.dart';
import '../../analytics/domain/feature_usage_tracker.dart';
import '../../reports/presentation/report_lost_item_screen.dart';
import '../../reports/presentation/search_found_items_screen.dart';
import '../../reports/viewmodel/search_found_items_view_model.dart';
import '../../../views/notification_screen.dart';
import 'widgets/home_action_card.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({
    super.key,
    this.authService = const AuthService(),
    this.lostReportRepository = const LostReportRepository(),
    this.foundItemRepository = const FoundItemRepository(),
    this.persistedMatchRepository = const PersistedMatchRepositoryImpl(),
    this.viewModel,
    this.dropOffBuilder,
    this.featureUsageTracker = const FirestoreFeatureUsageTracker(),
    this.foundItemScreenBuilder = _defaultFoundItemScreen,
  });

  final AuthService authService;
  final LostReportRepository lostReportRepository;
  final FoundItemRepository foundItemRepository;
  final PersistedMatchRepository persistedMatchRepository;
  // Injected ViewModels remain owned by the caller.
  final HomeViewModel? viewModel;
  // Receives the same Home configuration for S12's Back to Home action.
  final Widget Function(BuildContext context, WidgetBuilder homeBuilder)?
  dropOffBuilder;
  final FeatureUsageTracker featureUsageTracker;

  // Screen opened by "I found an item"; tests replace it to avoid Firebase.
  final WidgetBuilder foundItemScreenBuilder;

  static Widget _defaultFoundItemScreen(BuildContext context) =>
      const ReportItemScreen(reportType: 'found');

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  late final HomeViewModel _viewModel;
  late final bool _ownsViewModel;
  final _homeLoadTime = Stopwatch();

  @override
  void initState() {
    super.initState();
    _ownsViewModel = widget.viewModel == null;
    _viewModel =
        widget.viewModel ??
        HomeViewModel(
          authService: widget.authService,
          lostReportRepository: widget.lostReportRepository,
          foundItemRepository: widget.foundItemRepository,
          persistedMatchRepository: widget.persistedMatchRepository,
        );
    _homeLoadTime.start();
    _viewModel.addListener(_trackMyReportShown);
    _viewModel.loadHome(); // shoots die load of data at Home page
  }

  // Counted once per visit, when Home shows the student's own report. The time
  // ends at the first frame with the report, not when loadHome also saves the
  // cache.
  void _trackMyReportShown() {
    if (!mounted || _viewModel.activeReports.isEmpty) return;
    _viewModel.removeListener(_trackMyReportShown);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (_viewModel.activeReports.isEmpty) {
        // The report went away before it was drawn: wait for the next one.
        _viewModel.addListener(_trackMyReportShown);
        return;
      }
      widget.featureUsageTracker.track(
        AppFeature.viewMyReport,
        responseTime: _homeLoadTime.elapsed,
      );
    });
  }

  @override
  void dispose() {
    _viewModel.removeListener(_trackMyReportShown);
    if (_ownsViewModel) _viewModel.dispose();
    super.dispose();
  }

  // Opens a report screen and records the time until its first frame is drawn.
  Future<void> _openReportScreen(AppFeature feature, Route<void> route) {
    final stopwatch = Stopwatch()..start();
    final opened = _pushAndRefresh(route);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      widget.featureUsageTracker.track(
        feature,
        responseTime: stopwatch.elapsed,
      );
    });
    return opened;
  }

  Future<void> _pushAndRefresh(Route<void> route) async {
    await Navigator.of(context).push(route);
    if (mounted) await _viewModel.refresh();
  }

  Future<void> _openMatchAlert(ActiveReportItem item) async {
    final match = await _viewModel.openPossibleMatch(item);
    if (!mounted) return;
    if (match == null) {
      final message = _viewModel.matchErrorMessage;
      if (message != null) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(message)));
      }
      return;
    }

    _pushAndRefresh(
      MaterialPageRoute<void>(
        builder: (context) =>
            MatchAlertScreen(lostReport: item.report, matchResult: match),
      ),
    );
  }

  void _openDropOff() {
    final home = HomeScreen(
      authService: _viewModel.authService,
      lostReportRepository: _viewModel.lostReportRepository,
      foundItemRepository: _viewModel.foundItemRepository,
      persistedMatchRepository: _viewModel.persistedMatchRepository,
      dropOffBuilder: widget.dropOffBuilder,
    );
    Widget homeBuilder(BuildContext context) => home;

    _pushAndRefresh(
      MaterialPageRoute<void>(
        builder: (context) =>
            widget.dropOffBuilder?.call(context, homeBuilder) ??
            DropOffInstructionsScreen(homeBuilder: homeBuilder),
      ),
    );
  }

  Future<void> _signOut() async {
    final signedOut = await _viewModel.signOut();
    if (!mounted) return;
    if (signedOut) {
      final authService = _viewModel.authService;
      final lostReportRepository = _viewModel.lostReportRepository;
      final foundItemRepository = _viewModel.foundItemRepository;
      final persistedMatchRepository = _viewModel.persistedMatchRepository;
      // Removes Home so the back button cannot reopen the signed-out session.
      Navigator.of(context).pushAndRemoveUntil(
        MaterialPageRoute<void>(
          builder: (context) => LoginScreen(
            authService: authService,
            homeBuilder: (context) => HomeScreen(
              authService: authService,
              lostReportRepository: lostReportRepository,
              foundItemRepository: foundItemRepository,
              persistedMatchRepository: persistedMatchRepository,
            ),
          ),
        ),
        (route) => false,
      );
    } else if (_viewModel.signOutError != null) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(_viewModel.signOutError!)));
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _viewModel,
      builder: (context, child) => _buildHome(context),
    );
  }

  Widget _buildHome(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.white,
      body: SafeArea(
        bottom: false,
        child: RefreshIndicator(
          onRefresh: _viewModel.refresh,
          child: SingleChildScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Yellow header from the Figma design
                Container(
                  height: 92,
                  color: const Color(0xFFFEFD05),
                  padding: const EdgeInsets.only(left: 22, right: 15),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Expanded(
                        child: Padding(
                          padding: EdgeInsets.only(top: 12),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'uniandes',
                                style: TextStyle(
                                  fontSize: 25,
                                  fontWeight: FontWeight.w500,
                                  color: Colors.black,
                                  height: 1.2,
                                ),
                              ),
                              SizedBox(height: 1),
                              Text(
                                'Lost & Found',
                                style: TextStyle(
                                  fontSize: 25,
                                  fontWeight: FontWeight.w500,
                                  color: Colors.black,
                                  height: 1.2,
                                ),
                              ),
                              SizedBox(height: 1),
                              Text(
                                'Find or return an item',
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w300,
                                  color: Colors.black,
                                  height: 1.2,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      IconButton(
                        onPressed: _viewModel.isSigningOut ? null : _signOut,
                        tooltip: 'Sign out',
                        constraints: const BoxConstraints.tightFor(
                          width: 44,
                          height: 44,
                        ),
                        icon: const Icon(
                          Icons.arrow_back,
                          size: 28,
                          color: Colors.black,
                        ),
                      ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(24, 24, 24, 24),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const Text(
                        'What do you need?',
                        style: TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.w500,
                          color: Colors.black,
                          height: 1.2,
                        ),
                      ),
                      const SizedBox(height: 18),
                      HomeActionCard(
                        icon: Icons.search,
                        title: 'Search found items',
                        subtitle: 'Check if something similar has already been registered.',
                        large: true,
                        onTap: () {
                          _openReportScreen(
                            AppFeature.searchFoundItems,
                            MaterialPageRoute<void>(
                              builder: (context) => SearchFoundItemsScreen(
                                viewModel: SearchFoundItemsViewModel(
                                  repository: widget.foundItemRepository,
                                ),
                              ),
                            ),
                          );
                        },
                      ),
                      const SizedBox(height: 16),
                      HomeActionCard(
                        icon: Icons.report_outlined,
                        title: 'I lost an item',
                        subtitle: 'Report it and get notified if it is found.',
                        onTap: () {
                          _openReportScreen(
                            AppFeature.reportLostItem,
                            MaterialPageRoute<void>(
                              builder: (context) => ReportLostItemScreen(
                                featureUsageTracker: widget.featureUsageTracker,
                              ),
                            ),
                          );
                        },
                      ),
                      const SizedBox(height: 16),
                      HomeActionCard(
                        icon: Icons.add,
                        title: 'I found an item',
                        subtitle: 'Report it and see where to deliver it.',
                        highlighted: true,
                        onTap: () {
                          // Report screen with the GPS location of the item.
                          _openReportScreen(
                            AppFeature.reportFoundItem,
                            MaterialPageRoute<void>(
                              builder: widget.foundItemScreenBuilder,
                            ),
                          );
                        },
                      ),
                      if (_viewModel.isOffline)
                        const Padding(
                          padding: EdgeInsets.only(top: 16),
                          child: Text(
                            'Offline: showing previously loaded information',
                            style: TextStyle(fontSize: 13, color: Colors.grey),
                          ),
                        ),
                      if (_viewModel.isLoading)
                        const Padding(
                          padding: EdgeInsets.only(top: 36),
                          child: Center(
                            child: SizedBox(
                              width: 20,
                              height: 20,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                semanticsLabel: 'Loading active reports',
                              ),
                            ),
                          ),
                        ),
                      if (_viewModel.activeReports.isNotEmpty) ...[
                        const SizedBox(height: 36),
                        const Text(
                          'My active reports',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                        const SizedBox(height: 13),
                        ListView.separated(
                          primary: false,
                          shrinkWrap: true,
                          physics: const NeverScrollableScrollPhysics(),
                          padding: EdgeInsets.zero,
                          itemCount: _viewModel.activeReports.length,
                          separatorBuilder: (_, _) =>
                              const SizedBox(height: 12),
                          itemBuilder: (_, index) => _buildActiveReportCard(
                            _viewModel.activeReports[index],
                          ),
                        ),
                      ],
                      if (_viewModel.errorMessage != null)
                        Padding(
                          padding: const EdgeInsets.only(top: 16),
                          child: Text(
                            _viewModel.errorMessage!,
                            style: const TextStyle(
                              fontSize: 13,
                              color: Color(0xFF999798),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
      bottomNavigationBar: Container(
        decoration: const BoxDecoration(
          border: Border(top: BorderSide(color: Color(0xFFE2DEDE))),
        ),
        child: SafeArea(
          top: false,
          child: SizedBox(
            height: 61,
            child: BottomNavigationBar(
              currentIndex: 0,
              onTap: (index) {
                if (index == 0) _viewModel.refresh();
                if (index == 1) {
                  _openReportScreen(
                    AppFeature.searchFoundItems,
                    MaterialPageRoute<void>(
                      builder: (context) => SearchFoundItemsScreen(
                        viewModel: SearchFoundItemsViewModel(
                          repository: widget.foundItemRepository,
                        ),
                      ),
                    ),
                  );
                }
                // Alerts tab: notifications sent by the backend (Sofia).
                if (index == 2) {
                  _pushAndRefresh(
                    MaterialPageRoute<void>(
                      builder: (context) => const NotificationsScreen(),
                    ),
                  );
                }
                // Temporary Sprint testing entry point for S12 (Emilio).
                if (index == 3) _openDropOff();
              },
              type: BottomNavigationBarType.fixed,
              backgroundColor: Colors.white,
              elevation: 0,
              selectedItemColor: Colors.black,
              unselectedItemColor: const Color(0xFF999798),
              selectedFontSize: 10,
              unselectedFontSize: 10,
              iconSize: 22,
              items: const [
                BottomNavigationBarItem(icon: Icon(Icons.home), label: 'Home'),
                BottomNavigationBarItem(
                  icon: Icon(Icons.search),
                  label: 'Search',
                ),
                BottomNavigationBarItem(
                  icon: Icon(Icons.notifications),
                  label: 'Alerts',
                ),
                BottomNavigationBarItem(
                  icon: Icon(Icons.person),
                  label: 'Profile',
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildActiveReportCard(ActiveReportItem item) {
    final report = item.report;
    final location = report.locationName.trim();
    final age = reportAge(report.reportedAt);
    final subtitle = location.isEmpty ? age : 'Lost in $location · $age';
    const placeholder = Center(
      child: Icon(Icons.image, size: 26, color: Color(0xFF999798)),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          key: ValueKey('active-report-${report.id}'),
          constraints: const BoxConstraints(minHeight: 116),
          padding: const EdgeInsets.fromLTRB(11, 9, 11, 9),
          decoration: BoxDecoration(
            border: Border.all(color: const Color(0xFFE2DEDE)),
            borderRadius: BorderRadius.circular(10),
          ),
          child: Row(
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: Container(
                  width: 92,
                  height: 96,
                  color: const Color(0xFFE2DEDE),
                  child: StorageImage(
                    path: report.photoPath,
                    placeholder: placeholder,
                  ),
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const SizedBox(height: 6),
                    Text(
                      report.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w500,
                        color: Colors.black,
                        height: 1.2,
                      ),
                    ),
                    const SizedBox(height: 9),
                    Text(
                      subtitle,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w300,
                        color: Color(0xFF999798),
                        height: 1.2,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      item.statusLabel,
                      style: const TextStyle(fontSize: 13),
                    ),
                    if (item.possibleMatch != null) ...[
                      const SizedBox(height: 16),
                      Semantics(
                        button: true,
                        child: Material(
                          color: const Color(0xFFFEFD05),
                          shape: RoundedRectangleBorder(
                            side: const BorderSide(color: Color(0xFFE2DEDE)),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: InkWell(
                            onTap: _viewModel.isOpeningMatch(report.id)
                                ? null
                                : () => _openMatchAlert(item),
                            borderRadius: BorderRadius.circular(10),
                            child: const SizedBox(
                              width: 120,
                              height: 28,
                              child: Center(
                                child: Text(
                                  'Possible match',
                                  style: TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w500,
                                    color: Colors.black,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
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
