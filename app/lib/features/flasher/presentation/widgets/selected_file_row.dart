import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/lab_theme.dart';

class SelectedFileRow extends StatelessWidget {
  const SelectedFileRow({
    super.key,
    required this.icon,
    required this.iconColor,
    required this.fileName,
    required this.subtitle,
  });

  final IconData icon;
  final Color iconColor;
  final String fileName;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    final lab = context.lab;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
      decoration: BoxDecoration(
        color: lab.surfaceElevated,
        borderRadius: BorderRadius.circular(LabMetrics.radiusSm),
        border: Border.all(color: lab.borderSubtle, width: 1),
      ),
      child: Row(
        children: [
          Icon(icon, color: iconColor, size: 22),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  fileName,
                  style: TextStyle(
                    fontFamily: 'monospace',
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: lab.textPrimary,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  style: TextStyle(
                    fontFamily: 'monospace',
                    fontSize: 10.5,
                    color: lab.textSecondary,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
