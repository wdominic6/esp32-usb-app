import 'package:material_ui/material_ui.dart';

import '../../theme/lab_theme.dart';

enum LabTone { info, warning, error, success }

/// Flat hardware-lab card with hairline border and optional active accent outline.
class LabCard extends StatelessWidget {
  const LabCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(14),
    this.backgroundColor,
    this.borderColor,
    this.margin,
    this.borderRadius = LabMetrics.radiusMd,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final Color? backgroundColor;
  final Color? borderColor;
  final EdgeInsetsGeometry? margin;
  final double borderRadius;

  @override
  Widget build(BuildContext context) {
    final lab = context.lab;
    return Container(
      margin: margin,
      child: Material(
        color: backgroundColor ?? lab.surface,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(borderRadius),
          side: BorderSide(color: borderColor ?? lab.borderSubtle, width: 1),
        ),
        child: Padding(
          padding: padding,
          child: child,
        ),
      ),
    );
  }
}

/// Uppercase technical section label matching the Figma `Label/Micro` style.
class LabSectionHeader extends StatelessWidget {
  const LabSectionHeader({
    super.key,
    required this.label,
    this.icon,
    this.trailing,
  });

  final String label;
  final IconData? icon;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final lab = context.lab;
    return Padding(
      padding: const EdgeInsets.only(bottom: 6, left: 2, right: 2),
      child: Row(
        children: [
          if (icon != null) ...[
            Icon(icon, size: 13, color: lab.textMuted),
            const SizedBox(width: 5),
          ],
          Text(
            label.toUpperCase(),
            style: TextStyle(
              fontSize: 10.5,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.9,
              color: lab.textMuted,
            ),
          ),
          if (trailing != null) ...[
            const Spacer(),
            trailing!,
          ],
        ],
      ),
    );
  }
}

/// Compact pill showing transport status (Disconnected / USB / BLE / Flashing).
class LabStatusPill extends StatelessWidget {
  const LabStatusPill({
    super.key,
    required this.label,
    required this.icon,
    required this.foreground,
    required this.background,
    this.borderColor,
    this.dotColor,
    this.onTap,
  });

  final String label;
  final IconData icon;
  final Color foreground;
  final Color background;
  final Color? borderColor;
  final Color? dotColor;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final content = Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(LabMetrics.radiusFull),
        border: Border.all(color: borderColor ?? foreground, width: 1),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 7,
            height: 7,
            decoration: BoxDecoration(
              color: dotColor ?? foreground,
              shape: BoxShape.circle,
            ),
          ),
          const SizedBox(width: 6),
          Icon(icon, size: 13, color: foreground),
          const SizedBox(width: 5),
          Text(
            label,
            style: TextStyle(
              fontFamily: 'monospace',
              fontSize: 11,
              fontWeight: FontWeight.w600,
              color: foreground,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );

    if (onTap == null) return Opacity(opacity: 0.72, child: content);
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(LabMetrics.radiusFull),
        child: content,
      ),
    );
  }
}

/// Compact monospace badge for GPIO pins, VID:PID, hex addresses, and RSSI.
class LabPinBadge extends StatelessWidget {
  const LabPinBadge({
    super.key,
    required this.label,
    this.foreground,
    this.background,
    this.borderColor,
  });

  final String label;
  final Color? foreground;
  final Color? background;
  final Color? borderColor;

  @override
  Widget build(BuildContext context) {
    final lab = context.lab;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: background ?? lab.surfaceElevated,
        borderRadius: BorderRadius.circular(LabMetrics.radiusXs),
        border: Border.all(color: borderColor ?? lab.borderSubtle, width: 1),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontFamily: 'monospace',
          fontSize: 10,
          fontWeight: FontWeight.w600,
          color: foreground ?? lab.textSecondary,
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
      ),
    );
  }
}

/// Numbered square monospace indicator (`01`, `02`, ...) for flasher steps.
class LabStepBadge extends StatelessWidget {
  const LabStepBadge({super.key, required this.step});

  final String step;

  @override
  Widget build(BuildContext context) {
    final lab = context.lab;
    return Container(
      width: 26,
      height: 26,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: lab.accentContainer,
        borderRadius: BorderRadius.circular(7),
        border: Border.all(color: lab.accent, width: 1),
      ),
      child: Text(
        step,
        style: TextStyle(
          fontFamily: 'monospace',
          fontSize: 11,
          fontWeight: FontWeight.w700,
          color: lab.onAccentContainer,
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
      ),
    );
  }
}

/// Toned inline callout banner matching the Figma `AlertBanner` component.
class LabCalloutBanner extends StatelessWidget {
  const LabCalloutBanner({
    super.key,
    required this.tone,
    required this.message,
    this.icon,
    this.actionLabel,
    this.onAction,
    this.margin,
    this.borderRadius = LabMetrics.radiusSm,
  });

  final LabTone tone;
  final String message;
  final IconData? icon;
  final String? actionLabel;
  final VoidCallback? onAction;
  final EdgeInsetsGeometry? margin;
  final double borderRadius;

  @override
  Widget build(BuildContext context) {
    final lab = context.lab;
    final (fg, bg, border, defaultIcon) = switch (tone) {
      LabTone.info => (
          lab.onAccentContainer,
          lab.accentContainer,
          lab.accent.withValues(alpha: 0.7),
          Icons.info_outline,
        ),
      LabTone.warning => (
          lab.warning,
          lab.warningTint,
          lab.warning.withValues(alpha: 0.75),
          Icons.warning_amber_rounded,
        ),
      LabTone.error => (
          lab.error,
          lab.errorTint,
          lab.error.withValues(alpha: 0.75),
          Icons.error_outline,
        ),
      LabTone.success => (
          lab.usb,
          lab.usbTint,
          lab.usb.withValues(alpha: 0.75),
          Icons.check_circle_outline,
        ),
    };

    return Container(
      margin: margin,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(borderRadius),
        border: Border.all(color: border, width: 1),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Icon(icon ?? defaultIcon, size: 17, color: fg),
          const SizedBox(width: 9),
          Expanded(
            child: Text(
              message,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w500,
                height: 1.35,
                color: fg,
              ),
            ),
          ),
          if (actionLabel != null && onAction != null) ...[
            const SizedBox(width: 8),
            TextButton(
              onPressed: onAction,
              style: TextButton.styleFrom(
                foregroundColor: fg,
                backgroundColor: fg.withValues(alpha: 0.14),
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                minimumSize: Size.zero,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(8),
                ),
                textStyle: const TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
              child: Text(actionLabel!),
            ),
          ],
        ],
      ),
    );
  }
}

/// Compact hardware spec cell displaying a muted micro label and monospace value.
class LabMetricCell extends StatelessWidget {
  const LabMetricCell({
    super.key,
    required this.label,
    required this.value,
    this.valueColor,
  });

  final String label;
  final String value;
  final Color? valueColor;

  @override
  Widget build(BuildContext context) {
    final lab = context.lab;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: lab.surfaceElevated,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: lab.borderSubtle, width: 1),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label.toUpperCase(),
            style: TextStyle(
              fontSize: 9.5,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.8,
              color: lab.textMuted,
            ),
          ),
          const SizedBox(height: 3),
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontFamily: 'monospace',
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
              color: valueColor ?? lab.textPrimary,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }
}
