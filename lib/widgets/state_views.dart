import 'package:basra_taksi/core/theme/app_colors.dart';
import 'package:basra_taksi/core/theme/app_spacing.dart';
import 'package:basra_taksi/core/theme/app_text.dart';
import 'package:flutter/material.dart';

/// The four async-view states: Loading (skeleton), Empty, Error, Populated.
///
/// No third-party packages. Everything is direction-aware (RTL/LTR), theme
/// aware (light/dark via [AppPalette]) and respects "reduce motion".

// ─────────────────────────────────────────────────────────────────────────────
// Loading — shimmer / skeleton
// ─────────────────────────────────────────────────────────────────────────────

/// Sweeps a soft highlight across every [SkeletonBox] below it.
/// Wrap a whole skeleton layout in ONE [AppShimmer] (single controller).
class AppShimmer extends StatefulWidget {
  const AppShimmer({super.key, required this.child});

  final Widget child;

  @override
  State<AppShimmer> createState() => _AppShimmerState();
}

class _AppShimmerState extends State<AppShimmer>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1400),
  );
  bool _running = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reduce = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (reduce && _running) {
      _controller.stop();
      _running = false;
    } else if (!reduce && !_running) {
      _controller.repeat();
      _running = true;
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!_running) return widget.child;
    final palette = context.palette;
    final direction = Directionality.of(context);
    return ExcludeSemantics(
      child: AnimatedBuilder(
        animation: _controller,
        child: widget.child,
        builder: (context, child) {
          final slide = -1 + 2 * _controller.value;
          return ShaderMask(
            blendMode: BlendMode.srcATop,
            shaderCallback: (bounds) => LinearGradient(
              begin: AlignmentDirectional.centerStart,
              end: AlignmentDirectional.centerEnd,
              colors: [
                palette.skeletonBase,
                palette.skeletonHighlight,
                palette.skeletonBase,
              ],
              stops: const [0.35, 0.5, 0.65],
              transform: _SlideGradient(slide),
            ).createShader(bounds, textDirection: direction),
            child: child,
          );
        },
      ),
    );
  }
}

class _SlideGradient extends GradientTransform {
  const _SlideGradient(this.t);

  final double t;

  @override
  Matrix4? transform(Rect bounds, {TextDirection? textDirection}) {
    final dx = bounds.width * t;
    return Matrix4.translationValues(
      textDirection == TextDirection.rtl ? -dx : dx,
      0,
      0,
    );
  }
}

/// A rounded placeholder block. Use inside [AppShimmer].
class SkeletonBox extends StatelessWidget {
  const SkeletonBox({
    super.key,
    this.width,
    this.height = 14,
    this.radius = AppSpacing.radiusSm,
    this.circle = false,
  });

  final double? width;
  final double height;
  final double radius;
  final bool circle;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        color: context.palette.skeletonBase,
        shape: circle ? BoxShape.circle : BoxShape.rectangle,
        borderRadius: circle ? null : BorderRadius.circular(radius),
      ),
    );
  }
}

/// One list-row placeholder: avatar + two text lines + trailing value.
class SkeletonListTile extends StatelessWidget {
  const SkeletonListTile({super.key});

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Container(
      padding: AppSpacing.cardPaddingCompact,
      decoration: BoxDecoration(
        color: palette.surface,
        borderRadius: AppSpacing.borderLg,
        border: Border.all(color: palette.border.withValues(alpha: 0.6)),
      ),
      child: const Row(
        children: [
          SkeletonBox(width: 44, height: 44, circle: true),
          AppSpacing.hMd,
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SkeletonBox(height: 14),
                AppSpacing.vSm,
                FractionallySizedBox(
                  widthFactor: 0.55,
                  child: SkeletonBox(height: 12),
                ),
              ],
            ),
          ),
          AppSpacing.hMd,
          SkeletonBox(width: 56, height: 16),
        ],
      ),
    );
  }
}

/// Skeleton for a single card/panel (e.g. rider or driver info loading).
class SkeletonCard extends StatelessWidget {
  const SkeletonCard({super.key, this.padding = EdgeInsets.zero});

  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: 'جاري التحميل',
      child: Padding(
        padding: padding,
        child: const AppShimmer(child: SkeletonListTile()),
      ),
    );
  }
}

/// Skeleton for a list screen: sizes to its content and never scrolls, so it
/// can sit inside any parent (Column, scroll view, sheet).
class SkeletonList extends StatelessWidget {
  const SkeletonList({
    super.key,
    this.itemCount = 6,
    this.padding = AppSpacing.pagePadding,
    this.itemBuilder,
  });

  final int itemCount;
  final EdgeInsetsGeometry padding;

  /// Custom row placeholder; defaults to [SkeletonListTile].
  final WidgetBuilder? itemBuilder;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: 'جاري التحميل',
      child: AppShimmer(
        child: ListView.separated(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          padding: padding,
          itemCount: itemCount,
          separatorBuilder: (_, __) => AppSpacing.vMd,
          itemBuilder: (context, _) =>
              itemBuilder?.call(context) ?? const SkeletonListTile(),
        ),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Empty / Error
// ─────────────────────────────────────────────────────────────────────────────

class _StateMessage extends StatelessWidget {
  const _StateMessage({
    required this.icon,
    required this.accent,
    required this.title,
    this.message,
    this.actionLabel,
    this.actionIcon,
    this.onAction,
  });

  final IconData icon;
  final Color accent;
  final String title;
  final String? message;
  final String? actionLabel;
  final IconData? actionIcon;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return LayoutBuilder(
      builder: (context, constraints) {
        final content = Padding(
          padding: const EdgeInsets.all(AppSpacing.xxl),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 96,
                height: 96,
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: 0.12),
                  shape: BoxShape.circle,
                ),
                child: Icon(icon, size: 44, color: accent),
              ),
              AppSpacing.vLg,
              Text(
                title,
                textAlign: TextAlign.center,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: AppText.title.primary(context),
              ),
              if (message != null) ...[
                AppSpacing.vSm,
                Text(
                  message!,
                  textAlign: TextAlign.center,
                  maxLines: 4,
                  overflow: TextOverflow.ellipsis,
                  style: AppText.body
                      .copyWith(color: palette.textSecondary, height: 1.5),
                ),
              ],
              if (actionLabel != null && onAction != null) ...[
                AppSpacing.vXl,
                FilledButton.icon(
                  onPressed: onAction,
                  icon: Icon(actionIcon ?? Icons.add, size: 20),
                  label: Text(actionLabel!),
                  style: FilledButton.styleFrom(
                    backgroundColor: accent,
                    foregroundColor: AppColors.white,
                    minimumSize: const Size(160, AppSpacing.minTouchTarget),
                    shape: const RoundedRectangleBorder(
                      borderRadius: AppSpacing.borderMd,
                    ),
                    textStyle: AppText.button,
                  ),
                ),
              ],
            ],
          ),
        );

        // Inside another scroll view (unbounded height): just center, no nested
        // scrollable that would swallow the parent's drag gestures.
        if (!constraints.hasBoundedHeight) return Center(child: content);

        // Bounded (e.g. Expanded / bottom sheet): scrollable so pull-to-refresh
        // works and tiny heights never overflow.
        return SingleChildScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: constraints.maxHeight),
            child: Center(child: content),
          ),
        );
      },
    );
  }
}

/// Meaningful empty state: icon + explanation + optional primary CTA.
class AppEmptyState extends StatelessWidget {
  const AppEmptyState({
    super.key,
    required this.title,
    this.message,
    this.icon = Icons.inbox_rounded,
    this.actionLabel,
    this.actionIcon,
    this.onAction,
    this.accent = AppColors.primary,
  });

  final String title;
  final String? message;
  final IconData icon;
  final String? actionLabel;
  final IconData? actionIcon;
  final VoidCallback? onAction;
  final Color accent;

  @override
  Widget build(BuildContext context) => _StateMessage(
        icon: icon,
        accent: accent,
        title: title,
        message: message,
        actionLabel: actionLabel,
        actionIcon: actionIcon,
        onAction: onAction,
      );
}

/// User-friendly error with an instant Retry. Never pass raw server/DB errors
/// as [message] — give a localized, human sentence.
class AppErrorState extends StatelessWidget {
  const AppErrorState({
    super.key,
    required this.onRetry,
    this.title = 'تعذّر تحميل البيانات',
    this.message = 'تحقق من اتصالك بالإنترنت ثم حاول مرة أخرى.',
    this.retryLabel = 'إعادة المحاولة',
    this.icon = Icons.wifi_off_rounded,
  });

  final VoidCallback onRetry;
  final String title;
  final String? message;
  final String retryLabel;
  final IconData icon;

  @override
  Widget build(BuildContext context) => _StateMessage(
        icon: icon,
        accent: AppColors.danger,
        title: title,
        message: message,
        actionLabel: retryLabel,
        actionIcon: Icons.refresh_rounded,
        onAction: onRetry,
      );
}
