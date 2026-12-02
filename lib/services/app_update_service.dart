import 'dart:convert';
import 'package:basra_taksi/config/backend_config.dart';
import 'package:basra_taksi/main.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:package_info_plus/package_info_plus.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:basra_taksi/core/theme/app_colors.dart';

class AppUpdateService {
  static final AppUpdateService _i = AppUpdateService._();
  factory AppUpdateService() => _i;
  AppUpdateService._();

  static bool _shownThisSession = false;
  static bool _checking = false;

  static String get _endpoint => '${BackendConfig.backendUrl}/api/app-version';
  Future<void> checkAndShow(BuildContext context) async {
    if (_shownThisSession || _checking) return;
    _checking = true;

    try {
      final info = await PackageInfo.fromPlatform();

      String current = info.version.trim();

      if (current.isEmpty || current == "0.0.0" || current == "") {
        logger.w("⚠️ WARNING: App Version is empty, skipping update check.");
        _checking = false;
        return;
      }

      logger.w("DEBUG: Current App Version: '$current'");

      final res = await http
          .get(Uri.parse(_endpoint))
          .timeout(const Duration(seconds: 5));

      if (res.statusCode != 200) {
        _checking = false;
        return;
      }

      final data = jsonDecode(res.body) as Map<String, dynamic>;
      final latest = (data['latestAppVersion'] as String? ?? '').trim();
      final isMandatory = data['isUpdateMandatory'] == true;
      if (!context.mounted) {
        _checking = false;
        return;
      }
      final isIos = Theme.of(context).platform == TargetPlatform.iOS;
      final androidUrl = (data['playStoreUrl'] as String? ?? '').trim();
      final iosUrl = (data['iosStoreUrl'] as String? ?? '').trim();
      final storeUrl = isIos
          ? (iosUrl.isNotEmpty
              ? iosUrl
              : 'https://apps.apple.com/app/id000000000')
          : (androidUrl.isNotEmpty
              ? androidUrl
              : 'https://play.google.com/store/apps/details?id=com.ns21arb');

      logger.w("DEBUG: Latest Server Version: '$latest'");

      if (latest.isEmpty) {
        _checking = false;
        return;
      }

      final hasUpdate = _isOlder(current, latest);

      if (!hasUpdate) {
        logger.w("DEBUG: No update needed. App: $current, Server: $latest");
        _checking = false;
        return;
      }

      if (!context.mounted) {
        _checking = false;
        return;
      }
      _shownThisSession = true;
      _checking = false;

      _showDialog(
        context,
        message: isMandatory
            ? 'يوجد تحديث إجباري متاح لتطبيق تكسي البصرة. يرجى التحديث للمتابعة.'
            : 'يوجد تحديث جديد متاح لتطبيق تكسي البصرة.',
        storeUrl: storeUrl,
        isMandatory: isMandatory,
      );
    } catch (e) {
      logger.w("Error in update service: $e");
      _checking = false;
    }
  }

  bool _isOlder(String current, String target) {
    final cleanCurrent = current.trim();
    final cleanTarget = target.trim();

    if (cleanCurrent == cleanTarget) return false;

    final c = cleanCurrent.split('.').map((e) => int.tryParse(e) ?? 0).toList();
    final t = cleanTarget.split('.').map((e) => int.tryParse(e) ?? 0).toList();

    for (int i = 0; i < 3; i++) {
      final cv = i < c.length ? c[i] : 0;
      final tv = i < t.length ? t[i] : 0;
      if (cv < tv) return true;
      if (cv > tv) return false;
    }
    return false;
  }

  void _showDialog(
    BuildContext context, {
    required String message,
    required String storeUrl,
    bool isMandatory = false,
  }) {
    const primaryColor = Color(0xFFFF6D00);
    const secondaryColor = Color(0xFFFFA000);

    showDialog(
      context: context,
      barrierDismissible: !isMandatory,
      barrierColor: Colors.black.withValues(alpha: 0.7),
      builder: (_) => PopScope(
        canPop: !isMandatory,
        child: Dialog(
          backgroundColor: Colors.transparent,
          insetPadding: const EdgeInsets.symmetric(horizontal: 24),
          child: Container(
            decoration: BoxDecoration(
              color: context.palette.surface,
              borderRadius: BorderRadius.circular(28),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(vertical: 30),
                  decoration: const BoxDecoration(
                    gradient: LinearGradient(
                      colors: [primaryColor, secondaryColor],
                      begin: AlignmentDirectional.topEnd,
                      end: AlignmentDirectional.bottomStart,
                    ),
                    borderRadius:
                        BorderRadius.vertical(top: Radius.circular(28)),
                  ),
                  child: Column(
                    children: [
                      Container(
                        width: 70,
                        height: 70,
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.2),
                          shape: BoxShape.circle,
                        ),
                        child: const Icon(Icons.rocket_launch_rounded,
                            color: Colors.white, size: 40),
                      ),
                      const SizedBox(height: 15),
                      const Text(
                        'تحديث جديد متاح!',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 22,
                          fontWeight: FontWeight.bold,
                          fontFamily: 'Cairo',
                        ),
                      ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(24, 25, 24, 15),
                  child: Column(
                    children: [
                      Text(
                        message,
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          fontSize: 16,
                          color: Color(0xFF444444),
                          height: 1.6,
                          fontFamily: 'Cairo',
                        ),
                      ),
                      const SizedBox(height: 30),
                      SizedBox(
                        width: double.infinity,
                        height: 54,
                        child: ElevatedButton(
                          onPressed: () async {
                            if (storeUrl.isNotEmpty) {
                              await launchUrl(Uri.parse(storeUrl),
                                  mode: LaunchMode.externalApplication);
                            }
                          },
                          style: ElevatedButton.styleFrom(
                            backgroundColor: primaryColor,
                            foregroundColor: Colors.white,
                            elevation: 0,
                            shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(16)),
                          ),
                          child: const Text(
                            'تحديث الآن',
                            style: TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.bold,
                              fontFamily: 'Cairo',
                            ),
                          ),
                        ),
                      ),
                      if (!isMandatory) const SizedBox(height: 10),
                      if (!isMandatory)
                        TextButton(
                          onPressed: () => Navigator.pop(context),
                          style: TextButton.styleFrom(
                            minimumSize: const Size(double.infinity, 48),
                          ),
                          child: const Text(
                            'ليس الآن',
                            style: TextStyle(
                                color: Color(0xFF999999),
                                fontSize: 15,
                                fontWeight: FontWeight.bold,
                                fontFamily: 'Cairo'),
                          ),
                        ),
                      if (isMandatory) const SizedBox(height: 6),
                      if (isMandatory)
                        const Text(
                          'هذا التحديث إجباري للمتابعة',
                          style: TextStyle(
                              color: Color(0xFF999999),
                              fontSize: 12,
                              fontFamily: 'Cairo'),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
