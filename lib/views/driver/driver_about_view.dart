import 'package:flutter/material.dart';
import 'package:get/get.dart';

class DriverAboutView extends StatelessWidget {
  const DriverAboutView({super.key});

  @override
  Widget build(BuildContext context) {
    final gradient = LinearGradient(
      colors: [Colors.orange.shade800, Colors.deepOrange.shade900],
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
    );

    return Scaffold(
      backgroundColor: Colors.grey[50],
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
                    child: const Text(
                      'الإصدار 1.0.0',
                      style: TextStyle(color: Colors.white, fontSize: 14),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 25),
            _buildInfoCard(),
            const SizedBox(height: 20),
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 10),
              child: Align(
                alignment: Alignment.centerRight,
                child: Text(
                  "المستندات القانونية",
                  style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                      color: Colors.black87),
                ),
              ),
            ),
            _buildLinksCard(),
            const SizedBox(height: 40),
            Column(
              children: [
                Text(
                  '© 2025 تاكسي البصرة. جميع الحقوق محفوظة.',
                  style: TextStyle(color: Colors.grey[600], fontSize: 12),
                ),
                const SizedBox(height: 5),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text('صُنع بـ ',
                        style:
                            TextStyle(color: Colors.grey[600], fontSize: 12)),
                    const Icon(Icons.favorite, size: 14, color: Colors.red),
                    Text(' في البصرة ',
                        style:
                            TextStyle(color: Colors.grey[600], fontSize: 12)),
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
      color: Colors.white,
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
            const Text(
              'تاكسي البصرة هو تطبيق نقل ذكي يربط السائقين بالركاب داخل محافظة البصرة بطريقة سهلة وآمنة. هدفنا هو تحسين تجربة النقل من خلال نظام عادل، سريع، ومناسب للجميع.',
              style:
                  TextStyle(height: 1.6, fontSize: 14, color: Colors.black87),
            ),
            const SizedBox(height: 15),
            const Divider(color: Colors.grey),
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
            onTap: () => Get.to(() => const PolicyView(
                  title: 'سياسة خصوصية الكابتن',
                  lastUpdated: '01/01/2025',
                  sections: [
                    {
                      'title': '1. البيانات التي نقوم بجمعها',
                      'content': 'يجمع تطبيق تكسي البصرة البيانات التالية من الكابتن لتحقيق التشغيل الصحيح للخدمة:\n\n'
                          '1.1 بيانات التسجيل:\n'
                          '• الاسم الكامل\n'
                          '• رقم الهاتف\n'
                          '• البريد الإلكتروني (عند توفره)\n'
                          '• كلمة المرور\n'
                          '• صورة شخصية (اختياري)\n\n'
                          '1.2 بيانات المركبة:\n'
                          '• نوع المركبة، رقم اللوحة، اللون.\n'
                          '• المستندات المُثبتة لملكية السيارة أو تصريح العمل.\n\n'
                          '1.3 بيانات الموقع الجغرافي:\n'
                          '• موقع الكابتن الحالي بالوقت الفعلي أثناء تشغيل التطبيق أو قبول الطلبات.\n'
                          '• سجلات تنقلات الرحلات الماضية.\n\n'
                          '1.4 بيانات التحقق والأمان:\n'
                          '• رقم الهوية أو المستمسكات المطلوبة للتحقق.\n'
                          '• صورة اجازة السائق.\n\n'
                          '1.5 بيانات الاستخدام:\n'
                          '• تقييمات المستخدمين وسجل الرحلات.'
                    },
                    {
                      'title': '2. كيفية استخدام البيانات',
                      'content': 'نستخدم بيانات الكابتن للأغراض التالية:\n'
                          '• تشغيل التطبيق وتوفير الخدمة.\n'
                          '• تحديد موقعك لعرضه للركاب وإدارة الرحلات.\n'
                          '• مطابقة طلبات الركاب مع أقرب كابتن متاح.\n'
                          '• حساب الأجرة وإدارة المدفوعات.\n'
                          '• تحسين جودة الخدمة وحل المشكلات.\n'
                          '• الأمان ومنع الاحتيال.\n'
                          '• التواصل مع الكابتن لإرسال الإشعارات وتنبيهات الرحلات.'
                    },
                    {
                      'title': '3. مشاركة البيانات',
                      'content': 'قد تتم مشاركة بيانات الكابتن مع:\n\n'
                          '3.1 الركّاب:\n'
                          '• الاسم الأول، التقييم، موقعك التقريبي، وصورة لوحة السيارة.\n\n'
                          '3.2 الأطراف الثالثة (عند الضرورة):\n'
                          '• مزودي خدمات الدفع وجهات إنفاذ القانون (عند وجود طلب رسمي).\n'
                          '• شركات التحليل التقني.\n\n'
                          '*لا نقوم ببيع أو تأجير أي بيانات شخصية.*'
                    },
                    {
                      'title': '4. حماية البيانات',
                      'content': 'نلتزم بحماية بيانات الكابتن عبر:\n'
                          '• تشفير البيانات أثناء الإرسال.\n'
                          '• تخزين آمن للمعلومات الحساسة.\n'
                          '• عدم السماح بالوصول للبيانات إلا للموظفين المصرّح لهم فقط.\n'
                          '• أنظمة حماية تمنع الاختراقات.\n\n'
                          'ومع ذلك، لا يمكن ضمان حماية كاملة 100% في الإنترنت.'
                    },
                    {
                      'title': '5. حقوق الكابتن',
                      'content': 'يحق لك ككابتن:\n'
                          '• الوصول إلى بياناتك الشخصية.\n'
                          '• طلب تعديل أو تحديث المعلومات.\n'
                          '• طلب حذف الحساب (مع مراعاة المتطلبات القانونية لتخزين سجلات الرحلات).'
                    },
                    {
                      'title': '6. الاحتفاظ بالبيانات',
                      'content':
                          'نحتفظ ببيانات الكابتن طوال فترة استخدامك للتطبيق، وبعد إغلاق الحساب لفترة محدودة للامتثال للمتطلبات القانونية أو حل النزاعات.'
                    },
                    {
                      'title': '7. التعديلات والتواصل',
                      'content':
                          'يحق للتطبيق تحديث السياسة في أي وقت مع إشعارك بالتغييرات الجوهرية.\n\n'
                              'لأي استفسار يرجى التواصل عبر قسم "الدعم" داخل التطبيق.'
                    },
                  ],
                )),
          ),
          Divider(
              height: 1, indent: 20, endIndent: 20, color: Colors.grey[200]),
          _buildNavTile(
            icon: Icons.gavel_outlined,
            title: 'شروط الاستخدام للكابتن',
            subtitle: 'القواعد، الحقوق، والواجبات',
            color: Colors.deepOrange.shade700,
            onTap: () => Get.to(() => const PolicyView(
                  title: 'شروط استخدام الكابتن',
                  lastUpdated: '01/01/2025',
                  sections: [
                    {
                      'title': '1. التسجيل واستخدام الحساب',
                      'content': '1. يجب على الكابتن تقديم معلومات صحيحة وكاملة أثناء التسجيل.\n'
                          '2. يلتزم الكابتن بالحفاظ على سرية بيانات تسجيل الدخول.\n'
                          '3. يحق للتطبيق رفض تسجيل أي كابتن أو تعليق حسابه دون إبداء الأسباب إذا ثبتت المخالفة.\n'
                          '4. الكابتن هو المسؤول عن جميع الأنشطة عبر حسابه.'
                    },
                    {
                      'title': '2. متطلبات الكابتن والمركبة',
                      'content': '1. يجب امتلاك اجازة قيادة سارية المفعول.\n'
                          '2. يجب أن تكون المركبة صالحة ومستوفية للشروط القانونية والفنية.\n'
                          '3. يجب أن تكون وثائق المركبة (السنوية، التأمين) سارية.\n'
                          '4. يلتزم الكابتن بنظافة المركبة وحسن التعامل.\n'
                          '5. لا يُسمح باستخدام مركبة غير مسجّلة إلا بموافقة مسبقة.'
                    },
                    {
                      'title': '3. أداء الرحلات وتقديم الخدمة',
                      'content': '1. يلتزم الكابتن بالوصول لموقع الراكب في الوقت المحدد.\n'
                          '2. يجب الالتزام بالمسار الأمثل إلا بطلب من الراكب.\n'
                          '3. يحظر منع الراكب من إكمال الرحلة دون مبرر.\n'
                          '4. يحظر طلب مبالغ إضافية خارج قيمة الرحلة المحددة بالتطبيق.\n'
                          '5. يلتزم الكابتن بالسلوك المهني وعدم مضايقة الراكب.'
                    },
                    {
                      'title': '4. الأمان والالتزام القانوني',
                      'content': '1. الالتزام بقوانين المرور في العراق.\n'
                          '2. يمنع استخدام الهاتف أثناء القيادة إلا بمثبت.\n'
                          '3. يحظر حمل أي مواد ممنوعة أو خطرة.\n'
                          '4. الكابتن مسؤول عن أي مخالفة أو ضرر نتيجة قيادته.'
                    },
                    {
                      'title': '5. الأجرة والمدفوعات',
                      'content': '1. يتم احتساب الأجرة وفق النظام المعتمد ولا يجوز تعديلها يدوياً.\n'
                          '2. يحق للتطبيق استقطاع نسبة عمولة تشغيل.\n'
                          '3. تسوية الدفعات تتم وفق الآلية المعتمدة (نقدي/رصيد).\n'
                          '4. يحتفظ التطبيق بحق تعديل الأسعار أو العمولة في أي وقت.'
                    },
                    {
                      'title': '6. التقييم والسلوك المحظور',
                      'content':
                          '• يحصل الكابتن على تقييم بعد كل رحلة. انخفاض التقييم قد يؤدي لتعليق الحساب.\n'
                              '• يُمنع استخدام التطبيق لأغراض غير قانونية أو تشغيل الحساب بواسطة شخص آخر.\n'
                              '• يمنع التدخين أثناء وجود الركاب.'
                    },
                    {
                      'title': '7. إيقاف الحساب والمسؤولية',
                      'content':
                          '• يحق للتطبيق تعليق الحساب عند تقديم معلومات مزيفة، التلاعب بالأسعار، أو كثرة الشكاوى.\n'
                              '• التطبيق ليس مسؤولاً عن أي أضرار ناتجة عن قيادة الكابتن أو فقدان الأغراض داخل المركبة.'
                    },
                    {
                      'title': '8. التواصل',
                      'content':
                          'للاستفسارات، يمكن التواصل عبر البريد الإلكتروني أو قسم "الدعم" داخل التطبيق.'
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
