import 'package:flutter/material.dart';
import '../../../core/constants/app_colors.dart';
import '../../../core/utils/page_range_parser.dart';

class PageRangeSelectorWidget extends StatefulWidget {
  final int totalPages;
  final TextEditingController controller;
  final ValueChanged<List<int>> onSelectionChanged;

  const PageRangeSelectorWidget({
    super.key,
    required this.totalPages,
    required this.controller,
    required this.onSelectionChanged,
  });

  @override
  State<PageRangeSelectorWidget> createState() =>
      _PageRangeSelectorWidgetState();
}

class _PageRangeSelectorWidgetState extends State<PageRangeSelectorWidget> {
  String? _validationError;

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_handleTextChange);
  }

  @override
  void dispose() {
    widget.controller.removeListener(_handleTextChange);
    super.dispose();
  }

  void _handleTextChange() {
    final text = widget.controller.text.trim();
    if (text.isEmpty) {
      setState(() => _validationError = null);
      widget.onSelectionChanged([]);
      return;
    }

    final err = PageRangeParser.validate(text, widget.totalPages);
    setState(() => _validationError = err);

    if (err == null) {
      final pages = PageRangeParser.parse(text, widget.totalPages);
      widget.onSelectionChanged(pages);
    }
  }

  void _applyPreset(List<int> pages) {
    final formatted = PageRangeParser.format(pages);
    widget.controller.text = formatted;
  }

  @override
  Widget build(BuildContext context) {
    final half = (widget.totalPages / 2).ceil();

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(
                Icons.tune_rounded,
                size: 18,
                color: AppColors.accentViolet,
              ),
              const SizedBox(width: 8),
              const Expanded(
                child: Text(
                  'Page Selection & Ranges',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: AppColors.text,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const SizedBox(width: 8),
              Text(
                '${widget.totalPages} pages available',
                style: const TextStyle(
                  fontSize: 12,
                  color: AppColors.textSecondary,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),

          // Preset Chips
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                _buildPresetChip('All Pages', () {
                  _applyPreset(List.generate(widget.totalPages, (i) => i + 1));
                }),
                const SizedBox(width: 8),
                _buildPresetChip('Odd Pages', () {
                  final odds = List.generate(widget.totalPages, (i) => i + 1)
                      .where((p) => p.isOdd)
                      .toList();
                  _applyPreset(odds);
                }),
                const SizedBox(width: 8),
                _buildPresetChip('Even Pages', () {
                  final evens = List.generate(widget.totalPages, (i) => i + 1)
                      .where((p) => p.isEven)
                      .toList();
                  _applyPreset(evens);
                }),
                const SizedBox(width: 8),
                _buildPresetChip('Pages 1-$half', () {
                  _applyPreset(List.generate(half, (i) => i + 1));
                }),
                const SizedBox(width: 8),
                if (half < widget.totalPages)
                  _buildPresetChip('Pages ${half + 1}-${widget.totalPages}', () {
                    final secondHalf = <int>[];
                    for (int i = half + 1; i <= widget.totalPages; i++) {
                      secondHalf.add(i);
                    }
                    _applyPreset(secondHalf);
                  }),
              ],
            ),
          ),
          const SizedBox(height: 14),

          // Range Text Field
          TextField(
            controller: widget.controller,
            decoration: InputDecoration(
              hintText: 'e.g. 1-3, 5, 8-10',
              labelText: 'Custom Page Ranges',
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 14,
                vertical: 12,
              ),
              filled: true,
              fillColor: AppColors.surfaceMuted,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide.none,
              ),
              prefixIcon: const Icon(
                Icons.format_list_numbered_rounded,
                size: 20,
                color: AppColors.accentViolet,
              ),
              suffixIcon: widget.controller.text.isNotEmpty
                  ? IconButton(
                      icon: const Icon(Icons.clear, size: 18),
                      onPressed: () => widget.controller.clear(),
                    )
                  : null,
            ),
          ),

          if (_validationError != null)
            Padding(
              padding: const EdgeInsets.only(top: 8, left: 4),
              child: Row(
                children: [
                  const Icon(
                    Icons.warning_amber_rounded,
                    size: 14,
                    color: AppColors.error,
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      _validationError!,
                      style: const TextStyle(
                        fontSize: 12,
                        color: AppColors.error,
                        fontWeight: FontWeight.w500,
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

  Widget _buildPresetChip(String label, VoidCallback onTap) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: AppColors.surfaceMuted,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: AppColors.border),
        ),
        child: Text(
          label,
          style: const TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w600,
            color: AppColors.text,
          ),
        ),
      ),
    );
  }
}
