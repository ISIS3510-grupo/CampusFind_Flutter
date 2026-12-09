import 'dart:io';

import 'package:flutter/material.dart';

import '../domain/search_effectiveness_summary.dart';
import '../viewmodel/search_effectiveness_view_model.dart';

class SearchEffectivenessPanel extends StatefulWidget {
  const SearchEffectivenessPanel({super.key, this.viewModel});

  final SearchEffectivenessViewModel? viewModel;

  @override
  State<SearchEffectivenessPanel> createState() =>
      _SearchEffectivenessPanelState();
}

class _SearchEffectivenessPanelState extends State<SearchEffectivenessPanel> {
  static const _yellow = Color(0xFFFFE600);
  static const _subtext = Color(0xFF757575);
  static const _cardBorder = Color(0xFFEEEEEE);

  late SearchEffectivenessViewModel _viewModel;
  late bool _ownsViewModel;

  @override
  void initState() {
    super.initState();
    _initViewModel();
  }

  void _initViewModel() {
    _ownsViewModel = widget.viewModel == null;
    _viewModel = widget.viewModel ?? SearchEffectivenessViewModel();
    if (!Platform.environment.containsKey('FLUTTER_TEST') || widget.viewModel != null) {
      _viewModel.load();
    }
  }

  @override
  void didUpdateWidget(covariant SearchEffectivenessPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.viewModel != widget.viewModel) {
      if (_ownsViewModel) _viewModel.dispose();
      _initViewModel();
    }
  }

  @override
  void dispose() {
    if (_ownsViewModel) _viewModel.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _viewModel,
      builder: (context, _) {
        final summary = _viewModel.summary;
        return Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: _cardBorder),
            boxShadow: const [
              BoxShadow(
                color: Color(0x08000000),
                blurRadius: 10,
                offset: Offset(0, 4),
              ),
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Search Effectiveness',
                          style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.bold,
                            color: Colors.black,
                          ),
                        ),
                        SizedBox(height: 2),
                        Text(
                          'Zero-Result Search Rate (Unfulfilled Demand)',
                          style: TextStyle(fontSize: 12, color: _subtext),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    icon: _viewModel.isRefreshing
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.black,
                            ),
                          )
                        : const Icon(Icons.refresh, size: 20),
                    tooltip: 'Refresh search metrics',
                    onPressed: _viewModel.isRefreshing
                        ? null
                        : () => _viewModel.refresh(),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              if (_viewModel.isLoading && summary == null)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 24),
                  child: Center(
                    child: CircularProgressIndicator(color: Colors.black),
                  ),
                )
              else if (_viewModel.errorMessage != null && summary == null)
                Text(
                  _viewModel.errorMessage!,
                  style: const TextStyle(color: Colors.redAccent, fontSize: 13),
                )
              else if (summary == null || summary.totalSearches == 0)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 20),
                  child: Text(
                    'No student search metrics recorded yet.',
                    style: TextStyle(fontSize: 13, color: _subtext),
                  ),
                )
              else
                _buildMetricsContent(summary),
            ],
          ),
        );
      },
    );
  }

  Widget _buildMetricsContent(SearchEffectivenessSummary summary) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Main Percentage Highlight
        Row(
          crossAxisAlignment: CrossAxisAlignment.baseline,
          textBaseline: TextBaseline.alphabetic,
          children: [
            Text(
              '${summary.zeroResultRatePercentage.toStringAsFixed(1)}%',
              style: const TextStyle(
                fontSize: 36,
                fontWeight: FontWeight.bold,
                color: Colors.black,
                letterSpacing: -1,
              ),
            ),
            const SizedBox(width: 10),
            Text(
              'zero matches (${summary.zeroResultSearches} of ${summary.totalSearches} searches)',
              style: const TextStyle(
                fontSize: 13,
                color: _subtext,
                fontWeight: FontWeight.w500,
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        // Linear Indicator
        ClipRRect(
          borderRadius: BorderRadius.circular(6),
          child: LinearProgressIndicator(
            value: summary.totalSearches > 0
                ? (summary.zeroResultSearches / summary.totalSearches)
                    .clamp(0.0, 1.0)
                : 0.0,
            minHeight: 8,
            backgroundColor: const Color(0xFFF0F0F0),
            valueColor: const AlwaysStoppedAnimation<Color>(Colors.black),
          ),
        ),
        const SizedBox(height: 20),

        // Breakdown by Category
        if (summary.categoryFailureRates.isNotEmpty) ...[
          const Text(
            'Zero-Result Rate by Category',
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.bold,
              color: Colors.black,
            ),
          ),
          const SizedBox(height: 8),
          ...summary.categoryFailureRates.entries.map((entry) {
            final catName = entry.key[0].toUpperCase() + entry.key.substring(1);
            final rate = entry.value;
            return Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    catName,
                    style: const TextStyle(fontSize: 13, color: Colors.black87),
                  ),
                  Text(
                    '${rate.toStringAsFixed(1)}%',
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: Colors.black,
                    ),
                  ),
                ],
              ),
            );
          }),
          const SizedBox(height: 16),
        ],

        // Top Unmatched Terms
        if (summary.topUnmatchedTerms.isNotEmpty) ...[
          const Text(
            'Top Unmatched Search Terms (Missing Items)',
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.bold,
              color: Colors.black,
            ),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: summary.topUnmatchedTerms.entries.map((e) {
              return Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                decoration: BoxDecoration(
                  color: _yellow,
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Text(
                  '${e.key} (${e.value})',
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: Colors.black,
                  ),
                ),
              );
            }).toList(),
          ),
        ],
      ],
    );
  }
}
