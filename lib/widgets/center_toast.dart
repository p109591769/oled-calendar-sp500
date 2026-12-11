import 'package:flutter/material.dart';

OverlayEntry? _activeToastEntry;

/// Displays a dark-themed, rounded, centered floating toast that fades in,
/// lingers briefly, and slowly fades out transparently.
/// Wrapped in [IgnorePointer] so it never blocks tapping calendar days or UI underneath.
void showCenterToast(
  BuildContext context,
  String message, {
  Duration holdDuration = const Duration(milliseconds: 1100),
  Duration fadeOutDuration = const Duration(milliseconds: 950),
}) {
  final overlay = Overlay.maybeOf(context, rootOverlay: true);
  if (overlay == null) return;

  _dismissActiveToast();

  late final OverlayEntry entry;
  entry = OverlayEntry(
    builder: (_) => _CenterToastOverlay(
      message: message,
      holdDuration: holdDuration,
      fadeOutDuration: fadeOutDuration,
      onFinished: () {
        if (_activeToastEntry == entry) {
          _activeToastEntry = null;
        }
        if (entry.mounted) {
          entry.remove();
        }
      },
    ),
  );

  _activeToastEntry = entry;
  overlay.insert(entry);
}

void _dismissActiveToast() {
  final prev = _activeToastEntry;
  _activeToastEntry = null;
  if (prev != null && prev.mounted) {
    prev.remove();
  }
}

class _CenterToastOverlay extends StatefulWidget {
  final String message;
  final Duration holdDuration;
  final Duration fadeOutDuration;
  final VoidCallback onFinished;

  const _CenterToastOverlay({
    required this.message,
    required this.holdDuration,
    required this.fadeOutDuration,
    required this.onFinished,
  });

  @override
  State<_CenterToastOverlay> createState() => _CenterToastOverlayState();
}

class _CenterToastOverlayState extends State<_CenterToastOverlay>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;
  late final Animation<double> _opacity;
  late final Animation<double> _scale;

  @override
  void initState() {
    super.initState();
    const fadeInMs = 180;
    final holdMs = widget.holdDuration.inMilliseconds;
    final fadeOutMs = widget.fadeOutDuration.inMilliseconds;
    final totalMs = fadeInMs + holdMs + fadeOutMs;

    _ctrl = AnimationController(
      vsync: this,
      duration: Duration(milliseconds: totalMs),
    );

    _opacity = TweenSequence<double>([
      TweenSequenceItem(
        tween: Tween(begin: 0.0, end: 1.0)
            .chain(CurveTween(curve: Curves.easeOut)),
        weight: fadeInMs.toDouble(),
      ),
      TweenSequenceItem(
        tween: ConstantTween<double>(1.0),
        weight: holdMs.toDouble(),
      ),
      TweenSequenceItem(
        tween: Tween(begin: 1.0, end: 0.0)
            .chain(CurveTween(curve: Curves.easeOutCubic)),
        weight: fadeOutMs.toDouble(),
      ),
    ]).animate(_ctrl);

    _scale = TweenSequence<double>([
      TweenSequenceItem(
        tween: Tween(begin: 0.94, end: 1.0)
            .chain(CurveTween(curve: Curves.easeOut)),
        weight: fadeInMs.toDouble(),
      ),
      TweenSequenceItem(
        tween: ConstantTween<double>(1.0),
        weight: (holdMs + fadeOutMs).toDouble(),
      ),
    ]).animate(_ctrl);

    _ctrl.addStatusListener((status) {
      if (status == AnimationStatus.completed) {
        widget.onFinished();
      }
    });
    _ctrl.forward();
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Positioned.fill(
      child: IgnorePointer(
        ignoring: true,
        child: Center(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 28),
            child: FadeTransition(
              opacity: _opacity,
              child: ScaleTransition(
                scale: _scale,
                child: Material(
                  type: MaterialType.transparency,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 300),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 20,
                        vertical: 12,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xEB1C1C22),
                        borderRadius: BorderRadius.circular(18),
                        border: Border.all(
                          color: const Color(0xFF353542),
                          width: 1,
                        ),
                        boxShadow: const [
                          BoxShadow(
                            color: Color(0x99000000),
                            blurRadius: 20,
                            offset: Offset(0, 6),
                          ),
                        ],
                      ),
                      child: Text(
                        widget.message,
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          fontSize: 14.5,
                          height: 1.35,
                          fontWeight: FontWeight.w500,
                          color: Color(0xFFF3F4F6),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
