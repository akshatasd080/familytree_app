import 'package:flutter/material.dart';

class Breakpoints {
  static const double phone = 480;
  static const double tablet = 840;
}

extension ResponsiveContext on BuildContext {
  Size get screen => MediaQuery.sizeOf(this);
  double get width => screen.width;
  bool get isPhone => width < Breakpoints.phone;
  bool get isTablet => width >= Breakpoints.phone && width < Breakpoints.tablet;
  bool get isWide => width >= Breakpoints.tablet;

  EdgeInsets get pagePadding => EdgeInsets.symmetric(
        horizontal: isWide ? 28 : (isTablet ? 20 : 16),
        vertical: 12,
      );

  int gridCount({int phone = 1, int tablet = 2, int wide = 3}) {
    if (isWide) return wide;
    if (isTablet) return tablet;
    return phone;
  }

  double get contentMaxWidth => isWide ? 1100 : (isTablet ? 720 : width);
}

/// Centers content and caps width on large screens.
class ResponsiveBody extends StatelessWidget {
  const ResponsiveBody({
    super.key,
    required this.child,
    this.padding,
    this.maxWidth,
  });

  final Widget child;
  final EdgeInsets? padding;
  final double? maxWidth;

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: maxWidth ?? context.contentMaxWidth,
        ),
        child: Padding(
          padding: padding ?? context.pagePadding,
          child: child,
        ),
      ),
    );
  }
}

/// Stacks children on narrow widths; places them side-by-side when wide enough.
class ResponsiveSplit extends StatelessWidget {
  const ResponsiveSplit({
    super.key,
    required this.primary,
    required this.secondary,
    this.breakpoint = Breakpoints.tablet,
    this.primaryFlex = 3,
    this.secondaryFlex = 2,
    this.gap = 16,
    this.primaryHeightFraction = 0.58,
  });

  final Widget primary;
  final Widget secondary;
  final double breakpoint;
  final int primaryFlex;
  final int secondaryFlex;
  final double gap;
  final double primaryHeightFraction;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final sideBySide = constraints.maxWidth >= breakpoint;
        if (sideBySide) {
          return Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(flex: primaryFlex, child: primary),
              SizedBox(width: gap),
              Expanded(flex: secondaryFlex, child: secondary),
            ],
          );
        }
        final h = constraints.maxHeight.isFinite
            ? constraints.maxHeight
            : MediaQuery.sizeOf(context).height;
        return Column(
          children: [
            SizedBox(
              height: (h * primaryHeightFraction).clamp(220.0, h * 0.7),
              child: primary,
            ),
            SizedBox(height: gap),
            Expanded(child: secondary),
          ],
        );
      },
    );
  }
}

/// Two form fields that stack on phones and sit in a row on larger screens.
class ResponsiveFormRow extends StatelessWidget {
  const ResponsiveFormRow({
    super.key,
    required this.left,
    required this.right,
    this.spacing = 10,
    this.breakpoint = Breakpoints.phone,
  });

  final Widget left;
  final Widget right;
  final double spacing;
  final double breakpoint;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth < breakpoint) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              left,
              SizedBox(height: spacing),
              right,
            ],
          );
        }
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: left),
            SizedBox(width: spacing),
            Expanded(child: right),
          ],
        );
      },
    );
  }
}
