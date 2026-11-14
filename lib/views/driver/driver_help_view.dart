import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

class DriverHelpView extends StatelessWidget {
  const DriverHelpView({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('المساعدة والدعم'),
        centerTitle: true,
        backgroundColor: Colors.orange,
        foregroundColor: Colors.white,
      ),
      body: ListView(
        children: [
          _buildSection(
            'تواصل معنا',
            [
              _buildContactTile(
                icon: Icons.phone,
                title: 'الاتصال الهاتفي',
                subtitle: '+964 771 299 8898',
                onTap: () => _launchPhone('+9647712998898'),
              ),
              _buildContactTile(
                icon: Icons.email,
                title: 'البريد الإلكتروني',
                subtitle: 'taxialbasra@gmail.com',
                onTap: () => _launchEmail('taxialbasra@gmail.com'),
              ),
            ],
          ),
          _buildSection(
            'الأسئلة الشائعة',
            [
              _buildFaqTile(
                'كيف أبدأ رحلة جديدة؟',
                'افتح التطبيق وانتظر طلب رحلة من الراكب، ثم اقبل الطلب وابدأ الرحلة.',
              ),
              _buildFaqTile(
                'كيف أستلم أرباحي؟',
                'يتم تحويل الأرباح تلقائياً إلى حسابك البنكي كل أسبوع.',
              ),
              _buildFaqTile(
                'ماذا أفعل في حالة الطوارئ؟',
                'اضغط على زر الطوارئ في التطبيق أو اتصل بالشرطة 104.',
              ),
              _buildFaqTile(
                'كيف أحدث معلومات مركبتي؟',
                'اذهب إلى الإعدادات > معلومات المركبة لتحديث البيانات.',
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildSection(String title, List<Widget> children) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.all(16),
          child: Text(
            title,
            style: const TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.bold,
            ),
          ),
        ),
        ...children,
        const Divider(height: 24, thickness: 6),
      ],
    );
  }

  Widget _buildContactTile({
    required IconData icon,
    required String title,
    required String subtitle,
    required VoidCallback onTap,
  }) {
    return ListTile(
      leading: Icon(icon, color: Colors.orange[700]),
      title: Text(title),
      subtitle: Text(subtitle),
      trailing: const Icon(Icons.arrow_forward_ios, size: 16),
      onTap: onTap,
    );
  }

  Widget _buildFaqTile(String question, String answer) {
    return ExpansionTile(
      leading: Icon(Icons.help_outline, color: Colors.orange[700]),
      title: Text(question),
      children: [
        Padding(
          padding: const EdgeInsets.all(16),
          child: Text(
            answer,
            style: const TextStyle(height: 1.5),
          ),
        ),
      ],
    );
  }

  void _launchPhone(String phone) async {
    final uri = Uri.parse('tel:$phone');
    if (await canLaunchUrl(uri)) {
      await launchUrl(uri);
    }
  }

  void _launchEmail(String email) async {
    final uri = Uri.parse('mailto:$email');
    if (await canLaunchUrl(uri)) {
      await launchUrl(uri);
    }
  }
}
