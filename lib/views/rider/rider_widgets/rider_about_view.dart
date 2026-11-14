import 'package:flutter/material.dart';
import 'package:get/get.dart';

class RiderAboutView extends StatelessWidget {
  const RiderAboutView({super.key});

  @override
  Widget build(BuildContext context) {
    final gradient = LinearGradient(
      colors: [Colors.orange.shade400, Colors.deepOrange.shade600],
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
    );

    return Scaffold(
      backgroundColor: Colors.grey[50],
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
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 25),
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
                    child: const Text(
                      'الإصدار 1.0.0',
                      style: TextStyle(color: Colors.white, fontSize: 14),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 30),
            _buildInfoCard(),
            const SizedBox(height: 20),
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 10),
              child: Align(
                alignment: Alignment.centerRight,
                child: Text(
                  "مركز المعلومات القانونية",
                  style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                      color: Colors.black87),
                ),
              ),
            ),
            _buildLinksCard(),
            const SizedBox(height: 30),
            Column(
              children: [
                Text(
                  '© 2025 تاكسي البصرة. جميع الحقوق محفوظة.',
                  style: TextStyle(color: Colors.grey[600], fontSize: 12),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 8),
                Text(
                  'صُنع بـ ❤️ لخدمة أهل البصرة',
                  style: TextStyle(color: Colors.grey[600], fontSize: 12),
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
      color: Colors.white,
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
            const Text(
              'تاكسي البصرة هو تطبيق نقل حديث وسهل الاستخدام، صُمم لتوفير رحلات آمنة وسريعة داخل محافظة البصرة. من خلاله يمكنك طلب سيارة في أي وقت ومعرفة التكلفة التقريبية، مع متابعة السائق مباشرة.',
              style:
                  TextStyle(height: 1.6, fontSize: 14, color: Colors.black87),
            ),
            const SizedBox(height: 16),
            const Divider(color: Colors.grey),
            const SizedBox(height: 16),
            _buildFeature(Icons.map_outlined, 'تتبع مباشر',
                'شاهد موقع السائق وتتبع مسارك بدقة.'),
            _buildFeature(Icons.security_outlined, 'أمان كامل',
                'رحلات آمنة مع سائقين معتمدين.'),
            _buildFeature(Icons.star_border_rounded, 'خدمة مميزة',
                'نظام تقييم لضمان الجودة دائماً.'),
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
            icon: Icons.privacy_tip_outlined,
            title: 'سياسة خصوصية الراكب',
            subtitle: 'بياناتك، حقوقك، والحماية',
            color: Colors.green.shade700,
            onTap: () => Get.to(() => const PolicyView(
                  title: 'سياسة خصوصية الراكب',
                  lastUpdated: '01/01/2025',
                  sections: [
                    {
                      'title': '1. البيانات التي نقوم بجمعها',
                      'content': 'نجمع البيانات التالية لتحقيق التشغيل الصحيح للخدمة وضمان الجودة:\n\n'
                          '1.1 بيانات التسجيل:\n'
                          '• الاسم الكامل، رقم الهاتف، البريد الإلكتروني (إن وجد)، والصورة الشخصية (اختياري).\n\n'
                          '1.2 بيانات الموقع الجغرافي:\n'
                          '• موقعك الحالي لتحديد مكان الالتقاء، وموقعك أثناء الرحلة لتحديد المسار.\n\n'
                          '1.3 بيانات الدفع:\n'
                          '• طرق الدفع وسجلات المعاملات.\n\n'
                          '1.4 بيانات الاستخدام:\n'
                          '• سجل الطلبات، تقييمات الكباتن، ونوع الجهاز.'
                    },
                    {
                      'title': '2. كيفية استخدام البيانات',
                      'content': 'نستخدم بياناتك للأغراض التالية:\n'
                          '• تشغيل التطبيق وتوفير الخدمة (تحديد الموقع، تخصيص كابتن، احتساب الأجرة).\n'
                          '• تحسين تجربة المستخدم وتطوير الخدمات.\n'
                          '• إدارة المدفوعات وإرسال الإيصالات.\n'
                          '• زيادة الأمان ومنع الاحتيال.\n'
                          '• خدمة العملاء وإرسال الإشعارات والتنبيهات.'
                    },
                    {
                      'title': '3. مشاركة البيانات',
                      'content': 'قد تتم مشاركة بياناتك فقط وفق الحالات التالية:\n\n'
                          '• مع الكابتن: يظهر للكابتن (اسمك الأول، موقع الالتقاء، الوجهة، وتقييمك).\n'
                          '• مع أطراف ثالثة: مزودي خدمات الدفع أو الجهات القانونية عند وجود أمر رسمي.\n'
                          '• الحماية من الاحتيال: لكشف الأنشطة المشبوهة.\n\n'
                          '*نؤكد أننا لا نبيع أو نشارك معلوماتك لأي طرف لغايات تسويقية.*'
                    },
                    {
                      'title': '4. حماية البيانات',
                      'content':
                          'نستخدم تقنيات حديثة لحماية بيانات الراكب، بما في ذلك تشفير البيانات وخوادم آمنة. ومع ذلك، لا يمكن ضمان حماية 100% عبر الإنترنت.'
                    },
                    {
                      'title': '5. حقوق الراكب',
                      'content': 'يحق لك:\n'
                          '• الوصول إلى معلوماتك الشخصية.\n'
                          '• طلب تعديل بياناتك أو تحديثها.\n'
                          '• طلب حذف الحساب (مع مراعاة الاحتفاظ القانوني ببعض البيانات مثل سجل الرحلات).'
                    },
                    {
                      'title': '6. الاحتفاظ بالبيانات وملفات الكوكيز',
                      'content':
                          '• نحتفظ ببياناتك خلال فترة استخدامك للتطبيق، وبعد إغلاق الحساب لمدة محدودة للامتثال للقوانين.\n'
                              '• قد يستخدم التطبيق ملفات كوكيز لتحسين الأداء وتجربة الاستخدام.'
                    },
                    {
                      'title': '7. التواصل معنا',
                      'content':
                          'للاستفسار أو تقديم ملاحظات، يمكنك التواصل عبر البريد الإلكتروني أو قسم الدعم داخل التطبيق.'
                    },
                  ],
                )),
          ),
          Divider(
              height: 1, indent: 20, endIndent: 20, color: Colors.grey[200]),
          _buildNavTile(
            icon: Icons.article_outlined,
            title: 'شروط استخدام الراكب',
            subtitle: 'القواعد، الدفع، والالتزامات',
            color: Colors.orange.shade800,
            onTap: () => Get.to(() => const PolicyView(
                  title: 'شروط استخدام الراكب',
                  lastUpdated: '01/01/2025',
                  sections: [
                    {
                      'title': '1. إنشاء الحساب واستخدامه',
                      'content': '1. يجب على الراكب تقديم معلومات صحيحة ودقيقة أثناء التسجيل.\n'
                          '2. يلتزم الراكب بالمحافظة على سرية بيانات حسابه.\n'
                          '3. يحق للتطبيق تعليق أو إيقاف حساب الراكب في حال وجود مخالفات.\n'
                          '4. يتحمل الراكب المسؤولية الكاملة عن أي استخدام يتم عبر حسابه.'
                    },
                    {
                      'title': '2. استخدام الخدمة وإجراء الطلبات',
                      'content': '• يقوم الراكب بطلب الرحلات من خلال التطبيق فقط.\n'
                          '• يجب تحديد الموقع الصحيح للالتقاء والوجهة.\n'
                          '• يلتزم الراكب بالركوب في الوقت المحدد بعد وصول الكابتن.\n'
                          '• يحق للتطبيق إلغاء الرحلة في حال تأخر الراكب أو عدم استجابته.'
                    },
                    {
                      'title': '3. الأجرة والدفع',
                      'content': '• يتم احتساب أجرة الرحلة من خلال النظام المعتمد داخل التطبيق.\n'
                          '• يوافق الراكب على دفع الأجرة المحددة دون اعتراض.\n'
                          '• قد يتضمن السعر رسومًا إضافية (وقت الذروة، المسافات الطويلة).\n'
                          '• لا يحق للراكب طلب استرجاع الأجرة بعد إتمام الرحلة إلا بقرار من الدعم.'
                    },
                    {
                      'title': '4. سلوك الراكب أثناء الرحلة',
                      'content': '• يلتزم الراكب باحترام الكابتن وعدم الإساءة.\n'
                          '• يمنع التدخين داخل المركبة أو نقل مواد خطرة.\n'
                          '• الراكب مسؤول عن أي أضرار يتسبب بها داخل المركبة.'
                    },
                    {
                      'title': '5. الإلغاء وعدم الحضور',
                      'content': '• يحق للراكب إلغاء الرحلة قبل وصول الكابتن.\n'
                          '• إذا وصل الكابتن للموقع ولم يحضر الراكب، قد تُفرض رسوم إلغاء.\n'
                          '• يحق للتطبيق اتخاذ إجراءات ضد التكرار في عدم الحضور.'
                    },
                    {
                      'title': '6. الأمان والمسؤوليات',
                      'content': '• التطبيق غير مسؤول عن أي أغراض ينساها الراكب داخل المركبة.\n'
                          '• التطبيق ليس مسؤولًا عن أي تصرفات تقع خارج نظام التطبيق.\n'
                          '• الراكب مسؤول عن التأكد من استقلاله المركبة الصحيحة.'
                    },
                    {
                      'title': '7. التقييمات والسلوك المحظور',
                      'content': '• يمكن للراكب تقييم الكابتن بموضوعية.\n'
                          '• يُمنع استخدام التطبيق للتحرش، أو طلب رحلات وهمية، أو التلاعب بالأسعار.'
                    },
                    {
                      'title': '8. إيقاف الحساب',
                      'content':
                          'يحق للتطبيق إيقاف الحساب في حالات: إساءة الاستخدام، تقديم معلومات غير صحيحة، أو تكرار إلغاء الرحلات.'
                    },
                  ],
                )),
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
              color: Colors.orange.shade50,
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
                        color: Colors.grey[700], fontSize: 13, height: 1.4)),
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
                      style: TextStyle(color: Colors.grey[600], fontSize: 12)),
                ],
              ),
            ),
            Icon(Icons.arrow_forward_ios_rounded,
                size: 16, color: Colors.grey[400]),
          ],
        ),
      ),
    );
  }
}

class PolicyView extends StatelessWidget {
  final String title;
  final String lastUpdated;
  final List<Map<String, String>> sections;

  const PolicyView({
    super.key,
    required this.title,
    required this.sections,
    this.lastUpdated = '',
  });

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        title: Text(title,
            style: const TextStyle(
                color: Colors.black87, fontWeight: FontWeight.bold)),
        centerTitle: true,
        backgroundColor: Colors.white,
        elevation: 1,
        iconTheme: const IconThemeData(color: Colors.black87),
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (lastUpdated.isNotEmpty)
              ...sections.map((section) => _buildSection(section)),
            const SizedBox(height: 30),
            Center(
              child: Text(
                'نهاية الوثيقة',
                style: TextStyle(color: Colors.grey.shade400, fontSize: 12),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSection(Map<String, String> section) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 30),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            section['title']!,
            style: const TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w800,
              color: Colors.black,
            ),
          ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.only(right: 12),
            decoration: BoxDecoration(
                border: Border(
                    right: BorderSide(
                        color: Colors.orange.withOpacity(0.5), width: 3))),
            child: Text(
              section['content']!,
              style: TextStyle(
                fontSize: 15,
                height: 1.8,
                color: Colors.grey[800],
              ),
              textAlign: TextAlign.justify,
            ),
          ),
        ],
      ),
    );
  }
}
