import 'dart:io';
import 'package:basra_taksi/config/backend_config.dart';
import 'package:basra_taksi/controllers/auth_controller.dart';
import 'package:basra_taksi/main.dart';
import 'package:basra_taksi/services/auth/session_auth.dart';
import 'package:basra_taksi/services/sticker_upload_service.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:http/http.dart' as http;
import 'dart:convert';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';

class DriverStickerView extends StatefulWidget {
  const DriverStickerView({super.key});
  @override
  State<DriverStickerView> createState() => _DriverStickerViewState();
}

class _DriverStickerViewState extends State<DriverStickerView> {
  final _auth = Get.find<AuthController>();
  final _uploader = StickerUploadService.to;

  bool _isLoadingStatus = true;
  Map<String, dynamic>? _stickerData;

  @override
  void initState() {
    super.initState();
    _fetchStatus();

    ever(_uploader.uploadDone, (done) {
      if (done == true && mounted) _fetchStatus();
    });
  }

  Future<void> _fetchStatus() async {
    setState(() => _isLoadingStatus = true);
    try {
      final driverId = _auth.currentUser.value?.id;
      if (driverId == null) return;

      final url = Uri.parse(
          '${BackendConfig.backendUrl}/api/drivers/$driverId/sticker-status');

      final res = await http
          .get(url, headers: await SessionAuth.headers(json: false))
          .timeout(const Duration(seconds: 10));

      if (res.statusCode == 200 && mounted) {
        setState(() => _stickerData = jsonDecode(res.body));
      } else {
        logger.w("Status Error: ${res.statusCode}");
      }
    } catch (e) {
      logger.w("Fetch status error: $e");
    } finally {
      if (mounted) setState(() => _isLoadingStatus = false);
    }
  }

  Future<void> _recordVideo() async {
    final picker = ImagePicker();
    final XFile? videoFile = await picker.pickVideo(
      source: ImageSource.camera,
      maxDuration: const Duration(seconds: 5),
    );

    if (videoFile == null) return;

    final file = File(videoFile.path);
    final sizeKB = await file.length() / 1024;
    final confirm = await _showConfirmDialog(sizeKB);
    if (confirm != true) return;

    final driverId = _auth.currentUser.value?.id;
    if (driverId == null) return;

    _uploader.uploadVideo(videoFile.path, driverId);
  }

  Future<bool?> _showConfirmDialog(double sizeKB) {
    final sizeText = sizeKB > 1024
        ? '${(sizeKB / 1024).toStringAsFixed(1)} MB'
        : '${sizeKB.toStringAsFixed(0)} KB';
    return Get.dialog<bool>(AlertDialog(
      title: const Text('📋 تأكيد قبل الإرسال'),
      content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('حجم الفيديو: $sizeText',
                style: const TextStyle(fontWeight: FontWeight.bold)),
            const SizedBox(height: 10),
            const Text(
              'تأكد أن الفيديو يظهر:\n'
              '• لوحة السيارة بوضوح\n'
              '• ملصق تاكسي البصرة على السيارة\n'
              '• السيارة كاملة في الإطار',
              style: TextStyle(fontSize: 13),
            ),
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                  color: Colors.blue.shade50,
                  borderRadius: BorderRadius.circular(6)),
              child: const Text(
                '💡 الرفع سيستمر في الخلفية\nيمكنك مغادرة الصفحة بأمان',
                style: TextStyle(fontSize: 12, color: Colors.blue),
              ),
            ),
          ]),
      actions: [
        TextButton(
            onPressed: () => Get.back(result: false),
            child: const Text('إعادة التصوير')),
        ElevatedButton(
            onPressed: () => Get.back(result: true),
            style: ElevatedButton.styleFrom(backgroundColor: Colors.green),
            child: const Text('إرسال', style: TextStyle(color: Colors.white))),
      ],
    ));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('🎯 برنامج الملصق'),
        centerTitle: true,
        backgroundColor: Colors.green.shade700,
        foregroundColor: Colors.white,
      ),
      body: Column(children: [
        Obx(() {
          if (!_uploader.isUploading.value) return const SizedBox.shrink();
          return AnimatedContainer(
            duration: const Duration(milliseconds: 300),
            color: Colors.green.shade700,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: Column(children: [
              Row(children: [
                const Icon(Icons.upload, color: Colors.white, size: 16),
                const SizedBox(width: 8),
                Expanded(
                  child: Obx(() => Text(_uploader.statusText.value,
                      style:
                          const TextStyle(color: Colors.white, fontSize: 13))),
                ),
                Obx(() => Text('${(_uploader.progress.value * 100).toInt()}%',
                    style: const TextStyle(
                        color: Colors.white, fontWeight: FontWeight.bold))),
              ]),
              const SizedBox(height: 4),
              Obx(() => LinearProgressIndicator(
                    value: _uploader.progress.value,
                    backgroundColor: Colors.white.withOpacity(0.3),
                    valueColor:
                        const AlwaysStoppedAnimation<Color>(Colors.white),
                  )),
            ]),
          );
        }),
        Expanded(
          child: _isLoadingStatus
              ? const Center(child: CircularProgressIndicator())
              : RefreshIndicator(
                  onRefresh: _fetchStatus,
                  child: SingleChildScrollView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: const EdgeInsets.all(16),
                    child: Column(children: [
                      _buildInfoCard(),
                      const SizedBox(height: 16),
                      _buildStatusCard(),
                      const SizedBox(height: 16),
                      _buildVideoSection(),
                      const SizedBox(height: 16),
                      _buildInstructions(),
                    ]),
                  ),
                ),
        ),
      ]),
    );
  }

  Widget _uploaded(String url, {bool canChange = false}) => Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: canChange ? _recordVideo : null,
          borderRadius: BorderRadius.circular(8),
          child: Container(
              height: 90,
              width: double.infinity,
              decoration: BoxDecoration(
                  color: Colors.grey.shade50,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                    color: canChange
                        ? Colors.green.shade300
                        : Colors.grey.shade300,
                    style: canChange ? BorderStyle.solid : BorderStyle.solid,
                    width: canChange ? 1.5 : 1,
                  )),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Row(children: [
                  Stack(
                    alignment: Alignment.bottomRight,
                    children: [
                      Icon(Icons.check_circle,
                          size: 40, color: Colors.green.shade700),
                      if (canChange)
                        const CircleAvatar(
                          radius: 8,
                          backgroundColor: Colors.white,
                          child:
                              Icon(Icons.sync, size: 12, color: Colors.green),
                        )
                    ],
                  ),
                  const SizedBox(width: 15),
                  Expanded(
                    child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text('تم رفع الفيديو بنجاح',
                              style: TextStyle(
                                  fontWeight: FontWeight.bold, fontSize: 14)),
                          if (canChange)
                            Text('اضغط هنا لإعادة التصوير وتحديث الفيديو',
                                style: TextStyle(
                                    fontSize: 12,
                                    color: Colors.green.shade700,
                                    fontWeight: FontWeight.w500))
                          else
                            const Text('  ',
                                style: TextStyle(
                                    fontSize: 12, color: Colors.grey)),
                        ]),
                  ),
                  if (canChange)
                    Icon(Icons.arrow_forward_ios,
                        size: 16, color: Colors.green.shade300),
                ]),
              )),
        ),
      );
  Widget _buildInfoCard() => Card(
        color: Colors.green.shade50,
        shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
            side: BorderSide(color: Colors.green.shade300)),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Icon(Icons.campaign, color: Colors.green.shade700, size: 28),
              const SizedBox(width: 10),
              Expanded(
                  child: Text('برنامج ملصق تاكسي البصرة',
                      style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                          color: Colors.green.shade800))),
            ]),
            const SizedBox(height: 10),
            const Text('ضع ملصق تاكسي البصرة على سيارتك وافرح بـ:',
                style: TextStyle(fontWeight: FontWeight.w600)),
            const SizedBox(height: 6),
            _row(Icons.money_off, 'إعفاء كامل من العمولة لمدة شهر'),
            _row(Icons.star, 'أولوية في استقبال الطلبات'),
            _row(Icons.verified, 'شارة "شريك معتمد"'),
          ]),
        ),
      );

  Widget _row(IconData icon, String text) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: Row(children: [
          Icon(icon, size: 16, color: Colors.green.shade600),
          const SizedBox(width: 8),
          Expanded(child: Text(text, style: const TextStyle(fontSize: 13))),
        ]),
      );

  Widget _buildStatusCard() {
    final status = _stickerData?['stickerStatus'] ?? 'none';
    final isExempt = _stickerData?['isCommissionExempt'] == true;
    final exemptUntil = _stickerData?['commissionExemptUntil'];
    final rejection = _stickerData?['stickerRejectionReason'];

    Color bg;
    IconData icon;
    String title, sub;
    switch (status) {
      case 'approved':
        bg = Colors.green.shade50;
        icon = Icons.check_circle;
        title = '✅ تم قبول الملصق';
        sub = isExempt && exemptUntil != null
            ? 'إعفاء فعّال حتى: ${DateFormat('yyyy/MM/dd').format(DateTime.parse(exemptUntil))} (شهر واحد)'
            : 'انتهى الإعفاء — صوّر فيديو جديد لتجديده';
        break;
      case 'pending':
        bg = Colors.orange.shade50;
        icon = Icons.hourglass_top;
        title = '⏳ قيد المراجعة';
        sub = 'سيتم مراجعة الفيديو خلال 24 ساعة';
        break;
      case 'rejected':
        bg = Colors.red.shade50;
        icon = Icons.cancel;
        title = '❌ تم رفض الطلب';
        sub = rejection ?? 'يرجى إعادة التقديم بفيديو أوضح';
        break;
      default:
        bg = Colors.grey.shade100;
        icon = Icons.info_outline;
        title = 'لم تشارك بعد';
        sub = 'انضم لبرنامج الملصق وافرح بصفر عمولة!';
    }

    return Card(
      color: bg,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      child: ListTile(
        leading: Icon(icon, size: 36, color: _statusColor(status)),
        title: Text(title,
            style: TextStyle(
                fontWeight: FontWeight.bold, color: _statusColor(status))),
        subtitle: Text(sub),
      ),
    );
  }

  Color _statusColor(String s) {
    switch (s) {
      case 'approved':
        return Colors.green.shade700;
      case 'pending':
        return Colors.orange.shade700;
      case 'rejected':
        return Colors.red.shade700;
      default:
        return Colors.grey.shade700;
    }
  }

  Widget _buildVideoSection() {
    final status = _stickerData?['stickerStatus'] ?? 'none';
    final videoUrl = _stickerData?['stickerImageUrl'];
    final isExempt = _stickerData?['isCommissionExempt'] == true;
    final exemptUntil = _stickerData?['commissionExemptUntil'];

    // ignore: unused_local_variable
    final isActiveExempt = isExempt &&
        exemptUntil != null &&
        DateTime.parse(exemptUntil).isAfter(DateTime.now());

    final canRecord = status == 'none' || status == 'rejected';

    return Card(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            const Icon(Icons.videocam, color: Colors.green),
            const SizedBox(width: 8),
            const Expanded(
                child: Text('فيديو إثبات الملصق',
                    style:
                        TextStyle(fontSize: 16, fontWeight: FontWeight.bold))),
            Obx(() => _uploader.uploadFailed.value
                ? TextButton.icon(
                    onPressed: _recordVideo,
                    icon:
                        const Icon(Icons.refresh, size: 16, color: Colors.red),
                    label: const Text('فشل الرفع! حاول مجدداً',
                        style: TextStyle(color: Colors.red, fontSize: 11)))
                : const SizedBox.shrink()),
          ]),
          const SizedBox(height: 12),
          Obx(() {
            if (_uploader.isUploading.value) return _uploading();

            if (videoUrl != null) {
              return _uploaded(videoUrl, canChange: canRecord);
            }
            return _empty();
          }),
          const SizedBox(height: 12),
          if (canRecord)
            Obx(() => SizedBox(
                  width: double.infinity,
                  height: 52,
                  child: ElevatedButton.icon(
                    onPressed:
                        _uploader.isUploading.value ? null : _recordVideo,
                    icon: Icon(status == 'none'
                        ? Icons.videocam
                        : Icons.refresh_rounded),
                    label: Text(
                      status == 'none'
                          ? '🎥 تصوير فيديو للملصق'
                          : '🔄 تصوير فيديو جديد بدلاً من الحالي',
                      style: const TextStyle(fontWeight: FontWeight.bold),
                    ),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: status == 'rejected'
                          ? Colors.red.shade700
                          : Colors.green.shade700,
                      foregroundColor: Colors.white,
                      elevation: 2,
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12)),
                    ),
                  ),
                ))
          else if (status == 'pending')
            _msgBox(Colors.orange,
                '⏳ فيديوك الحالي قيد المراجعة، لا يمكنك التغيير الآن'),
        ]),
      ),
    );
  }

  Widget _empty() => Container(
      height: 80,
      width: double.infinity,
      decoration: BoxDecoration(
          color: Colors.grey.shade100,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: Colors.grey.shade300)),
      child: const Center(
          child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(Icons.videocam_off, color: Colors.grey),
          SizedBox(width: 8),
          Text('لم يتم رفع فيديو بعد', style: TextStyle(color: Colors.grey)),
        ],
      )));

  Widget _uploading() => Container(
      height: 80,
      width: double.infinity,
      decoration: BoxDecoration(
          color: Colors.blue.shade50,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: Colors.blue.shade200)),
      child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
        const SizedBox(
            width: 22,
            height: 22,
            child: CircularProgressIndicator(strokeWidth: 2)),
        const SizedBox(width: 12),
        Obx(() => Text(_uploader.statusText.value,
            style: TextStyle(color: Colors.blue.shade700))),
      ]));

  Widget _msgBox(MaterialColor color, String msg) => Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
          color: color.shade50, borderRadius: BorderRadius.circular(8)),
      child: Text(msg,
          textAlign: TextAlign.center,
          style: TextStyle(color: color.shade700)));

  Widget _buildInstructions() => Card(
        color: Colors.blue.shade50,
        shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
            side: BorderSide(color: Colors.blue.shade200)),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Icon(Icons.tips_and_updates, color: Colors.blue.shade700),
              const SizedBox(width: 8),
              Text('تعليمات تصوير الفيديو',
                  style: TextStyle(
                      fontWeight: FontWeight.bold,
                      color: Colors.blue.shade800)),
            ]),
            const SizedBox(height: 10),
            _step('1', 'صوّر من داخل التطبيق مباشرة (المعرض مرفوض)'),
            _step('2', 'ابدأ بلوحة السيارة ثم انتقل للملصق'),
            _step('3', 'الملصق واضح ومثبت على السيارة'),
            _step('4', 'مدة الفيديو: 3 إلى 8 ثواني'),
            _step('5', 'إضاءة جيدة وعدم اهتزاز'),
          ]),
        ),
      );

  Widget _step(String n, String t) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          CircleAvatar(
              radius: 10,
              backgroundColor: Colors.blue.shade700,
              child: Text(n,
                  style: const TextStyle(color: Colors.white, fontSize: 11))),
          const SizedBox(width: 10),
          Expanded(child: Text(t, style: const TextStyle(fontSize: 13))),
        ]),
      );
}
