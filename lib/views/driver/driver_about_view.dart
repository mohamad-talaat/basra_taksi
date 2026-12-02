import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:basra_taksi/core/theme/app_colors.dart';
import 'package:basra_taksi/views/common/policy_view.dart';
import 'package:basra_taksi/core/legal/legal_content.dart';
import 'package:basra_taksi/widgets/app_version_text.dart';

class DriverAboutView extends StatefulWidget {
  const DriverAboutView({super.key});

  @override
  State<DriverAboutView> createState() => _DriverAboutViewState();
}

class _DriverAboutViewState extends State<DriverAboutView> {
  @override
  Widget build(BuildContext context) {
    final gradient = LinearGradient(
      colors: [context.inkOf(Colors.orange, 800), context.inkOf(Colors.deepOrange, 900)],
      begin: AlignmentDirectional.topEnd,
      end: AlignmentDirectional.bottomStart,
    );

    return Scaffold(
      backgroundColor: context.palette.background,
      appBar: AppBar(
        title: const Text('الملف التعريفي للكابتن',
            style: TextStyle(fontWeight: FontWeight.bold)),
        centerTitle: true,
        backgroundColor: Colors.deepOrange,
        foregroundColor: Colors.white,
        elevation: 0,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(bottom: Radius.circular(20)),
        ),
      ),
      body: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
            20, 25, 20, 25 + MediaQuery.viewPaddingOf(context).bottom),
        child: Column(
          children: [
            Container(
              padding: const EdgeInsets.all(25),
              decoration: BoxDecoration(
                gradient: gradient,
                borderRadius: BorderRadius.circular(25),
                boxShadow: [
                  BoxShadow(
                    color: Colors.deepOrange.withOpacity(0.4),
                    blurRadius: 15,
                    offset: const Offset(0, 8),
                  )
                ],
              ),
              child: Column(
                children: [
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: Colors.white.withOpacity(0.2),
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(Icons.local_taxi_rounded,
                        size: 60, color: Colors.white),
                  ),
                  const SizedBox(height: 16),
                  const Text(
                    'تاكسي البصرة - شريك السائقين',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 22,
                      fontWeight: FontWeight.bold,
                      color: Colors.white,
                      fontFamily: 'Cairo',
                    ),
                  ),
                  const SizedBox(height: 5),
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                    decoration: BoxDecoration(
                      color: Colors.black26,
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: const AppVersionText(style: TextStyle(color: Colors.white, fontSize: 14)),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 25),
            _buildInfoCard(),
            const SizedBox(height: 20),
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 10),
              child: Align(
                alignment: AlignmentDirectional.centerStart,
                child: Text(
                  "المستندات القانونية",
                  style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                      color: context.palette.textPrimary),
                ),
              ),
            ),
            _buildLinksCard(),
            const SizedBox(height: 40),
            Column(
              children: [
                Text(
                  '\u00A9 ${DateTime.now().year} تاكسي البصرة. جميع الحقوق محفوظة.',
                  style: TextStyle(color: context.palette.textSecondary, fontSize: 12),
                ),
                const SizedBox(height: 5),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text('صُنع بـ ',
                        style:
                            TextStyle(color: context.palette.textSecondary, fontSize: 12)),
                    const Icon(Icons.favorite, size: 14, color: Colors.red),
                    Text(' في البصرة ',
                        style:
                            TextStyle(color: context.palette.textSecondary, fontSize: 12)),
                  ],
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildInfoCard() {
    return Card(
      elevation: 2,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      color: context.palette.surface,
      shadowColor: Colors.black12,
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.info_outline, color: Colors.deepOrange.shade700),
                const SizedBox(width: 10),
                const Text(
                  'عن تاكسي البصرة',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Text(
              'تاكسي البصرة هو تطبيق نقل ذكي يربط السائقين بالركاب داخل محافظة البصرة بطريقة سهلة وآمنة. هدفنا هو تحسين تجربة النقل من خلال نظام عادل، سريع، ومناسب للجميع.',
              style:
                  TextStyle(height: 1.6, fontSize: 14, color: context.palette.textPrimary),
            ),
            const SizedBox(height: 15),
            Divider(color: context.palette.textSecondary),
            const SizedBox(height: 10),
            _buildFeature(Icons.monetization_on_outlined, 'أرباح عادلة',
                'عمولة مدروسة ونظام مكافآت مميز.'),
            _buildFeature(Icons.security_outlined, 'أمان وحماية',
                'نظام تأمين وحماية متكامل للمركبات.'),
            _buildFeature(Icons.headset_mic_outlined, 'دعم فني 24/7',
                'فريق متخصص جاهز لمساعدتك في أي وقت.'),
          ],
        ),
      ),
    );
  }

  Widget _buildLinksCard() {
    return Card(
      elevation: 2,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      shadowColor: Colors.black12,
      child: Column(
        children: [
          _buildNavTile(
            icon: Icons.shield_outlined,
            title: 'سياسة خصوصية الكابتن',
            subtitle: 'البيانات، الاستخدام، والحماية',
            color: Colors.blue.shade700,
            onTap: () => Get.to(() => const PolicyView(title: 'سياسة خصوصية الكابتن', sections: driverPrivacySections)),
          ),
          Divider(
              height: 1, indent: 20, endIndent: 20, color: context.palette.border),
          _buildNavTile(
            icon: Icons.gavel_outlined,
            title: 'شروط الاستخدام للكابتن',
            subtitle: 'القواعد، الحقوق، والواجبات',
            color: Colors.deepOrange.shade700,
            onTap: () => Get.to(() => const PolicyView(title: 'شروط استخدام الكابتن', sections: driverTermsSections)),
          ),
        ],
      ),
    );
  }

  Widget _buildFeature(IconData icon, String title, String subtitle) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: context.tintOf(Colors.orange),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(icon, color: Colors.deepOrange, size: 22),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title,
                    style: const TextStyle(
                        fontWeight: FontWeight.bold, fontSize: 15)),
                const SizedBox(height: 2),
                Text(subtitle,
                    style: TextStyle(
                        color: context.palette.textSecondary, fontSize: 13, height: 1.4)),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildNavTile({
    required IconData icon,
    required String title,
    required String subtitle,
    required Color color,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(20),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: color.withOpacity(0.1),
                shape: BoxShape.circle,
              ),
              child: Icon(icon, color: color, size: 24),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title,
                      style: const TextStyle(
                          fontWeight: FontWeight.w700, fontSize: 16)),
                  const SizedBox(height: 4),
                  Text(subtitle,
                      style: TextStyle(color: context.palette.textSecondary, fontSize: 12)),
                ],
              ),
            ),
            Icon(Icons.arrow_forward_ios_rounded,
                size: 16, color: context.palette.textDisabled),
          ],
        ),
      ),
    );
  }
}
