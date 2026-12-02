import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

class RiderHelpView extends StatelessWidget {
  const RiderHelpView({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('المساعدة والدعم'),
      ),
      body: ListView(
        padding: EdgeInsets.only(
            bottom: MediaQuery.viewPaddingOf(context).bottom + 16),
        children: [
          _buildSection(
            'تواصل معنا',
            [
              _buildContactTile(
                icon: Icons.phone,
                title: 'الاتصال الهاتفي',
                subtitle: '+9647712998898',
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
                'كيف أطلب رحلة؟',
                'حدد موقع الانطلاق والوجهة على الخريطة، ثم اضغط على "طلب رحلة".',
              ),
              _buildFaqTile(
                'كيف أدفع تكلفة الرحلة؟',
                'يمكنك الدفع نقداً للسائق أو عبر المحفظة الإلكترونية في التطبيق.',
              ),
              _buildFaqTile(
                'ماذا أفعل إذا نسيت شيئاً في السيارة؟',
                'تواصل مع السائق مباشرة عبر التطبيق أو اتصل بخدمة العملاء.',
              ),
              _buildFaqTile(
                'كيف أقيّم السائق؟',
                'بعد انتهاء الرحلة، يمكنك تقييم السائق من 1 إلى 5 نجوم وكتابة تعليق.',
              ),
              _buildFaqTile(
                'هل يمكنني إلغاء الرحلة؟',
                'نعم، يمكنك إلغاء الرحلة قبل وصول السائق، لكن قد تُفرض رسوم إلغاء.',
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
      leading: Icon(icon, color: Colors.blue[700]),
      title: Text(title),
      subtitle: Text(subtitle),
      trailing: const Icon(Icons.arrow_forward_ios, size: 16),
      onTap: onTap,
    );
  }

  Widget _buildFaqTile(String question, String answer) {
    return ExpansionTile(
      leading: Icon(Icons.help_outline, color: Colors.blue[700]),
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
