import 'package:flutter/material.dart';

import '../../../core/widgets/storage_image.dart';
import '../../found_inventory/presentation/found_inventory_detail_screen.dart';
import '../domain/admin_record_item.dart';
import '../viewmodel/admin_search_records_view_model.dart';

class AdminSearchRecordsScreen extends StatefulWidget {
  const AdminSearchRecordsScreen({
    super.key,
    this.viewModel,
    this.onBack,
    this.onBottomNavTap,
    this.foundInventoryDetailBuilder,
  });

  final AdminSearchRecordsViewModel? viewModel;
  final VoidCallback? onBack;
  final void Function(int index)? onBottomNavTap;
  final Widget Function(String itemId)? foundInventoryDetailBuilder;

  @override
  State<AdminSearchRecordsScreen> createState() =>
      _AdminSearchRecordsScreenState();
}

class _AdminSearchRecordsScreenState extends State<AdminSearchRecordsScreen> {
  static const Color _yellow = Color(0xFFFEFD05);
  static const Color _border = Color(0xFFE2DEDE);
  static const Color _subtext = Color(0xFF737373);
  static const Color _thumbnailBg = Color(0xFFE8E5E5);

  late final AdminSearchRecordsViewModel _viewModel;
  late final TextEditingController _searchController;
  bool _ownsViewModel = false;

  @override
  void initState() {
    super.initState();
    if (widget.viewModel != null) {
      _viewModel = widget.viewModel!;
    } else {
      _viewModel = AdminSearchRecordsViewModel();
      _ownsViewModel = true;
    }
    _searchController = TextEditingController(text: _viewModel.searchQuery);
    if (_viewModel.records.isEmpty) {
      _viewModel.loadRecords();
    }
  }

  @override
  void dispose() {
    _searchController.dispose();
    if (_ownsViewModel) {
      _viewModel.dispose();
    }
    super.dispose();
  }

  static String _formatDate(DateTime date) {
    const months = [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ];
    return '${months[date.month - 1]} ${date.day}';
  }

  void _openRecord(AdminRecordItem record) {
    if (record.type == AdminRecordType.foundInventory) {
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) =>
              widget.foundInventoryDetailBuilder?.call(record.id) ??
              FoundInventoryDetailScreen(itemId: record.id),
        ),
      );
      return;
    }
    // A06 is pending; retain the existing lost-report detail sheet.
    _showRecordDetails(context, record);
  }

  void _showRecordDetails(BuildContext context, AdminRecordItem record) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) {
        return DraggableScrollableSheet(
          expand: false,
          initialChildSize: 0.6,
          maxChildSize: 0.85,
          minChildSize: 0.4,
          builder: (context, scrollController) {
            return SingleChildScrollView(
              controller: scrollController,
              padding: const EdgeInsets.all(24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Center(
                    child: Container(
                      width: 40,
                      height: 4,
                      decoration: BoxDecoration(
                        color: Colors.grey.shade300,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ),
                  const SizedBox(height: 18),
                  Text(
                    record.title,
                    style: const TextStyle(
                      fontSize: 22,
                      fontWeight: FontWeight.bold,
                      color: Colors.black,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    record.type == AdminRecordType.foundInventory
                        ? 'Found Inventory Record'
                        : 'Lost Report Record',
                    style: const TextStyle(fontSize: 13, color: _subtext),
                  ),
                  const SizedBox(height: 16),
                  if (record.photoPath != null && record.photoPath!.isNotEmpty)
                    ClipRRect(
                      borderRadius: BorderRadius.circular(12),
                      child: SizedBox(
                        height: 180,
                        width: double.infinity,
                        child: StorageImage(
                          path: record.photoPath,
                          placeholder: const Center(
                            child: CircularProgressIndicator(
                              color: Colors.black,
                            ),
                          ),
                          fit: BoxFit.cover,
                        ),
                      ),
                    )
                  else
                    Container(
                      height: 120,
                      decoration: BoxDecoration(
                        color: _thumbnailBg,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: const Center(
                        child: Icon(Icons.image, size: 48, color: Colors.grey),
                      ),
                    ),
                  const SizedBox(height: 20),
                  const Text(
                    'Details',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    record.description.isNotEmpty
                        ? record.description
                        : 'No additional description provided.',
                    style: const TextStyle(fontSize: 14, height: 1.4),
                  ),
                  const SizedBox(height: 16),
                  _detailRow('Location', record.locationName),
                  _detailRow('Category', record.category),
                  _detailRow('Status', record.status),
                  if (record.author.isNotEmpty)
                    _detailRow('Reported by', record.author),
                  _detailRow('Date', _formatDate(record.date)),
                  const SizedBox(height: 24),
                  SizedBox(
                    width: double.infinity,
                    height: 48,
                    child: ElevatedButton(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Colors.black,
                        foregroundColor: Colors.white,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                      ),
                      onPressed: () => Navigator.of(ctx).pop(),
                      child: const Text('Close'),
                    ),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  Widget _detailRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 100,
            child: Text(
              label,
              style: const TextStyle(
                color: _subtext,
                fontSize: 13,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: const TextStyle(
                color: Colors.black87,
                fontSize: 13,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.white,
      body: SafeArea(
        child: AnimatedBuilder(
          animation: _viewModel,
          builder: (context, _) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Top header with title and back arrow
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Search records',
                              style: TextStyle(
                                fontSize: 28,
                                fontWeight: FontWeight.bold,
                                color: Colors.black,
                                letterSpacing: -0.5,
                              ),
                            ),
                            SizedBox(height: 4),
                            Text(
                              'Find lost reports or found inventory',
                              style: TextStyle(fontSize: 14, color: _subtext),
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        icon: const Icon(Icons.arrow_back, color: Colors.black),
                        onPressed: () {
                          if (widget.onBack != null) {
                            widget.onBack!();
                          } else {
                            Navigator.of(context).maybePop();
                          }
                        },
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 8),

                // Search field
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  child: TextField(
                    controller: _searchController,
                    onChanged: (val) => _viewModel.setSearchQuery(val),
                    decoration: InputDecoration(
                      hintText: 'Search item, email or location',
                      hintStyle: const TextStyle(
                        color: Color(0xFF9E9E9E),
                        fontSize: 14,
                      ),
                      prefixIcon: const Icon(
                        Icons.search,
                        color: Color(0xFF9E9E9E),
                      ),
                      suffixIcon: _searchController.text.isNotEmpty
                          ? IconButton(
                              icon: const Icon(
                                Icons.close,
                                size: 18,
                                color: Color(0xFF9E9E9E),
                              ),
                              onPressed: () {
                                _searchController.clear();
                                _viewModel.setSearchQuery('');
                              },
                            )
                          : null,
                      contentPadding: const EdgeInsets.symmetric(
                        vertical: 14,
                        horizontal: 16,
                      ),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: const BorderSide(color: _border),
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: const BorderSide(color: _border),
                      ),
                      focusedBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: const BorderSide(
                          color: Colors.black,
                          width: 1.5,
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 14),

                // Toggle tabs: Lost Reports vs Found Inventory
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  child: Row(
                    children: [
                      Expanded(
                        child: _tabButton(
                          title: 'Lost Reports',
                          isSelected:
                              _viewModel.selectedTab ==
                              AdminRecordType.lostReport,
                          onTap: () =>
                              _viewModel.selectTab(AdminRecordType.lostReport),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: _tabButton(
                          title: 'Found Inventory',
                          isSelected:
                              _viewModel.selectedTab ==
                              AdminRecordType.foundInventory,
                          onTap: () => _viewModel.selectTab(
                            AdminRecordType.foundInventory,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),

                // Records list or state
                Expanded(child: _buildBody()),
              ],
            );
          },
        ),
      ),
      bottomNavigationBar: BottomNavigationBar(
        currentIndex: 1, // 'Search' tab is active on A03
        type: BottomNavigationBarType.fixed,
        backgroundColor: Colors.white,
        selectedItemColor: Colors.black,
        unselectedItemColor: const Color(0xFF9E9E9E),
        selectedFontSize: 11,
        unselectedFontSize: 11,
        onTap: (index) {
          if (widget.onBottomNavTap != null) {
            widget.onBottomNavTap!(index);
          } else if (index == 0) {
            // Dashboard
            Navigator.of(context).maybePop();
          }
        },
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

  Widget _tabButton({
    required String title,
    required bool isSelected,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        height: 44,
        decoration: BoxDecoration(
          color: isSelected ? _yellow : Colors.white,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: isSelected ? Colors.transparent : _border),
        ),
        alignment: Alignment.center,
        child: Text(
          title,
          style: TextStyle(
            fontSize: 14,
            fontWeight: isSelected ? FontWeight.w600 : FontWeight.w500,
            color: Colors.black,
          ),
        ),
      ),
    );
  }

  Widget _buildBody() {
    if (_viewModel.isLoading) {
      return const Center(
        child: CircularProgressIndicator(color: Colors.black),
      );
    }

    if (_viewModel.errorMessage != null) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text(
              _viewModel.errorMessage!,
              style: const TextStyle(color: Colors.red),
            ),
            const SizedBox(height: 8),
            ElevatedButton(
              onPressed: () => _viewModel.loadRecords(),
              style: ElevatedButton.styleFrom(
                backgroundColor: _yellow,
                foregroundColor: Colors.black,
              ),
              child: const Text('Retry'),
            ),
          ],
        ),
      );
    }

    final records = _viewModel.records;

    if (records.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 40),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(Icons.search_off, size: 48, color: Colors.grey.shade400),
              const SizedBox(height: 12),
              const Text(
                'No records found',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                  color: Colors.black87,
                ),
              ),
              const SizedBox(height: 4),
              const Text(
                'Try adjusting your search query or tab filter.',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 13, color: _subtext),
              ),
            ],
          ),
        ),
      );
    }

    return ListView.separated(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
      itemCount: records.length,
      separatorBuilder: (_, _) => const SizedBox(height: 12),
      itemBuilder: (context, index) {
        final record = records[index];
        return _buildRecordCard(record);
      },
    );
  }

  Widget _buildRecordCard(AdminRecordItem record) {
    final subtitleParts = <String>[
      if (record.author.isNotEmpty) record.author,
      if (record.locationName.isNotEmpty) record.locationName,
      _formatDate(record.date),
    ];
    final subtitle = subtitleParts.join(' · ');

    return GestureDetector(
      onTap: () => _openRecord(record),
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: _border),
        ),
        child: Row(
          children: [
            // Thumbnail
            Container(
              width: 68,
              height: 68,
              decoration: BoxDecoration(
                color: _thumbnailBg,
                borderRadius: BorderRadius.circular(10),
              ),
              clipBehavior: Clip.antiAlias,
              child: record.photoPath != null && record.photoPath!.isNotEmpty
                  ? StorageImage(
                      path: record.photoPath,
                      placeholder: const Center(
                        child: Icon(
                          Icons.image,
                          size: 28,
                          color: Color(0xFF9E9E9E),
                        ),
                      ),
                      fit: BoxFit.cover,
                    )
                  : const Center(
                      child: Icon(
                        Icons.image,
                        size: 28,
                        color: Color(0xFF9E9E9E),
                      ),
                    ),
            ),
            const SizedBox(width: 14),

            // Text Info
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    record.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.bold,
                      color: Colors.black,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 13, color: _subtext),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
