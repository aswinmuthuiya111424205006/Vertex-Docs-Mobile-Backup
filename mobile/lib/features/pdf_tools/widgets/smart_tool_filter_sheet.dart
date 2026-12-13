import 'package:flutter/material.dart';

import '../../../core/constants/app_colors.dart';
import '../services/smart_tool_search_engine.dart';

/// Multi-select Filter Bottom Sheet supporting domain types, LOCAL/ONLINE mode,
/// Favorites, and Recently Used tools.
class SmartToolFilterSheet extends StatefulWidget {
  final Set<ToolSearchFilter> initialFilters;

  const SmartToolFilterSheet({super.key, required this.initialFilters});

  static Future<Set<ToolSearchFilter>?> show(
    BuildContext context, {
    required Set<ToolSearchFilter> activeFilters,
  }) {
    return showModalBottomSheet<Set<ToolSearchFilter>>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => SmartToolFilterSheet(initialFilters: activeFilters),
    );
  }

  @override
  State<SmartToolFilterSheet> createState() => _SmartToolFilterSheetState();
}

class _SmartToolFilterSheetState extends State<SmartToolFilterSheet> {
  late Set<ToolSearchFilter> _selected;

  @override
  void initState() {
    super.initState();
    _selected = Set<ToolSearchFilter>.from(widget.initialFilters);
    if (_selected.isEmpty) {
      _selected.add(ToolSearchFilter.allTools);
    }
  }

  void _toggleFilter(ToolSearchFilter filter) {
    setState(() {
      if (filter == ToolSearchFilter.allTools) {
        _selected = {ToolSearchFilter.allTools};
        return;
      }
      _selected.remove(ToolSearchFilter.allTools);
      if (_selected.contains(filter)) {
        _selected.remove(filter);
        if (_selected.isEmpty) {
          _selected.add(ToolSearchFilter.allTools);
        }
      } else {
        _selected.add(filter);
      }
    });
  }

  Widget _buildChipGroup(String title, List<ToolSearchFilter> items) {
    final primary = AppColors.primaryColor(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w800,
            letterSpacing: 0.5,
            color: AppColors.textSecondaryColor(context),
          ),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: items.map((filter) {
            final isOn = _selected.contains(filter);
            return FilterChip(
              label: Text(
                filter.label,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: isOn ? FontWeight.w700 : FontWeight.w500,
                  color: isOn ? Colors.white : AppColors.textColor(context),
                ),
              ),
              selected: isOn,
              showCheckmark: true,
              checkmarkColor: Colors.white,
              selectedColor: primary,
              backgroundColor: AppColors.elevatedSurfaceColor(context),
              side: BorderSide(
                color: isOn ? primary : AppColors.borderColor(context),
              ),
              onSelected: (_) => _toggleFilter(filter),
            );
          }).toList(),
        ),
        const SizedBox(height: 16),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final primary = AppColors.primaryColor(context);
    final appliedCount = _selected
        .where((f) => f != ToolSearchFilter.allTools)
        .length;

    return Container(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.of(context).size.height * 0.82,
      ),
      decoration: BoxDecoration(
        color: AppColors.surfaceCardColor(context),
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
      ),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(height: 10),
            Container(
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                color: AppColors.borderColor(context),
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 14, 16, 8),
              child: Row(
                children: [
                  Icon(Icons.tune_rounded, color: primary),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'Filter Tools${appliedCount > 0 ? ' ($appliedCount active)' : ''}',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                        color: AppColors.textColor(context),
                      ),
                    ),
                  ),
                  TextButton(
                    onPressed: () {
                      setState(() {
                        _selected = {ToolSearchFilter.allTools};
                      });
                    },
                    child: const Text('Clear All'),
                  ),
                ],
              ),
            ),
            const Divider(height: 1),
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(20, 14, 20, 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _buildChipGroup('ALL', [ToolSearchFilter.allTools]),
                    _buildChipGroup('DOCUMENT & FORMAT TOOLS', [
                      ToolSearchFilter.pdfTools,
                      ToolSearchFilter.imageTools,
                      ToolSearchFilter.wordTools,
                      ToolSearchFilter.excelTools,
                      ToolSearchFilter.powerpointTools,
                      ToolSearchFilter.conversionTools,
                      ToolSearchFilter.securityTools,
                      ToolSearchFilter.ocrTools,
                    ]),
                    _buildChipGroup('EXECUTION MODE', [
                      ToolSearchFilter.local,
                      ToolSearchFilter.online,
                    ]),
                    _buildChipGroup('PERSONALIZED', [
                      ToolSearchFilter.favorites,
                      ToolSearchFilter.recentlyUsed,
                    ]),
                  ],
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 10, 20, 16),
              child: Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () {
                        Navigator.of(context).pop(<ToolSearchFilter>{});
                      },
                      style: OutlinedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(vertical: 14),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      child: const Text('Clear All'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    flex: 2,
                    child: ElevatedButton(
                      onPressed: () {
                        final out = Set<ToolSearchFilter>.from(_selected)
                          ..remove(ToolSearchFilter.allTools);
                        Navigator.of(context).pop(out);
                      },
                      style: ElevatedButton.styleFrom(
                        backgroundColor: primary,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 14),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      child: const Text(
                        'Apply Filters',
                        style: TextStyle(fontWeight: FontWeight.w700),
                      ),
                    ),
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
