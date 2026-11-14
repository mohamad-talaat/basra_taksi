import 'package:basra_taksi/main.dart';
import 'package:basra_taksi/models/ad_model.dart';
import 'package:basra_taksi/utils/ui/unified_toast.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

/// Image-banner popup: tap the image to open the ad link (when there is one), `X` to close.
class AdPopupDialog extends StatelessWidget {
  const AdPopupDialog({super.key, required this.ad});

  final AdModel ad;

  @override
  Widget build(BuildContext context) {
    final maxHeight = MediaQuery.of(context).size.height * 0.75;

    return Dialog(
      backgroundColor: Colors.transparent,
      elevation: 0,
      insetPadding: const EdgeInsets.all(24),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: 420, maxHeight: maxHeight),
        child: Stack(
          children: [
            _AdImage(ad: ad, onTap: ad.hasLink ? () => _openLink(context) : null),
            PositionedDirectional(
              top: 8,
              end: 8,
              child: _CloseButton(onPressed: () => Navigator.of(context).pop()),
            ),
          ],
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
        Navigator.of(context).pop();
      }
    } catch (e) {
      logger.w('Ad link launch failed: $e');
      UnifiedToast.error('تعذر فتح الرابط');
    }
  }
}

class _AdImage extends StatelessWidget {
  const _AdImage({required this.ad, required this.onTap});

  final AdModel ad;

  /// Null for display-only ads: the image then has no tap handling at all.
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(20),
      child: Material(
        color: Colors.white,
        child: InkWell(
          onTap: onTap,
          child: Semantics(
            image: true,
            button: onTap != null,
            label: 'إعلان',
            child: CachedNetworkImage(
              imageUrl: ad.imageUrl,
              width: double.infinity,
              fit: BoxFit.contain,
              placeholder: (_, __) => const _ImageBox(
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
              errorWidget: (_, __, ___) => const _ImageBox(
                child: Icon(Icons.broken_image_outlined, size: 40, color: Colors.grey),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ImageBox extends StatelessWidget {
  const _ImageBox({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return SizedBox(height: 200, child: Center(child: child));
  }
}

class _CloseButton extends StatelessWidget {
  const _CloseButton({required this.onPressed});

  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.white,
      elevation: 3,
      shape: const CircleBorder(),
      child: IconButton(
        tooltip: 'إغلاق',
        constraints: const BoxConstraints(minWidth: 40, minHeight: 40),
        icon: const Icon(Icons.close, color: Colors.black87),
        onPressed: onPressed,
      ),
    );
  }
}
