import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/theme/jm_editor_theme.dart';
import '../models/presentation_models.dart';
import '../widgets/slide_canvas.dart';

/// Full-Screen Slideshow Mode for PowerPoint presentations.
///
/// Supports tap-left/tap-right/swipe navigation, Play/Pause auto-advance,
/// None/Fade/Push/Wipe slide transitions, and Android Back exit.
class PresentationSlideshowScreen extends StatefulWidget {
  final PresentationDeck deck;
  final int initialSlideIndex;

  const PresentationSlideshowScreen({
    super.key,
    required this.deck,
    this.initialSlideIndex = 0,
  });

  @override
  State<PresentationSlideshowScreen> createState() =>
      _PresentationSlideshowScreenState();
}

class _PresentationSlideshowScreenState
    extends State<PresentationSlideshowScreen> {
  late final List<PresentationSlide> _visibleSlides;
  late int _currentIndex;
  bool _showControls = false;
  bool _isPlaying = false;
  bool _navigatingForward = true;
  Timer? _autoPlayTimer;

  @override
  void initState() {
    super.initState();
    final unhidden = widget.deck.slides.where((s) => !s.isHidden).toList();
    _visibleSlides = unhidden.isNotEmpty ? unhidden : widget.deck.slides;
    _currentIndex = widget.initialSlideIndex.clamp(
      0,
      (_visibleSlides.length - 1).clamp(0, 9999),
    );
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
  }

  @override
  void dispose() {
    _autoPlayTimer?.cancel();
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    super.dispose();
  }

  void _nextSlide() {
    if (_currentIndex < _visibleSlides.length - 1) {
      setState(() {
        _navigatingForward = true;
        _currentIndex += 1;
      });
    } else if (_isPlaying) {
      _stopAutoPlay();
    }
  }

  void _previousSlide() {
    if (_currentIndex > 0) {
      setState(() {
        _navigatingForward = false;
        _currentIndex -= 1;
      });
    }
  }

  void _toggleAutoPlay() {
    if (_isPlaying) {
      _stopAutoPlay();
    } else {
      setState(() => _isPlaying = true);
      _autoPlayTimer = Timer.periodic(const Duration(seconds: 5), (_) {
        if (!mounted) return;
        _nextSlide();
      });
    }
  }

  void _stopAutoPlay() {
    _autoPlayTimer?.cancel();
    _autoPlayTimer = null;
    if (mounted) {
      setState(() => _isPlaying = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final slide = _visibleSlides[_currentIndex];
    final transition = slide.transition;

    return PopScope(
      canPop: true,
      child: Scaffold(
        backgroundColor: Colors.black,
        body: SafeArea(
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onHorizontalDragEnd: (details) {
              final velocity = details.primaryVelocity ?? 0;
              if (velocity < -250) {
                _nextSlide();
              } else if (velocity > 250) {
                _previousSlide();
              }
            },
            onTapUp: (details) {
              final width = MediaQuery.of(context).size.width;
              final dx = details.localPosition.dx;
              if (dx < width * 0.25) {
                _previousSlide();
              } else if (dx > width * 0.75) {
                _nextSlide();
              } else {
                setState(() => _showControls = !_showControls);
              }
            },
            child: Stack(
              children: [
                Center(
                  child: Padding(
                    padding: const EdgeInsets.all(8),
                    child: AnimatedSwitcher(
                      duration: transition == SlideTransitionType.none
                          ? Duration.zero
                          : const Duration(milliseconds: 350),
                      transitionBuilder: (child, animation) {
                        switch (transition) {
                          case SlideTransitionType.none:
                            return child;
                          case SlideTransitionType.fade:
                            return FadeTransition(
                              opacity: animation,
                              child: child,
                            );
                          case SlideTransitionType.push:
                            final begin = _navigatingForward
                                ? const Offset(1.0, 0.0)
                                : const Offset(-1.0, 0.0);
                            return SlideTransition(
                              position:
                                  Tween<Offset>(
                                    begin: begin,
                                    end: Offset.zero,
                                  ).animate(
                                    CurvedAnimation(
                                      parent: animation,
                                      curve: Curves.easeOutCubic,
                                    ),
                                  ),
                              child: child,
                            );
                          case SlideTransitionType.wipe:
                            return ClipRect(
                              child: SizeTransition(
                                sizeFactor: animation,
                                axis: Axis.horizontal,
                                axisAlignment: _navigatingForward ? -1.0 : 1.0,
                                child: child,
                              ),
                            );
                        }
                      },
                      child: InteractiveViewer(
                        key: ValueKey(
                          'slideshow_slide_${slide.id}_$_currentIndex',
                        ),
                        minScale: 1.0,
                        maxScale: 3.0,
                        child: SlideCanvas(
                          slide: slide,
                          slideWidth: widget.deck.slideWidth,
                          slideHeight: widget.deck.slideHeight,
                        ),
                      ),
                    ),
                  ),
                ),

                // Minimal tap-to-toggle overlay controls
                if (_showControls)
                  Positioned(
                    top: 12,
                    left: 16,
                    right: 16,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.72),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Row(
                        children: [
                          IconButton(
                            key: const ValueKey('slideshow_exit_btn'),
                            onPressed: () => Navigator.of(context).pop(),
                            icon: const Icon(
                              Icons.close_rounded,
                              color: Colors.white,
                            ),
                            tooltip: 'Exit Slideshow',
                          ),
                          Expanded(
                            child: Text(
                              'Slide ${_currentIndex + 1} / ${_visibleSlides.length}',
                              style: const TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.w600,
                                fontSize: 14,
                              ),
                              textAlign: TextAlign.center,
                            ),
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color: JmEditorTheme.forestGreen.withValues(
                                alpha: 0.85,
                              ),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Text(
                              transition.label,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),

                if (_showControls)
                  Positioned(
                    bottom: 18,
                    left: 0,
                    right: 0,
                    child: Center(
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.72),
                          borderRadius: BorderRadius.circular(24),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            IconButton(
                              key: const ValueKey('slideshow_prev_btn'),
                              onPressed: _currentIndex > 0
                                  ? _previousSlide
                                  : null,
                              icon: Icon(
                                Icons.chevron_left_rounded,
                                color: _currentIndex > 0
                                    ? Colors.white
                                    : Colors.white38,
                              ),
                            ),
                            IconButton(
                              key: const ValueKey('slideshow_play_pause_btn'),
                              onPressed: _toggleAutoPlay,
                              icon: Icon(
                                _isPlaying
                                    ? Icons.pause_circle_filled_rounded
                                    : Icons.play_circle_filled_rounded,
                                color: const Color(0xFF4ADE80),
                                size: 30,
                              ),
                              tooltip: _isPlaying ? 'Pause' : 'Auto-advance',
                            ),
                            IconButton(
                              key: const ValueKey('slideshow_next_btn'),
                              onPressed:
                                  _currentIndex < _visibleSlides.length - 1
                                  ? _nextSlide
                                  : null,
                              icon: Icon(
                                Icons.chevron_right_rounded,
                                color: _currentIndex < _visibleSlides.length - 1
                                    ? Colors.white
                                    : Colors.white38,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
