import 'package:flutter/material.dart';

import '../../../core/constants/app_colors.dart';

/// Material 3 rounded search bar for PDF & Document Tools with smooth focus animation,
/// clear action, optional voice search microphone, and filter badge button.
class SmartToolSearchBar extends StatefulWidget {
  final TextEditingController controller;
  final FocusNode focusNode;
  final ValueChanged<String> onChanged;
  final ValueChanged<String>? onSubmitted;
  final VoidCallback onClear;
  final VoidCallback onFilterTap;
  final VoidCallback? onVoiceTap;
  final bool isListening;
  final int activeFilterCount;
  final String hintText;

  const SmartToolSearchBar({
    super.key,
    required this.controller,
    required this.focusNode,
    required this.onChanged,
    this.onSubmitted,
    required this.onClear,
    required this.onFilterTap,
    this.onVoiceTap,
    this.isListening = false,
    this.activeFilterCount = 0,
    this.hintText = 'Search tools, actions or file formats...',
  });

  @override
  State<SmartToolSearchBar> createState() => _SmartToolSearchBarState();
}

class _SmartToolSearchBarState extends State<SmartToolSearchBar> {
  bool _hasFocus = false;

  @override
  void initState() {
    super.initState();
    _hasFocus = widget.focusNode.hasFocus;
    widget.focusNode.addListener(_onFocusChanged);
    widget.controller.addListener(_onTextChanged);
  }

  @override
  void didUpdateWidget(covariant SmartToolSearchBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.focusNode != widget.focusNode) {
      oldWidget.focusNode.removeListener(_onFocusChanged);
      widget.focusNode.addListener(_onFocusChanged);
    }
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_onTextChanged);
      widget.controller.addListener(_onTextChanged);
    }
  }

  @override
  void dispose() {
    widget.focusNode.removeListener(_onFocusChanged);
    widget.controller.removeListener(_onTextChanged);
    super.dispose();
  }

  void _onFocusChanged() {
    if (mounted && _hasFocus != widget.focusNode.hasFocus) {
      setState(() => _hasFocus = widget.focusNode.hasFocus);
    }
  }

  void _onTextChanged() {
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final primary = AppColors.primaryColor(context);
    final isDark = AppColors.isDarkMode(context);
    final hasText = widget.controller.text.isNotEmpty;

    return AnimatedContainer(
      duration: const Duration(milliseconds: 200),
      curve: Curves.easeOutCubic,
      height: 54,
      decoration: BoxDecoration(
        color: AppColors.surfaceCardColor(context),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: _hasFocus ? primary : AppColors.borderColor(context),
          width: _hasFocus ? 1.8 : 1.0,
        ),
        boxShadow: isDark
            ? null
            : (_hasFocus
                  ? [
                      BoxShadow(
                        color: primary.withValues(alpha: 0.16),
                        blurRadius: 14,
                        offset: const Offset(0, 4),
                      ),
                    ]
                  : AppColors.subtleShadow),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 14),
      child: Row(
        children: [
          AnimatedSwitcher(
            duration: const Duration(milliseconds: 180),
            child: Icon(
              Icons.search_rounded,
              key: ValueKey(_hasFocus),
              color: _hasFocus
                  ? primary
                  : AppColors.textSecondaryColor(context),
              size: 22,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: TextField(
              key: const ValueKey('smart_tool_search_input'),
              controller: widget.controller,
              focusNode: widget.focusNode,
              textInputAction: TextInputAction.search,
              onChanged: widget.onChanged,
              onSubmitted: widget.onSubmitted,
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w500,
                color: AppColors.textColor(context),
              ),
              decoration: InputDecoration(
                hintText: widget.isListening
                    ? 'Listening... speak a tool or action'
                    : widget.hintText,
                hintStyle: TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w400,
                  color: widget.isListening
                      ? primary
                      : AppColors.textSecondaryColor(context),
                ),
                isDense: true,
                contentPadding: EdgeInsets.zero,
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                focusedBorder: InputBorder.none,
                filled: false,
              ),
            ),
          ),
          if (hasText)
            IconButton(
              key: const ValueKey('smart_tool_search_clear_btn'),
              tooltip: 'Clear search',
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
              icon: Icon(
                Icons.close_rounded,
                size: 18,
                color: AppColors.textSecondaryColor(context),
              ),
              onPressed: widget.onClear,
            ),
          if (widget.onVoiceTap != null)
            IconButton(
              key: const ValueKey('smart_tool_search_voice_btn'),
              tooltip: widget.isListening
                  ? 'Stop voice search'
                  : 'Voice search',
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints(minWidth: 34, minHeight: 34),
              icon: Icon(
                widget.isListening ? Icons.mic_rounded : Icons.mic_none_rounded,
                size: 20,
                color: widget.isListening
                    ? primary
                    : AppColors.textSecondaryColor(context),
              ),
              onPressed: widget.onVoiceTap,
            ),
          const SizedBox(width: 4),
          Container(
            height: 24,
            width: 1,
            color: AppColors.borderColor(context),
          ),
          const SizedBox(width: 8),
          InkWell(
            key: const ValueKey('smart_tool_search_filter_btn'),
            onTap: widget.onFilterTap,
            borderRadius: BorderRadius.circular(10),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
              decoration: BoxDecoration(
                color: widget.activeFilterCount > 0
                    ? primary
                    : (isDark
                          ? AppColors.darkElevatedSurface
                          : AppColors.primarySoft),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.tune_rounded,
                    size: 18,
                    color: widget.activeFilterCount > 0
                        ? Colors.white
                        : primary,
                  ),
                  if (widget.activeFilterCount > 0) ...[
                    const SizedBox(width: 4),
                    Text(
                      '${widget.activeFilterCount}',
                      style: const TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
                        color: Colors.white,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
