import 'package:flutter/material.dart';

class SkulColors {
  SkulColors._();

  static const Color navy = Color(0xFF0B2942);
  static const Color navyDeep = Color(0xFF071E32);
  static const Color navySoft = Color(0xFF154B75);
  static const Color teal = Color(0xFF00A896);
  static const Color tealSoft = Color(0xFFE6F7F5);
  static const Color bg = Color(0xFFF4F7FB);
  static const Color surface = Colors.white;
  static const Color surfaceMuted = Color(0xFFF8FAFC);
  static const Color border = Color(0xFFE2E8F0);
  static const Color textPrimary = Color(0xFF0F172A);
  static const Color textSecondary = Color(0xFF334155);
  static const Color textMuted = Color(0xFF64748B);
  static const Color success = Color(0xFF047857);
  static const Color warning = Color(0xFFB45309);
  static const Color danger = Color(0xFFB91C1C);
}

class SkulResponsive {
  SkulResponsive._();

  static double width(BuildContext context) => MediaQuery.of(context).size.width;
  static bool isPhone(BuildContext context) => width(context) < 650;
  static bool isCompactPhone(BuildContext context) => width(context) < 380;
  static bool isTablet(BuildContext context) {
    final w = width(context);
    return w >= 650 && w < 1024;
  }

  static bool isDesktop(BuildContext context) => width(context) >= 1024;

  static EdgeInsets pagePadding(BuildContext context) => EdgeInsets.all(
        isPhone(context) ? 12 : 22,
      );

  static double dialogWidth(BuildContext context, {double desktopMax = 520}) {
    final w = width(context);
    if (w < 600) return w - 48;
    return w < desktopMax + 64 ? w - 64 : desktopMax;
  }
}

/// Automatically places children side-by-side on wide screens and stacks them
/// vertically on narrow phones so inputs & dropdowns never overflow.
class ResponsiveFieldRow extends StatelessWidget {
  final List<Widget> children;
  final double spacing;
  final double runSpacing;
  final double breakpoint;

  const ResponsiveFieldRow({
    super.key,
    required this.children,
    this.spacing = 12,
    this.runSpacing = 12,
    this.breakpoint = 560,
  });

  @override
  Widget build(BuildContext context) {
    if (children.isEmpty) return const SizedBox.shrink();
    return LayoutBuilder(
      builder: (_, constraints) {
        if (constraints.maxWidth < breakpoint || children.length == 1) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              for (int i = 0; i < children.length; i++) ...[
                children[i],
                if (i < children.length - 1) SizedBox(height: runSpacing),
              ],
            ],
          );
        }
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (int i = 0; i < children.length; i++) ...[
              Expanded(child: children[i]),
              if (i < children.length - 1) SizedBox(width: spacing),
            ],
          ],
        );
      },
    );
  }
}

/// Consistent hairline-bordered white card container with auto-wrapping header.
class SkulSectionCard extends StatelessWidget {
  final String? title;
  final String? subtitle;
  final IconData? icon;
  final List<Widget> actions;
  final Widget child;
  final EdgeInsetsGeometry? padding;

  const SkulSectionCard({
    super.key,
    this.title,
    this.subtitle,
    this.icon,
    this.actions = const [],
    required this.child,
    this.padding,
  });

  @override
  Widget build(BuildContext context) {
    final phone = SkulResponsive.isPhone(context);
    final pad = padding ?? EdgeInsets.all(phone ? 14 : 20);
    final hasHeader = title != null || actions.isNotEmpty;

    return Container(
      width: double.infinity,
      padding: pad,
      decoration: BoxDecoration(
        color: SkulColors.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: SkulColors.border),
        boxShadow: [
          BoxShadow(
            color: SkulColors.navy.withValues(alpha: 0.03),
            blurRadius: 10,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (hasHeader) ...[
            LayoutBuilder(
              builder: (_, constraints) {
                final narrow = constraints.maxWidth < 520;
                final titleBlock = Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (icon != null) ...[
                      Container(
                        padding: const EdgeInsets.all(7),
                        decoration: BoxDecoration(
                          color: SkulColors.navy.withValues(alpha: 0.07),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Icon(icon, size: 17, color: SkulColors.navy),
                      ),
                      const SizedBox(width: 10),
                    ],
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (title != null)
                            Text(
                              title!,
                              style: TextStyle(
                                fontSize: phone ? 14.5 : 15.5,
                                fontWeight: FontWeight.w700,
                                color: SkulColors.navy,
                              ),
                            ),
                          if (subtitle != null) ...[
                            const SizedBox(height: 2),
                            Text(
                              subtitle!,
                              style: const TextStyle(
                                fontSize: 12,
                                color: SkulColors.textMuted,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                );

                if (narrow && actions.isNotEmpty) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      titleBlock,
                      const SizedBox(height: 10),
                      Wrap(spacing: 8, runSpacing: 8, children: actions),
                    ],
                  );
                }

                return Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Expanded(child: titleBlock),
                    if (actions.isNotEmpty) ...[
                      const SizedBox(width: 12),
                      Wrap(spacing: 8, runSpacing: 8, children: actions),
                    ],
                  ],
                );
              },
            ),
            const SizedBox(height: 12),
            const Divider(color: SkulColors.border, height: 1),
            const SizedBox(height: 14),
          ],
          child,
        ],
      ),
    );
  }
}

/// Clean page-top title & action strip that wraps neatly on narrow phones.
class SkulPageHeader extends StatelessWidget {
  final String title;
  final String? subtitle;
  final List<Widget> actions;

  const SkulPageHeader({
    super.key,
    required this.title,
    this.subtitle,
    this.actions = const [],
  });

  @override
  Widget build(BuildContext context) {
    final phone = SkulResponsive.isPhone(context);
    return Wrap(
      spacing: 12,
      runSpacing: 10,
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              title,
              style: TextStyle(
                fontSize: phone ? 17 : 20,
                fontWeight: FontWeight.w800,
                color: SkulColors.navy,
                letterSpacing: -0.2,
              ),
            ),
            if (subtitle != null) ...[
              const SizedBox(height: 2),
              Text(
                subtitle!,
                style: const TextStyle(
                  fontSize: 12.5,
                  color: SkulColors.textMuted,
                ),
              ),
            ],
          ],
        ),
        if (actions.isNotEmpty)
          Wrap(spacing: 8, runSpacing: 8, children: actions),
      ],
    );
  }
}

/// Clean compact KPI tile designed for 2-column phone grids and 4-column desktop rows.
class SkulKpiTile extends StatelessWidget {
  final String label;
  final String value;
  final String? subtitle;
  final IconData icon;
  final Color color;
  final VoidCallback? onTap;

  const SkulKpiTile({
    super.key,
    required this.label,
    required this.value,
    this.subtitle,
    required this.icon,
    required this.color,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final phone = SkulResponsive.isPhone(context);
    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Container(
          padding: EdgeInsets.all(phone ? 13 : 16),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: SkulColors.border),
            boxShadow: [
              BoxShadow(
                color: SkulColors.navy.withValues(alpha: 0.025),
                blurRadius: 8,
                offset: const Offset(0, 3),
              ),
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Container(
                    padding: EdgeInsets.all(phone ? 8 : 9),
                    decoration: BoxDecoration(
                      color: color.withValues(alpha: 0.10),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Icon(icon, color: color, size: phone ? 18 : 20),
                  ),
                  if (onTap != null)
                    Icon(
                      Icons.chevron_right_rounded,
                      size: 18,
                      color: Colors.grey.shade400,
                    ),
                ],
              ),
              SizedBox(height: phone ? 10 : 12),
              Text(
                value,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: phone ? 20 : 23,
                  fontWeight: FontWeight.w800,
                  color: SkulColors.navy,
                  letterSpacing: -0.3,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: phone ? 12 : 12.5,
                  fontWeight: FontWeight.w600,
                  color: SkulColors.textSecondary,
                ),
              ),
              if (subtitle != null && subtitle!.isNotEmpty) ...[
                const SizedBox(height: 2),
                Text(
                  subtitle!,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 10.5,
                    color: color,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Clean status pill/label for mobile list cards.
class SkulStatusTag extends StatelessWidget {
  final String text;
  final Color color;

  const SkulStatusTag({
    super.key,
    required this.text,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: color.withValues(alpha: 0.25)),
      ),
      child: Text(
        text,
        style: TextStyle(
          color: color,
          fontSize: 10.5,
          fontWeight: FontWeight.w700,
          letterSpacing: 0.2,
        ),
      ),
    );
  }
}

/// Phone-safe dialog content wrapper that prevents horizontal overflow on 320px screens.
class SkulDialogBody extends StatelessWidget {
  final Widget child;
  final double desktopWidth;

  const SkulDialogBody({
    super.key,
    required this.child,
    this.desktopWidth = 500,
  });

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: SkulResponsive.dialogWidth(context, desktopMax: desktopWidth),
      child: SingleChildScrollView(child: child),
    );
  }
}

/// Market-ready empty state card.
class SkulEmptyState extends StatelessWidget {
  final IconData icon;
  final String title;
  final String message;
  final Widget? action;

  const SkulEmptyState({
    super.key,
    required this.icon,
    required this.title,
    required this.message,
    this.action,
  });

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: SkulColors.navy.withValues(alpha: 0.06),
                shape: BoxShape.circle,
              ),
              child: Icon(icon, size: 30, color: SkulColors.navy),
            ),
            const SizedBox(height: 12),
            Text(
              title,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w700,
                color: SkulColors.navy,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              message,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 12.5,
                color: SkulColors.textMuted,
                height: 1.4,
              ),
            ),
            if (action != null) ...[
              const SizedBox(height: 14),
              action!,
            ],
          ],
        ),
      ),
    );
  }
}