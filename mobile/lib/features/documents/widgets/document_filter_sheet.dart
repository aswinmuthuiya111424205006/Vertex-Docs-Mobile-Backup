import 'package:flutter/material.dart';

import '../../../core/constants/app_colors.dart';
import '../models/document_search_models.dart';

/// Modern Material 3 Filter Bottom Sheet for Home & Documents search.
/// Supports file formats, vault storage locations, file size presets,
/// created/modified date presets, specific month selection, and custom date ranges.
class DocumentFilterSheet extends StatefulWidget {
  final DocumentFilterState initialState;
  final bool showCloudFilter;

  const DocumentFilterSheet({
    super.key,
    required this.initialState,
    this.showCloudFilter = true,
  });

  static Future<DocumentFilterState?> show(
    BuildContext context, {
    required DocumentFilterState initialState,
    bool showCloudFilter = true,
  }) {
    return showModalBottomSheet<DocumentFilterState>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => DocumentFilterSheet(
        initialState: initialState,
        showCloudFilter: showCloudFilter,
      ),
    );
  }

  @override
  State<DocumentFilterSheet> createState() => _DocumentFilterSheetState();
}

class _DocumentFilterSheetState extends State<DocumentFilterSheet> {
  late Set<DocumentSearchFilter> _categories;
  late DocumentSizeFilter _sizeFilter;
  late DocumentDateFilter _dateFilter;
  late DocumentDateTarget _dateTarget;
  int? _specificMonth;
  DateTimeRange? _customRange;

  static const _monthLabels = <int, String>{
    1: 'January',
    2: 'February',
    3: 'March',
    4: 'April',
    5: 'May',
    6: 'June',
    7: 'July',
    8: 'August',
    9: 'September',
    10: 'October',
    11: 'November',
    12: 'December',
  };

  @override
  void initState() {
    super.initState();
    _categories = Set<DocumentSearchFilter>.from(
      widget.initialState.categories,
    );
    if (_categories.isEmpty) {
      _categories.add(DocumentSearchFilter.all);
    }
    _sizeFilter = widget.initialState.sizeFilter;
    _dateFilter = widget.initialState.dateFilter;
    _dateTarget = widget.initialState.dateTarget;
    _specificMonth = widget.initialState.specificMonth;
    _customRange = widget.initialState.customRange;
  }

  void _toggleCategory(DocumentSearchFilter filter) {
    setState(() {
      if (filter == DocumentSearchFilter.all) {
        _categories = {DocumentSearchFilter.all};
        return;
      }
      _categories.remove(DocumentSearchFilter.all);
      if (_categories.contains(filter)) {
        _categories.remove(filter);
        if (_categories.isEmpty) {
          _categories.add(DocumentSearchFilter.all);
        }
      } else {
        _categories.add(filter);
      }
    });
  }

  void _resetAll() {
    setState(() {
      _categories = {DocumentSearchFilter.all};
      _sizeFilter = DocumentSizeFilter.any;
      _dateFilter = DocumentDateFilter.any;
      _dateTarget = DocumentDateTarget.modified;
      _specificMonth = null;
      _customRange = null;
    });
  }

  Future<void> _pickCustomRange() async {
    final now = DateTime.now();
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(now.year - 5),
      lastDate: DateTime(now.year + 1),
      initialDateRange:
          _customRange ??
          DateTimeRange(start: now.subtract(const Duration(days: 7)), end: now),
    );
    if (picked != null && mounted) {
      setState(() {
        _customRange = picked;
        _dateFilter = DocumentDateFilter.customRange;
      });
    }
  }

  Widget _buildSectionTitle(String title) {
    return Text(
      title,
      style: TextStyle(
        fontSize: 11.5,
        fontWeight: FontWeight.w800,
        letterSpacing: 0.6,
        color: AppColors.textSecondaryColor(context),
      ),
    );
  }

  Widget _buildCategoryChips(List<DocumentSearchFilter> items) {
    final primary = AppColors.primaryColor(context);
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: items.map((filter) {
        final selected = _categories.contains(filter);
        return FilterChip(
          label: Text(
            filter.label,
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
              color: selected ? Colors.white : AppColors.textColor(context),
            ),
          ),
          selected: selected,
          showCheckmark: true,
          checkmarkColor: Colors.white,
          selectedColor: primary,
          backgroundColor: AppColors.elevatedSurfaceColor(context),
          side: BorderSide(
            color: selected ? primary : AppColors.borderColor(context),
          ),
          onSelected: (_) => _toggleCategory(filter),
        );
      }).toList(),
    );
  }

  @override
  Widget build(BuildContext context) {
    final primary = AppColors.primaryColor(context);
    final previewState = DocumentFilterState(
      categories: _categories,
      sizeFilter: _sizeFilter,
      dateFilter: _dateFilter,
      dateTarget: _dateTarget,
      specificMonth: _specificMonth,
      customRange: _customRange,
    );
    final activeCount = previewState.activeFilterCount;

    return Container(
      key: const ValueKey('document_filter_bottom_sheet'),
      constraints: BoxConstraints(
        maxHeight: MediaQuery.of(context).size.height * 0.86,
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
                      'Filter Documents${activeCount > 0 ? ' ($activeCount active)' : ''}',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                        color: AppColors.textColor(context),
                      ),
                    ),
                  ),
                  TextButton(
                    key: const ValueKey('doc_filter_reset_top_btn'),
                    onPressed: _resetAll,
                    child: const Text('Reset'),
                  ),
                ],
              ),
            ),
            const Divider(height: 1),
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(20, 14, 20, 10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _buildSectionTitle('ALL & FILE FORMATS'),
                    const SizedBox(height: 8),
                    _buildCategoryChips([
                      DocumentSearchFilter.all,
                      DocumentSearchFilter.pdf,
                      DocumentSearchFilter.word,
                      DocumentSearchFilter.excel,
                      DocumentSearchFilter.powerpoint,
                      DocumentSearchFilter.images,
                      DocumentSearchFilter.text,
                      DocumentSearchFilter.drafts,
                    ]),
                    const SizedBox(height: 16),

                    _buildSectionTitle('STORAGE & ACTIVITY'),
                    const SizedBox(height: 8),
                    _buildCategoryChips([
                      DocumentSearchFilter.localVault,
                      if (widget.showCloudFilter)
                        DocumentSearchFilter.cloudVault,
                      DocumentSearchFilter.favorites,
                      DocumentSearchFilter.recentlyOpened,
                    ]),
                    const SizedBox(height: 16),

                    _buildSectionTitle('FILE SIZE'),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: DocumentSizeFilter.values.map((size) {
                        final isOn = _sizeFilter == size;
                        return ChoiceChip(
                          label: Text(
                            size.label,
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: isOn
                                  ? FontWeight.w700
                                  : FontWeight.w500,
                              color: isOn
                                  ? Colors.white
                                  : AppColors.textColor(context),
                            ),
                          ),
                          selected: isOn,
                          selectedColor: primary,
                          backgroundColor: AppColors.elevatedSurfaceColor(
                            context,
                          ),
                          side: BorderSide(
                            color: isOn
                                ? primary
                                : AppColors.borderColor(context),
                          ),
                          onSelected: (_) {
                            setState(() => _sizeFilter = size);
                          },
                        );
                      }).toList(),
                    ),
                    const SizedBox(height: 16),

                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        _buildSectionTitle('DATE FILTER'),
                        SegmentedButton<DocumentDateTarget>(
                          segments: const [
                            ButtonSegment(
                              value: DocumentDateTarget.modified,
                              label: Text(
                                'Modified',
                                style: TextStyle(fontSize: 11),
                              ),
                            ),
                            ButtonSegment(
                              value: DocumentDateTarget.created,
                              label: Text(
                                'Created',
                                style: TextStyle(fontSize: 11),
                              ),
                            ),
                          ],
                          selected: {_dateTarget},
                          onSelectionChanged: (s) {
                            setState(() => _dateTarget = s.first);
                          },
                          style: ButtonStyle(
                            visualDensity: VisualDensity.compact,
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: DocumentDateFilter.values.map((preset) {
                        final isOn = _dateFilter == preset;
                        return ChoiceChip(
                          label: Text(
                            preset == DocumentDateFilter.specificMonth &&
                                    _specificMonth != null
                                ? _monthLabels[_specificMonth!] ?? preset.label
                                : preset.label,
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: isOn
                                  ? FontWeight.w700
                                  : FontWeight.w500,
                              color: isOn
                                  ? Colors.white
                                  : AppColors.textColor(context),
                            ),
                          ),
                          selected: isOn,
                          selectedColor: primary,
                          backgroundColor: AppColors.elevatedSurfaceColor(
                            context,
                          ),
                          side: BorderSide(
                            color: isOn
                                ? primary
                                : AppColors.borderColor(context),
                          ),
                          onSelected: (_) {
                            if (preset == DocumentDateFilter.customRange) {
                              _pickCustomRange();
                              return;
                            }
                            setState(() {
                              _dateFilter = preset;
                              if (preset == DocumentDateFilter.specificMonth) {
                                _specificMonth ??= DateTime.now().month;
                              }
                            });
                          },
                        );
                      }).toList(),
                    ),
                    if (_dateFilter == DocumentDateFilter.specificMonth) ...[
                      const SizedBox(height: 10),
                      DropdownButtonFormField<int>(
                        initialValue: _specificMonth ?? DateTime.now().month,
                        decoration: InputDecoration(
                          labelText: 'Select Month',
                          isDense: true,
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        items: _monthLabels.entries
                            .map(
                              (e) => DropdownMenuItem<int>(
                                value: e.key,
                                child: Text(e.value),
                              ),
                            )
                            .toList(),
                        onChanged: (m) {
                          if (m != null) setState(() => _specificMonth = m);
                        },
                      ),
                    ],
                  ],
                ),
              ),
            ),
            const Divider(height: 1),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 10, 20, 16),
              child: Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      key: const ValueKey('doc_filter_reset_btn'),
                      onPressed: _resetAll,
                      style: OutlinedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(vertical: 14),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      child: const Text('Reset'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    flex: 2,
                    child: ElevatedButton(
                      key: const ValueKey('doc_filter_apply_btn'),
                      onPressed: () {
                        Navigator.of(context).pop(previewState);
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
