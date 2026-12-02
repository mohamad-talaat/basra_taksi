import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:basra_taksi/core/theme/app_colors.dart';
import 'package:basra_taksi/views/common/policy_view.dart';
import 'package:basra_taksi/core/legal/legal_content.dart';
import 'package:basra_taksi/widgets/app_version_text.dart';

class RiderAboutView extends StatelessWidget {
  const RiderAboutView({super.key});

  @override
  Widget build(BuildContext context) {
    final gradient = LinearGradient(
      colors: [Colors.orange.shade400, Colors.deepOrange.shade600],
      begin: AlignmentDirectional.topEnd,
      end: AlignmentDirectional.bottomStart,
    );

    return Scaffold(
      backgroundColor: context.palette.background,
      appBar: AppBar(
        title: const Text('عن التطبيق',
            style: TextStyle(fontWeight: FontWeight.bold)),
        centerTitle: true,
        backgroundColor: Colors.orange,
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
                    color: Colors.orange.withOpacity(0.4),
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
                    child: const Icon(Icons.directions_car_filled_rounded,
                        size: 60, color: Colors.white),
                  ),
                  const SizedBox(height: 16),
                  const Text(
                    'تاكسي البصرة - تطبيق الركاب',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 24,
                      fontWeight: FontWeight.bold,
                      color: Colors.white,
                      fontFamily: 'Cairo',
                    ),
                  ),
                  const SizedBox(height: 8),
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
            const SizedBox(height: 30),
            _buildInfoCard(context),
            const SizedBox(height: 20),
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 10),
              child: Align(
                alignment: AlignmentDirectional.centerStart,
                child: Text(
                  "مركز المعلومات القانونية",
                  style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                      color: context.palette.textPrimary),
                ),
              ),
            ),
            _buildLinksCard(context),
            const SizedBox(height: 30),
            Column(
              children: [
                Text(
                  '\u00A9 ${DateTime.now().year} تاكسي البصرة. جميع الحقوق محفوظة.',
                  style: TextStyle(color: context.palette.textSecondary, fontSize: 12),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 8),
                Text(
                  'صُنع بـ ❤️ لخدمة أهل البصرة',
                  style: TextStyle(color: context.palette.textSecondary, fontSize: 12),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildInfoCard(BuildContext context) {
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
            const Row(
              children: [
                Icon(Icons.info_outline, color: Colors.orange),
                SizedBox(width: 10),
                Text(
                  'لماذا تاكسي البصرة؟',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Text(
              'تاكسي البصرة هو تطبيق نقل حديث وسهل الاستخدام، صُمم لتوفير رحلات آمنة وسريعة داخل محافظة البصرة. من خلاله يمكنك طلب سيارة في أي وقت ومعرفة التكلفة التقريبية، مع متابعة السائق مباشرة.',
              style:
                  TextStyle(height: 1.6, fontSize: 14, color: context.palette.textPrimary),
            ),
            const SizedBox(height: 16),
            Divider(color: context.palette.textSecondary),
            const SizedBox(height: 16),
            _buildFeature(context, Icons.map_outlined, 'تتبع مباشر',
                'شاهد موقع السائق وتتبع مسارك بدقة.'),
            _buildFeature(context, Icons.security_outlined, 'أمان كامل',
                'رحلات آمنة مع سائقين معتمدين.'),
            _buildFeature(context, Icons.star_border_rounded, 'خدمة مميزة',
                'نظام تقييم لضمان الجودة دائماً.'),
          ],
        ),
      ),
    );
  }

  Widget _buildLinksCard(BuildContext context) {
    return Card(
      elevation: 2,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      shadowColor: Colors.black12,
      child: Column(
        children: [
          _buildNavTile(context: context, icon: Icons.privacy_tip_outlined,
            title: 'سياسة خصوصية الراكب',
            subtitle: 'بياناتك، حقوقك، والحماية',
            color: Colors.green.shade700,
            onTap: () => Get.to(() => const PolicyView(title: 'سياسة خصوصية الراكب', sections: riderPrivacySections)),
          ),
          Divider(
              height: 1, indent: 20, endIndent: 20, color: context.palette.border),
          _buildNavTile(context: context, icon: Icons.article_outlined,
            title: 'شروط استخدام الراكب',
            subtitle: 'القواعد، الدفع، والالتزامات',
            color: context.inkOf(Colors.orange, 800),
            onTap: () => Get.to(() => const PolicyView(title: 'شروط استخدام الراكب', sections: riderTermsSections)),
          ),
        ],
      ),
    );
  }

  Widget _buildFeature(BuildContext context, IconData icon, String title, String subtitle) {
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
            child: Icon(icon, color: Colors.orange.shade700, size: 22),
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

  Widget _buildNavTile({required BuildContext context, 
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
