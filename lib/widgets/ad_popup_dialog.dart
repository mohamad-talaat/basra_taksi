import 'package:basra_taksi/main.dart';
import 'package:basra_taksi/models/ad_model.dart';
import 'package:basra_taksi/utils/ui/unified_toast.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:basra_taksi/core/theme/app_colors.dart';

/// Modern popup banner: smooth entrance, optional bottom CTA bar when [ad.hasLink] is true,
/// tap anywhere on the card/CTA to open the link, or tap `X` to dismiss.
/// Pops `true` when closed with `X` (the next ad may follow) and `false` when the link was opened.
class AdPopupDialog extends StatelessWidget {
  const AdPopupDialog({super.key, required this.ad});

  final AdModel ad;

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final maxHeight = size.height * 0.78;
    final primary = Theme.of(context).colorScheme.primary;
    final onTap = ad.hasLink ? () => _openLink(context) : null;

    return Dialog(
      backgroundColor: Colors.transparent,
      elevation: 0,
      insetPadding: const EdgeInsets.symmetric(horizontal: 22, vertical: 24),
      child: TweenAnimationBuilder<double>(
        tween: Tween(begin: 0.9, end: 1.0),
        duration: const Duration(milliseconds: 260),
        curve: Curves.easeOutBack,
        builder: (context, value, child) {
          return Opacity(
            opacity: value.clamp(0.0, 1.0),
            child: Transform.scale(scale: value, child: child),
          );
        },
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: 400, maxHeight: maxHeight),
          child: DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(24),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.30),
                  blurRadius: 28,
                  spreadRadius: 2,
                  offset: const Offset(0, 12),
                ),
              ],
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(24),
              child: Stack(
                children: [
                  Material(
                    color: context.palette.surface,
                    child: InkWell(
                      onTap: onTap,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Flexible(child: _AdImage(ad: ad, hasLink: ad.hasLink)),
                          if (ad.hasLink) _CtaFooter(primaryColor: primary),
                        ],
                      ),
                    ),
                  ),
                  PositionedDirectional(
                    top: 10,
                    end: 10,
                    child: _CloseButton(
                      onPressed: () => Navigator.of(context).pop(true),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _openLink(BuildContext context) async {
    final uri = Uri.tryParse(ad.linkUrl ?? '');
    if (uri == null) return;

    try {
      final opened = await launchUrl(uri, mode: LaunchMode.externalApplication);
      if (!opened) {
        UnifiedToast.error('تعذر فتح الرابط');
      } else if (context.mounted) {
        Navigator.of(context).pop(false);
      }
    } catch (e) {
      logger.w('Ad link launch failed: $e');
      UnifiedToast.error('تعذر فتح الرابط');
    }
  }
}

class _AdImage extends StatelessWidget {
  const _AdImage({required this.ad, required this.hasLink});

  final AdModel ad;
  final bool hasLink;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      image: true,
      button: hasLink,
      label: 'إعلان',
      child: CachedNetworkImage(
        imageUrl: ad.imageUrl,
        width: double.infinity,
        fit: BoxFit.contain,
        placeholder: (_, __) => const _ImageBox(
          child: CircularProgressIndicator(strokeWidth: 2),
        ),
        errorWidget: (_, __, ___) => _ImageBox(
          child: Icon(Icons.broken_image_outlined, size: 40, color: context.palette.textSecondary),
        ),
      ),
    );
  }
}

class _CtaFooter extends StatelessWidget {
  const _CtaFooter({required this.primaryColor});

  final Color primaryColor;

  @override
  Widget build(BuildContext context) {
    final darker = Color.lerp(primaryColor, Colors.black, 0.18) ?? primaryColor;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [primaryColor, darker],
          begin: AlignmentDirectional.centerStart,
          end: AlignmentDirectional.centerEnd,
        ),
      ),
      child: const Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(Icons.touch_app_rounded, color: Colors.white, size: 20),
          SizedBox(width: 8),
          Text(
            'اضغط هنا للتفاصيل',
            style: TextStyle(
              color: Colors.white,
              fontSize: 15,
              fontWeight: FontWeight.bold,
              letterSpacing: 0.2,
            ),
          ),
          SizedBox(width: 6),
          Icon(Icons.arrow_forward_ios_rounded, color: Colors.white70, size: 14),
        ],
      ),
    );
  }
}

class _ImageBox extends StatelessWidget {
  const _ImageBox({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return SizedBox(height: 220, child: Center(child: child));
  }
}

class _CloseButton extends StatelessWidget {
  const _CloseButton({required this.onPressed});

  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.black.withValues(alpha: 0.48),
      shape: CircleBorder(
        side: BorderSide(color: Colors.white.withValues(alpha: 0.40), width: 1.2),
      ),
      child: InkWell(
        onTap: onPressed,
        customBorder: const CircleBorder(),
        child: const Padding(
          padding: EdgeInsets.all(8),
          child: Icon(Icons.close_rounded, color: Colors.white, size: 20),
        ),
      ),
    );
  }
}
