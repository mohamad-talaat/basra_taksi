import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:basra_taksi/core/theme/app_colors.dart';

/// ✅ Google Play "Prominent Disclosure" screen for ACCESS_BACKGROUND_LOCATION.
///
/// السبب: AndroidManifest.xml بيصرّح بصلاحية ACCESS_BACKGROUND_LOCATION، وده
/// معناه Google Play بيتطلب إن التطبيق يوضّح للمستخدم — بشاشة واضحة داخل
/// التطبيق نفسه، قبل ما نظام أندرويد يطلب الصلاحية — إيه بالظبط اللي التطبيق
/// هيستخدم الموقع فيه وهو شغال بالخلفية.
///
/// زرار واحد بس "متابعة وإعداد" بيطلق فورًا صلاحية النظام. مفيش زرار "رفض"
/// منفصل — الرفض بيبقى عن طريق زرار الرجوع/الإغلاق.
///
/// ⚠️ SIZE FIX (2026-08-12): compacted paddings/spacing/font-sizes and
/// capped with a ConstrainedBox — the previous version was reported as
/// "too tall, almost fills the screen" on real devices. Kept the same
/// bilingual content, just denser.
///
/// الشاشة ثنائية اللغة (عربي / إنجليزي) طبقاً لمتطلبات Google Play.
class BackgroundLocationDisclosureScreen {
  static const _accent = Color(0xFF5B4FCF);
  static const _accent2 = Color(0xFF7C3AED);

  /// يعرض الشاشة ويرجع true لو المستخدم ضغط "متابعة وإعداد"، و false لو
  /// قفلها بأي طريقة تانية (زرار الرجوع / تاب برا الديالوج).
  static Future<bool> show() async {
    final result = await Get.dialog<bool>(
      Builder(
        builder: (context) => PopScope(
          // ✅ السماح بالإغلاق (زرار الرجوع) = رفض ضمني — بيحقق شرط "المستخدم
          // لازم يقدر يرفض" من غير ما نحتاج زرار "رفض" منفصل في التصميم.
          canPop: true,
          child: Dialog(
            insetPadding:
                const EdgeInsets.symmetric(horizontal: 24, vertical: 32),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
            elevation: 0,
            backgroundColor: Colors.transparent,
            child: ConstrainedBox(
              // ✅ SIZE FIX: capped to 65% of screen height (percentage-based,
              // not a fixed px value) so it stays compact and centered across
              // different device sizes, per Mo's explicit spec.
              constraints: BoxConstraints(
                maxWidth: 360,
                maxHeight: MediaQuery.of(context).size.height * 0.65,
              ),
            child: Container(
              decoration: BoxDecoration(
                color: context.palette.surface,
                borderRadius: BorderRadius.circular(24),
                boxShadow: [
                  BoxShadow(
                    color: _accent.withOpacity(0.18),
                    blurRadius: 32,
                    offset: const Offset(0, 10),
                  ),
                ],
              ),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _buildHeader(),
                    _buildBody(context),
                    _buildFooter(),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
      ),
      barrierDismissible: true,
    );
    return result ?? false;
  }

  // ── Header with gradient ──────────────────────────────────────────────────
  static Widget _buildHeader() {
    return Container(
      width: double.infinity,
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          colors: [_accent, _accent2],
          begin: AlignmentDirectional.topEnd,
          end: AlignmentDirectional.bottomStart,
        ),
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      padding: const EdgeInsets.fromLTRB(20, 18, 20, 16),
      child: Column(
        children: [
          Container(
            width: 52,
            height: 52,
            decoration: BoxDecoration(
              color: Colors.white.withOpacity(0.15),
              shape: BoxShape.circle,
            ),
            child: const Icon(Icons.my_location_rounded,
                color: Colors.white, size: 28),
          ),
          const SizedBox(height: 10),
          const Text(
            'صلاحية الموقع الجغرافي\nLocation Permission',
            textAlign: TextAlign.center,
            style: TextStyle(
              color: Colors.white,
              fontSize: 16,
              fontWeight: FontWeight.bold,
              letterSpacing: 0.2,
              height: 1.25,
            ),
          ),
        ],
      ),
    );
  }

  // ── Body with feature cards (Arabic + English) ────────────────────────────
  static Widget _buildBody(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _featureCard(context: context, icon: Icons.location_on_rounded,
            color: const Color(0xFF3B82F6),
            titleAr: 'يعمل حتى وأنت مغلق التطبيق',
            titleEn: 'Works even when closed',
            subtitleAr:
                'استقبال طلبات الرحلات القريبة وتتبع مسارك أثناء الرحلة.',
            subtitleEn:
                'Nearby trip requests and route tracking during rides.',
          ),
          const SizedBox(height: 8),
          _featureCard(context: context, icon: Icons.shield_outlined,
            color: const Color(0xFF10B981),
            titleAr: 'خصوصيتك محفوظة',
            titleEn: 'Your privacy is protected',
            subtitleAr: 'لن يُستخدم موقعك أو يُشارك لأي غرض آخر.',
            subtitleEn: 'Never used or shared for anything else.',
          ),
          const SizedBox(height: 8),
          Text(
            'بعد "متابعة وإعداد" اختار "السماح طوال الوقت" في شاشة النظام.',
            textAlign: TextAlign.center,
            style: TextStyle(
                color: context.palette.textDisabled, fontSize: 10.5, height: 1.3),
          ),
          const SizedBox(height: 4),
        ],
      ),
    );
  }

  static Widget _featureCard({required BuildContext context, 
    required IconData icon,
    required Color color,
    required String titleAr,
    required String titleEn,
    required String subtitleAr,
    required String subtitleEn,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: color.withOpacity(0.06),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withOpacity(0.18)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 32,
            height: 32,
            decoration: BoxDecoration(
              color: color.withOpacity(0.13),
              shape: BoxShape.circle,
            ),
            child: Icon(icon, color: color, size: 16),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(titleAr,
                    style: const TextStyle(
                        fontWeight: FontWeight.w700, fontSize: 12.5)),
                const SizedBox(height: 1),
                Text(subtitleAr,
                    style: TextStyle(
                        color: context.palette.textSecondary,
                        fontSize: 11,
                        height: 1.3)),
                const SizedBox(height: 4),
                Divider(height: 1, color: color.withOpacity(0.15)),
                const SizedBox(height: 4),
                Text(titleEn,
                    style: TextStyle(
                        fontWeight: FontWeight.w600,
                        fontSize: 11,
                        color: context.palette.textPrimary)),
                const SizedBox(height: 1),
                Text(subtitleEn,
                    style: TextStyle(
                        color: context.palette.textDisabled,
                        fontSize: 10,
                        height: 1.25)),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // ── Footer — SINGLE button (Baly-style) ───────────────────────────────────
  static Widget _buildFooter() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 16),
      child: SizedBox(
        width: double.infinity,
        height: 46,
        child: ElevatedButton.icon(
          onPressed: () => Get.back(result: true),
          icon: const Icon(Icons.check_circle_outline_rounded, size: 18),
          label: const Text(
            'متابعة وإعداد  •  Continue',
            style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.bold),
          ),
          style: ElevatedButton.styleFrom(
            backgroundColor: _accent,
            foregroundColor: Colors.white,
            elevation: 0,
            shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12)),
          ),
        ),
      ),
    );
  }
}
