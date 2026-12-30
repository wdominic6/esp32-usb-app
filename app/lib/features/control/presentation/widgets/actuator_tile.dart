import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/lab_theme.dart';
import '../../../../core/widgets/lab_widgets.dart';

class ActuatorTile extends StatelessWidget {
  const ActuatorTile({
    super.key,
    required this.icon,
    required this.title,
    required this.pinLabel,
    required this.commandHint,
    required this.value,
    required this.activeColor,
    required this.activeTint,
    required this.enabled,
    required this.onChanged,
  });

  final IconData icon;
  final String title;
  final String pinLabel;
  final String commandHint;
  final bool value;
  final Color activeColor;
  final Color activeTint;
  final bool enabled;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final lab = context.lab;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
      child: Row(
        children: [
          AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            width: 40,
            height: 40,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: value ? activeTint : lab.surfaceElevated,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                color: value ? activeColor : lab.borderSubtle,
                width: 1,
              ),
              boxShadow: value
                  ? [
                      BoxShadow(
                        color: activeColor.withValues(alpha: 0.25),
                        blurRadius: 10,
                      ),
                    ]
                  : null,
            ),
            child: Icon(
              icon,
              size: 20,
              color: value ? activeColor : lab.textMuted,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      title,
                      style: Theme.of(context).textTheme.titleSmall,
                    ),
                    LabPinBadge(label: pinLabel),
                  ],
                ),
                const SizedBox(height: 3),
                Text(
                  commandHint,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontFamily: 'monospace',
                    fontSize: 10.5,
                    color: lab.textMuted,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Switch(
            value: value,
            activeTrackColor: activeColor,
            activeThumbColor: Theme.of(context).brightness == Brightness.dark
                ? lab.canvas
                : Colors.white,
            onChanged: enabled ? onChanged : null,
          ),
        ],
      ),
    );
  }
}
