import 'package:flutter/material.dart';

class ResponsiveScrollArea extends StatefulWidget {
  final Widget child;
  final bool enableHorizontal;
  final EdgeInsetsGeometry? padding;

  const ResponsiveScrollArea({
    super.key,
    required this.child,
    this.enableHorizontal = true,
    this.padding,
  });

  @override
  State<ResponsiveScrollArea> createState() => _ResponsiveScrollAreaState();
}

class _ResponsiveScrollAreaState extends State<ResponsiveScrollArea> {
  final ScrollController _verticalController = ScrollController();
  final ScrollController _horizontalController = ScrollController();

  @override
  void dispose() {
    _verticalController.dispose();
    _horizontalController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    Widget content = widget.child;

    if (widget.enableHorizontal) {
      content = Scrollbar(
        controller: _horizontalController,
        thumbVisibility: true,
        trackVisibility: true,
        notificationPredicate: (notif) => notif.depth == 1,
        child: SingleChildScrollView(
          controller: _horizontalController,
          scrollDirection: Axis.horizontal,
          child: content,
        ),
      );
    }

    return Scrollbar(
      controller: _verticalController,
      thumbVisibility: true,
      trackVisibility: true,
      child: SingleChildScrollView(
        controller: _verticalController,
        scrollDirection: Axis.vertical,
        padding: widget.padding,
        child: content,
      ),
    );
  }
}
