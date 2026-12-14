import 'package:flutter/material.dart';
import 'package:smartclothes/core/constants/app_constants.dart';

/// Shared empty state: icon, title, explanation and an optional action.
class SmartEmptyState extends StatelessWidget {
  const SmartEmptyState({
    super.key,
    required this.icon,
    required this.title,
    this.message,
    this.actionLabel,
    this.onAction,
    this.actionIcon,
    this.compact = false,
  });

  final IconData icon;
  final String title;
  final String? message;
  final String? actionLabel;
  final IconData? actionIcon;
  final VoidCallback? onAction;

  /// Smaller version for cards inside a scrolling page.
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final body = Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: compact ? 48 : 72,
          height: compact ? 48 : 72,
          decoration: BoxDecoration(
            color: colors.primaryContainer,
            shape: BoxShape.circle,
          ),
          child: Icon(icon,
              size: compact ? 24 : 34, color: colors.onPrimaryContainer),
        ),
        SizedBox(height: compact ? AppSpacing.sm : AppSpacing.md),
        Text(title,
            textAlign: TextAlign.center,
            style: compact
                ? theme.textTheme.titleSmall
                : theme.textTheme.titleMedium),
        if (message != null) ...[
          const SizedBox(height: AppSpacing.xs),
          Text(message!,
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium
                  ?.copyWith(color: colors.onSurfaceVariant)),
        ],
        if (actionLabel != null && onAction != null) ...[
          const SizedBox(height: AppSpacing.md),
          FilledButton.icon(
            onPressed: onAction,
            icon: Icon(actionIcon ?? Icons.add_rounded),
            label: Text(actionLabel!),
          ),
        ],
      ],
    );
    if (compact) return body;
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(AppSpacing.lg),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 360),
          child: body,
        ),
      ),
    );
  }
}

/// Shared error state with a retry button.
class SmartErrorState extends StatelessWidget {
  const SmartErrorState({
    super.key,
    required this.message,
    this.onRetry,
    this.retryLabel = 'Tekrar dene',
  });

  final String message;
  final VoidCallback? onRetry;
  final String retryLabel;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(AppSpacing.lg),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 360),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.cloud_off_rounded, size: 40, color: colors.error),
              const SizedBox(height: AppSpacing.sm),
              Text(message,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodyLarge),
              if (onRetry != null) ...[
                const SizedBox(height: AppSpacing.md),
                OutlinedButton.icon(
                  onPressed: onRetry,
                  icon: const Icon(Icons.refresh_rounded),
                  label: Text(retryLabel),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Informational strip (hints, warnings) used inside lists and cards.
class SmartNotice extends StatelessWidget {
  const SmartNotice({
    super.key,
    required this.text,
    this.icon = Icons.info_outline_rounded,
    this.warning = false,
  });

  final String text;
  final IconData icon;
  final bool warning;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final fg = warning ? colors.onErrorContainer : colors.onSecondaryContainer;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(AppSpacing.mdSm),
      decoration: BoxDecoration(
        color: warning ? colors.errorContainer : colors.secondaryContainer,
        borderRadius: AppRadius.roundedMd,
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 20, color: fg),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Text(text,
                style: theme.textTheme.bodyMedium?.copyWith(color: fg)),
          ),
        ],
      ),
    );
  }
}

/// Small label with an icon (reasons, facts). Not a button.
class SmartTag extends StatelessWidget {
  const SmartTag({super.key, required this.label, this.icon});

  final String label;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.sm, vertical: AppSpacing.xs),
      decoration: BoxDecoration(
        color: colors.secondaryContainer,
        borderRadius: AppRadius.roundedSm,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 16, color: colors.onSecondaryContainer),
            const SizedBox(width: AppSpacing.xs),
          ],
          Flexible(
            child: Text(label,
                style: theme.textTheme.labelMedium
                    ?.copyWith(color: colors.onSecondaryContainer)),
          ),
        ],
      ),
    );
  }
}
