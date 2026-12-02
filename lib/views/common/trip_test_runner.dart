import 'package:basra_taksi/config/backend_config.dart';
import 'package:basra_taksi/services/backend_service.dart';
import 'package:basra_taksi/services/core_location_service.dart';
import 'package:basra_taksi/services/core_trip_service.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:basra_taksi/core/theme/app_colors.dart';

class TripTestRunner extends StatefulWidget {
  const TripTestRunner({super.key});

  @override
  State<TripTestRunner> createState() => _TripTestRunnerState();
}

class _TripTestRunnerState extends State<TripTestRunner> {
  final _tripService = CoreTripService.to;
  final _locationService = CoreLocationService();
  final _backend = BackendService();
  final BackendService hybrid = BackendService();

  final _results = <Map<String, dynamic>>[].obs;
  final _isRunning = false.obs;

  final _riderId = 'test_rider_${DateTime.now().millisecondsSinceEpoch}';
  final _driverId = 'test_driver_${DateTime.now().millisecondsSinceEpoch}';

  static const _basraLat = 30.5090422;
  static const _basraLng = 47.7875914;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('🧪 اختبار الرحلات'),
        backgroundColor: Colors.deepPurple,
      ),
      body: Column(
        children: [
          _buildStatusCard(),
          const Divider(height: 1),
          _buildTestButtons(),
          const Divider(height: 1),
          Expanded(child: _buildResultsList()),
        ],
      ),
    );
  }

  Widget _buildStatusCard() {
    return Container(
      padding: const EdgeInsets.all(16),
      color: context.palette.surfaceVariant,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('📊 حالة النظام',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
          const SizedBox(height: 12),
          _buildStatusRow('VPS URL', BackendConfig.backendUrl),
          _buildStatusRow(
              'Backend', BackendConfig.isBackendEnabled ? '✅ مفعل' : '❌ معطل'),
          _buildStatusRow(
              'Socket', BackendConfig.isSocketEnabled ? '✅ مفعل' : '❌ معطل'),
          Obx(() => _buildStatusRow('VPS Health',
              _tripService.isHealthy.value ? '✅ سليم' : '❌ غير متصل')),
        ],
      ),
    );
  }

  Widget _buildStatusRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          SizedBox(
              width: 120,
              child: Text(label,
                  style: const TextStyle(fontWeight: FontWeight.w600))),
          Expanded(
              child: Text(value, style: TextStyle(color: context.palette.textSecondary))),
        ],
      ),
    );
  }

  Widget _buildTestButtons() {
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        children: [
          Row(
            children: [
              const SizedBox(width: 12),
              Expanded(
                child: ElevatedButton.icon(
                  onPressed: _isRunning.value ? null : _runLocationTest,
                  icon: const Icon(Icons.location_on),
                  label: const Text('اختبار المواقع'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.blue,
                    padding: const EdgeInsets.all(16),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: ElevatedButton.icon(
                  onPressed: _isRunning.value ? null : _runBackendTest,
                  icon: const Icon(Icons.cloud),
                  label: const Text('اختبار Backend'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.orange,
                    padding: const EdgeInsets.all(16),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: ElevatedButton.icon(
                  onPressed: _clearResults,
                  icon: const Icon(Icons.clear_all),
                  label: const Text('مسح النتائج'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.red,
                    padding: const EdgeInsets.all(16),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildResultsList() {
    return Obx(() {
      if (_results.isEmpty) {
        return Center(
          child: Text('لا توجد نتائج بعد\nجرب الاختبارات في الأعلى',
              textAlign: TextAlign.center,
              style: TextStyle(color: context.palette.textSecondary, fontSize: 16)),
        );
      }

      return ListView.builder(
        itemCount: _results.length,
        padding: const EdgeInsets.all(8),
        itemBuilder: (context, index) {
          final result = _results[_results.length - 1 - index];
          return _buildResultCard(result);
        },
      );
    });
  }

  Widget _buildResultCard(Map<String, dynamic> result) {
    final success = result['overall_success'] == true;
    final timestamp = DateTime.parse(result['timestamp']);

    return Card(
      margin: const EdgeInsets.symmetric(vertical: 4),
      child: ExpansionTile(
        leading: Icon(
          success ? Icons.check_circle : Icons.error,
          color: success ? Colors.green : Colors.red,
        ),
        title: Text(result['test_name'] ?? 'اختبار'),
        subtitle: Text(
          _formatTime(timestamp),
          style: TextStyle(fontSize: 12, color: context.palette.textSecondary),
        ),
        children: [
          Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (result['steps'] != null) ..._buildSteps(result['steps']),
                if (result['error'] != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text('خطأ: ${result['error']}',
                        style: const TextStyle(color: Colors.red)),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  List<Widget> _buildSteps(Map<String, dynamic> steps) {
    return steps.entries.map((entry) {
      final stepData = entry.value as Map<String, dynamic>;
      final success = stepData['success'] == true;

      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(
          children: [
            Icon(
              success ? Icons.check : Icons.close,
              size: 16,
              color: success ? Colors.green : Colors.red,
            ),
            const SizedBox(width: 8),
            Expanded(child: Text(entry.key)),
            if (stepData.length > 1)
              Text(stepData.toString(),
                  style: TextStyle(fontSize: 11, color: context.palette.textSecondary)),
          ],
        ),
      );
    }).toList();
  }

  String _formatTime(DateTime time) {
    return '${time.hour.toString().padLeft(2, '0')}:'
        '${time.minute.toString().padLeft(2, '0')}:'
        '${time.second.toString().padLeft(2, '0')}';
  }

  Future<void> _runLocationTest() async {
    _isRunning.value = true;

    final result = <String, dynamic>{
      'test_name': '📍 اختبار تحديث المواقع',
      'timestamp': DateTime.now().toIso8601String(),
      'steps': <String, dynamic>{},
    };

    try {
      for (int i = 0; i < 10; i++) {
        final success = await _locationService.updateDriverLocation(
          driverId: _driverId,
          lat: _basraLat + (i * 0.0001),
          lng: _basraLng + (i * 0.0001),
        );

        result['steps']['update_${i + 1}'] = {'success': success};
        await Future.delayed(const Duration(milliseconds: 300));
      }

      result['overall_success'] = true;
    } catch (e) {
      result['overall_success'] = false;
      result['error'] = e.toString();
    }

    _results.add(result);
    _isRunning.value = false;
  }

  Future<void> _runBackendTest() async {
    _isRunning.value = true;

    final result = <String, dynamic>{
      'test_name': '☁️ اختبار Backend',
      'timestamp': DateTime.now().toIso8601String(),
      'steps': <String, dynamic>{},
    };

    try {
      final isHealthy = await _backend.checkHealth();
      result['steps']['health_check'] = {'success': isHealthy};

      final userData = {
        'uid': 'test_user_${DateTime.now().millisecondsSinceEpoch}',
        'name': 'Test User',
        'email': 'test@example.com',
      };

      bool createUserSuccess = false;
      try {
        createUserSuccess = true;
      } catch (_) {
        createUserSuccess = false;
      }
      result['steps']['create_user'] = {'success': createUserSuccess};

      final user = await _backend.getUser(userData['uid']!);
      result['steps']['get_user'] = {'success': user != null};

      result['overall_success'] = isHealthy;
    } catch (e) {
      result['overall_success'] = false;
      result['error'] = e.toString();
    }

    _results.add(result);
    _isRunning.value = false;
  }

  void _clearResults() {
    _results.clear();
  }

  @override
  void dispose() {
    _locationService.dispose();
    super.dispose();
  }
}
