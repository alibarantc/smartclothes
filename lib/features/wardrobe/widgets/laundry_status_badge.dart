import 'package:flutter/material.dart';
import 'package:smartclothes/core/constants/app_constants.dart';
import 'package:smartclothes/core/theme/app_colors.dart';
import 'package:smartclothes/features/wardrobe/models/clothing_item.dart';
import 'package:smartclothes/features/wardrobe/models/clothing_labels.dart';

/// "Temiz" / "Kirli" with an icon and colour, so the state never depends
/// on colour alone. With [onTap] it is a 48 dp button that flips the state.
class LaundryStatusBadge extends StatelessWidget {
  const LaundryStatusBadge({super.key, required this.status, this.onTap});

  final LaundryStatus status;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = StatusColors.of(context);
    final dirty = status == LaundryStatus.dirty;
    final fg = dirty ? palette.dirty : palette.clean;
    final bg = dirty ? palette.dirtyContainer : palette.cleanContainer;
    final badge = Container(
      padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.sm, vertical: AppSpacing.xs),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: AppRadius.roundedCircular,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            dirty
                ? Icons.local_laundry_service_rounded
                : Icons.check_circle_rounded,
            size: 16,
            color: fg,
          ),
          const SizedBox(width: AppSpacing.xs),
          Text(status.label,
              style: theme.textTheme.labelMedium?.copyWith(color: fg)),
        ],
      ),
    );
    if (onTap == null) {
      return Semantics(
        label: 'Çamaşır durumu: ${status.label}',
        excludeSemantics: true,
        child: badge,
      );
    }
    return Semantics(
      button: true,
      label: 'Çamaşır durumu: ${status.label}',
      excludeSemantics: true,
      child: InkWell(
        onTap: onTap,
        borderRadius: AppRadius.roundedCircular,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Align(
            alignment: Alignment.centerLeft,
            widthFactor: 1,
            child: badge,
          ),
        ),
      ),
    );
  }
}
