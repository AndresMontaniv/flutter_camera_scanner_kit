import 'dart:ui' show SemanticsHitTestBehavior;

import 'package:material_ui/material_ui.dart';

const double _initialSheetSize = 0.5;
const double _minSheetSize = 0.3;
const double _maxSheetSize = 0.9;

// Timing and curve of Material's own modal bottom sheet.
const Duration _enterDuration = Duration(milliseconds: 250);
const Duration _exitDuration = Duration(milliseconds: 200);
const Curve _sheetCurve = Easing.legacyDecelerate;

/// Opens the draggable sheet that lists the scanned items.
///
/// Stands in for `showModalBottomSheet`, which throws "No MaterialLocalizations
/// found" whenever the host's `MaterialApp` comes from the other Material
/// library (`flutter/material.dart` versus `material_ui`). This route reads the
/// localizations only if they are there, so it opens under either host.
///
/// For the same reason, [builder] must not use widgets that *require*
/// `MaterialLocalizations` (`showDragHandle`, `BackButton`, …).
///
/// The [ScrollController] given to [builder] has to drive the list, so that
/// dragging the list resizes the sheet and, at its minimum size, closes it.
void showScanListSheet(
  BuildContext context, {
  required ScrollableWidgetBuilder builder,
}) {
  final navigator = Navigator.of(context);
  navigator.push(
    _ScanListSheetRoute(
      builder: builder,
      capturedThemes: InheritedTheme.capture(
        from: context,
        to: navigator.context,
      ),
      localizations:
          Localizations.of<MaterialLocalizations>(
            context,
            MaterialLocalizations,
          ) ??
          const DefaultMaterialLocalizations(),
    ),
  );
}

class _ScanListSheetRoute extends PopupRoute<void> {
  _ScanListSheetRoute({
    required this.builder,
    required this.capturedThemes,
    required this.localizations,
  });

  final ScrollableWidgetBuilder builder;
  final CapturedThemes capturedThemes;

  /// Labels for assistive technology; English when the host has none.
  final MaterialLocalizations localizations;

  /// Keeps the barrier's semantics node out of the area the sheet covers.
  final ValueNotifier<EdgeInsets> _barrierClip = ValueNotifier<EdgeInsets>(
    EdgeInsets.zero,
  );

  // What `flutter/material.dart` used. The `material_ui` default is lighter.
  @override
  Color get barrierColor => Colors.black54;

  @override
  bool get barrierDismissible => true;

  @override
  String get barrierLabel => localizations.scrimLabel;

  @override
  Duration get transitionDuration => _enterDuration;

  @override
  Duration get reverseTransitionDuration => _exitDuration;

  @override
  void dispose() {
    _barrierClip.dispose();
    super.dispose();
  }

  @override
  Widget buildModalBarrier() {
    return AnimatedModalBarrier(
      color: animation!.drive(
        ColorTween(
          begin: barrierColor.withValues(alpha: 0.0),
          end: barrierColor,
        ).chain(CurveTween(curve: barrierCurve)),
      ),
      dismissible: barrierDismissible,
      semanticsLabel: barrierLabel,
      barrierSemanticsDismissible: semanticsDismissible,
      clipDetailsNotifier: _barrierClip,
      semanticsOnTapHint: localizations.scrimOnTapHint(
        localizations.bottomSheetLabel,
      ),
    );
  }

  @override
  Widget buildPage(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
  ) {
    return capturedThemes.wrap(
      Semantics(
        hitTestBehavior: SemanticsHitTestBehavior.opaque,
        child: DisplayFeatureSubScreen(
          child: Builder(
            builder: (context) => MediaQuery.removePadding(
              context: context,
              // The sheet never reaches the status bar.
              removeTop: true,
              child: _ScanListSheet(
                route: this,
                animationController: controller!,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ScanListSheet extends StatefulWidget {
  const _ScanListSheet({
    required this.route,
    required this.animationController,
  });

  final _ScanListSheetRoute route;
  final AnimationController animationController;

  @override
  State<_ScanListSheet> createState() => _ScanListSheetState();
}

class _ScanListSheetState extends State<_ScanListSheet> {
  /// How far the sheet has slid in. Curved while animating, linear while a
  /// finger drags it so that it tracks the finger exactly.
  late final ProxyAnimation _progress;
  late CurvedAnimation _curved;

  @override
  void initState() {
    super.initState();
    _curved = CurvedAnimation(
      parent: widget.animationController,
      curve: _sheetCurve,
    );
    _progress = ProxyAnimation(_curved);
  }

  @override
  void dispose() {
    _progress.parent = null;
    _curved.dispose();
    super.dispose();
  }

  void _onDragStart(DragStartDetails details) {
    _progress.parent = widget.animationController;
  }

  void _onDragEnd(DragEndDetails details, {required bool isClosing}) {
    // Resume the curve from where the finger let go, without a jump.
    final previous = _curved;
    _curved = CurvedAnimation(
      parent: widget.animationController,
      curve: Split(widget.animationController.value, endCurve: _sheetCurve),
    );
    _progress.parent = _curved;
    previous.dispose();
  }

  /// Called by [BottomSheet] when it is dragged or flung down, and when the
  /// [DraggableScrollableSheet] reaches its minimum size. The latter can report
  /// more than once, and only the first may pop: the next route down is the
  /// scanner itself.
  void _onClosing() {
    if (widget.route.isCurrent) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    return Semantics(
      scopesRoute: true,
      namesRoute: true,
      explicitChildNodes: true,
      label: switch (Theme.of(context).platform) {
        TargetPlatform.iOS || TargetPlatform.macOS => '',
        _ => widget.route.localizations.dialogLabel,
      },
      child: Theme(
        data: ThemeData(
          useMaterial3: true,
          colorScheme: ColorScheme.fromSeed(seedColor: Colors.blue),
        ),
        child: ClipRect(
          child: CustomSingleChildLayout(
            delegate: _SheetLayout(
              progress: _progress,
              barrierClip: widget.route._barrierClip,
            ),
            child: BottomSheet(
              animationController: widget.animationController,
              // The drag handle is the one part of BottomSheet that requires
              // MaterialLocalizations.
              showDragHandle: false,
              backgroundColor: Colors.transparent,
              elevation: 0,
              onDragStart: _onDragStart,
              onDragEnd: _onDragEnd,
              onClosing: _onClosing,
              builder: (_) => DraggableScrollableSheet(
                initialChildSize: _initialSheetSize,
                minChildSize: _minSheetSize,
                maxChildSize: _maxSheetSize,
                expand: false,
                builder: (context, scrollController) => Material(
                  color: Colors.white,
                  shape: const RoundedRectangleBorder(
                    borderRadius: BorderRadius.vertical(
                      top: Radius.circular(20),
                    ),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: widget.route.builder(context, scrollController),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Anchors the sheet to the bottom edge and slides it in with [progress].
class _SheetLayout extends SingleChildLayoutDelegate {
  _SheetLayout({required this.progress, required this.barrierClip})
    : super(relayout: progress);

  final Animation<double> progress;
  final ValueNotifier<EdgeInsets> barrierClip;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) {
    return BoxConstraints(
      minWidth: constraints.maxWidth,
      maxWidth: constraints.maxWidth,
      maxHeight: constraints.maxHeight,
    );
  }

  @override
  Offset getPositionForChild(Size size, Size childSize) {
    barrierClip.value = EdgeInsets.only(bottom: childSize.height);
    return Offset(0, size.height - childSize.height * progress.value);
  }

  @override
  bool shouldRelayout(_SheetLayout oldDelegate) {
    return progress != oldDelegate.progress ||
        barrierClip != oldDelegate.barrierClip;
  }
}
