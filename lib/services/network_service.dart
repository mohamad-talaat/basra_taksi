import 'dart:async';
import 'dart:io';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:get/get.dart';
import 'package:basra_taksi/utils/safe_log.dart';

class NetworkService extends GetxService {
  final RxBool hasInternet = true.obs;

  StreamSubscription<List<ConnectivityResult>>? _connectivitySub;
  Timer? _periodicTimer;
  bool _isChecking = false;

  @override
  void onInit() {
    super.onInit();
    // يبدأ الاستماع فوراً عند تشغيل التطبيق تلقائياً دون الحاجة لاستدعاء يدوي
    _startSetup();
  }

  Future<void> _startSetup() async {
    await Future.delayed(const Duration(milliseconds: 1000));
    await checkRealConnection();

    // الاستماع الفوري لأي تغيير في الشبكة (واي فاي أو بيانات الهاتف)
    _connectivitySub = Connectivity()
        .onConnectivityChanged
        .listen((_) => checkRealConnection());

    // فحص دوري ذكي كل 15 ثانية للتأكد من استقرار الإنترنت الفعلي
    _periodicTimer = Timer.periodic(
      const Duration(seconds: 15),
      (_) => checkRealConnection(),
    );
  }

  Future<void> checkRealConnection() async {
    if (_isChecking) return;
    _isChecking = true;

    bool isConnected = await _hasRealInternet();

    // في حال الفشل، ننتظر ثانيتين ونعيد الفحص للتأكد من استقرار الشبكة
    if (!isConnected) {
      await Future.delayed(const Duration(seconds: 2));
      isConnected = await _hasRealInternet();
    }

    // تحديث القيمة بشكل تفاعلي فوري
    hasInternet.value = isConnected;
    _isChecking = false;
  }

  Future<bool> _hasRealInternet() async {
    // 1. محاولة الاتصال المباشر بالسيرفر الفعلي لتكسي البصرة
    try {
      final socket = await Socket.connect(
        '5.9.160.113', 
        3000, 
        timeout: const Duration(milliseconds: 2000),
      );
      socket.destroy();
      return true;
    } catch (err) { logSwallowed('network_service._hasRealInternet', err); }

    // 2. فحص الرصيد الفارغ وشريحة الهاتف عبر HTTPS موثوق وآمن (يمنع الخداع)
    try {
      final client = HttpClient()
        ..connectionTimeout = const Duration(milliseconds: 2500);
      
      final request = await client.getUrl(Uri.parse('https://clients3.google.com/generate_204'));
      final response = await request.close();
      client.close();
      
      return response.statusCode == 204;
    } catch (_) {
      return false;
    }
  }

  @override
  void onClose() {
    _connectivitySub?.cancel();
    _periodicTimer?.cancel();
    super.onClose();
  }
}
