import 'package:basra_taksi/services/unified_api_service.dart';
import 'package:basra_taksi/utils/ui/unified_toast.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:basra_taksi/core/theme/app_colors.dart';

class DestinationChangeApprovalDialog extends StatelessWidget {
  final String tripId;
  final Map<String, dynamic> changeRequest;

  const DestinationChangeApprovalDialog({
    super.key,
    required this.tripId,
    required this.changeRequest,
  });

  @override
  Widget build(BuildContext context) {
    final oldFare = changeRequest['oldFare'] ?? 0.0;
    final newFare = changeRequest['newFare'] ?? 0.0;
    final newAddress =
        changeRequest['newDestination']?['address'] ?? 'غير معروف';

    return AlertDialog(
      title: const Row(
        children: [
          Icon(Icons.location_on, color: Colors.orange, size: 24),
          SizedBox(width: 8),
          Text('⚠️ طلب تغيير الوجهة'),
        ],
      ),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'الراكب يريد تغيير الوجهة:',
            style: TextStyle(fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: context.tintOf(Colors.blue),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('الوجهة الجديدة:'),
                Text(
                  newAddress,
                  style: const TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 15,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('الأجرة القديمة:',
                      style: TextStyle(color: context.palette.textSecondary)),
                  Text(
                    '${oldFare.toInt()} د.ع',
                    style: const TextStyle(fontWeight: FontWeight.bold),
                  ),
                ],
              ),
              Icon(Icons.arrow_forward, color: context.palette.textSecondary),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text('الأجرة الجديدة:',
                      style: TextStyle(color: context.palette.textSecondary)),
                  Text(
                    '${newFare.toInt()} د.ع',
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                      color: newFare > oldFare ? Colors.green : Colors.red,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () {
            Get.back();
            _respondToChange(false);
          },
          child: const Text(
            'رفض',
            style: TextStyle(color: Colors.red, fontSize: 16),
          ),
        ),
        ElevatedButton(
          onPressed: () {
            Get.back();
            _respondToChange(true);
          },
          style: ElevatedButton.styleFrom(
            backgroundColor: Colors.green,
          ),
          child: const Text(
            'موافق',
            style: TextStyle(fontSize: 16),
          ),
        ),
      ],
    );
  }

  Future<void> _respondToChange(bool approved) async {
    try {
      final api = UnifiedApiService.to;

      final response = await api.request(
        'POST',
        '/trips/$tripId/respond-destination-change',
        body: {'approved': approved},
      );

      if (response['success'] == true) {
        if (approved) {
          UnifiedToast.success('تم قبول تغيير الوجهة');
        } else {
          UnifiedToast.info('تم رفض تغيير الوجهة');
        }
      }
    } catch (e) {
      UnifiedToast.error('خطأ في معالجة الطلب');
    }
  }
}
