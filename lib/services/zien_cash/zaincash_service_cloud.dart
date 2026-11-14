import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:basra_taksi/main.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:http/http.dart' as http;
import '../../config/backend_config.dart';
import '../backend_service.dart';


class ZainCashService extends GetxService {
  static ZainCashService get to => Get.find();

  final BackendService _backend = BackendService();
  final RxBool isLoading = false.obs;

  late Map<String, dynamic> _config;
  bool _isConfigLoaded = false;

  String get baseUrl => _config['baseUrl'] ?? 'https://test.zaincash.iq';
  String get merchantId => _config['merchantId'] ?? '5ffacf6612b5777c6d44266f';
  String get msisdn => _config['msisdn'] ?? '9647835077893';

  @override
  void onInit() {
    super.onInit();
    _loadConfig();
  }

  Future<void> _loadConfig() async {
    try {
      final doc = await _backend.getDocument('appsettings', 'zaincash_config');

      if (doc != null) {
        if (doc['data'] != null) {
          _config = Map<String, dynamic>.from(doc['data']);
        } else {
          _config = Map<String, dynamic>.from(doc);
        }
        _isConfigLoaded = true;
        logger.i('✅ ZainCash config loaded');
      } else {
        logger.w('⚠️ إعدادات زين كاش غير موجودة — تحفيظ القيم الافتراضية في الداتا بيز');
        _config = {
          'id': 'zaincash_config',
          'baseUrl': 'https://test.zaincash.iq',
          'merchantId': '5ffacf6612b5777c6d44266f',
          'msisdn': '9647835077893',
          'secretKey': 'ZAINCASH_TEST_SECRET_KEY',
          'isTestMode': true,
          'createdAt': DateTime.now().toIso8601String(),
        };
        
        _backend.saveToCollection('app_settings', _config).then((_) {
          logger.i('✅ ZainCash default config تم تحفيظه في الداتا بيز');
        }).catchError((e) {
          logger.w('⚠️ فشل حفظ config: $e');
        });
        _isConfigLoaded = true;
      }
    } catch (e) {
      logger.e('❌ فشل تحميل: $e');
      _config = {
          'baseUrl': 'https://test.zaincash.iq',
          'merchantId': '5ffacf6612b5777c6d44266f',
          'msisdn': '9647835077893'
        };
      _isConfigLoaded = true; 
    }
  }

  Future<Map<String, dynamic>> initiateTopUp({
    required String userId,
    required double amount,
    String? description,
  }) async {
    if (userId.isEmpty) {
      logger.e("❌ خطأ: userId مطلوب");
      return {'success': false, 'message': 'userId مطلوب'};
    }

    if (!_isConfigLoaded) await _loadConfig();
    if (!_isConfigLoaded) {
      return {'success': false, 'message': 'فشل تحميل الإعدادات'};
    }

    try {
      if (amount < 5000) {
        return {'success': false, 'message': 'الحد الأدنى للشحن: 5000 د.ع'};
      }

      isLoading.value = true;
      final orderId = 'TOPUP_${userId}_${DateTime.now().millisecondsSinceEpoch}';

      logger.i('💡 إنشاء معاملة شحن: $amount د.ع');

      final transactionId = 'ZC_${DateTime.now().millisecondsSinceEpoch}';
      final transactionData = {
        'id': transactionId,
        'userId': userId,
        'type': 'topup',
        'amount': amount,
        'orderId': orderId,
        'status': 'pending',
        'description': description ?? 'شحن رصيد عبر زين كاش',
        'createdAt': DateTime.now().toIso8601String(),
        'metadata': {'merchantId': merchantId},
      };
      
      await _backend.saveToCollection('zaincash_transactions', transactionData);

      final response = await _callVPSFunction(
        amount: amount,
        orderId: orderId,
        serviceType: 'شحن رصيد',
        redirectUrl: 'basrataksi://zaincash/callback',
        userId: userId,
      );

      if (response['success'] == true) {
        final transactionId = response['transactionId'];
        final paymentUrl = response['paymentUrl'];

        await _backend.updateDocument('zaincash_transactions', transactionId, {
          'transactionId': transactionId,
          'paymentUrl': paymentUrl,
        });

        logger.i('✅ تم إنشاء المعاملة بنجاح: $transactionId');

        return {
          'success': true,
          'transactionId': transactionId,
          'paymentUrl': paymentUrl,
          'message': 'تم إنشاء المعاملة بنجاح',
        };
      } else {
        await _backend.updateDocument('zaincash_transactions', transactionId, {
          'status': 'failed',
          'failureReason': response['message'],
        });
        return response;
      }
    } catch (e) {
      logger.e('❌ خطأ في إنشاء المعاملة: $e');
      return {'success': false, 'message': 'فشل: $e'};
    } finally {
      isLoading.value = false;
    }
  }

  Future<Map<String, dynamic>> _callVPSFunction({
    required double amount,
    required String orderId,
    required String serviceType,
    required String redirectUrl,
    String? userId,
  }) async {
    try {
      final response = await http.post(
        Uri.parse('${BackendConfig.backendUrl}/api/zaincash/create'),
        headers: {
          'Content-Type': 'application/json',
          'x-api-key': BackendConfig.apiSecret.toString().trim(),
        },
        body: jsonEncode({
          'amount': amount,
          'orderId': orderId,
          'serviceType': serviceType,
          'redirectUrl': redirectUrl,
          if (userId != null) 'userId': userId,
        }),
      ).timeout(const Duration(seconds: 30));

      if (response.statusCode >= 200 && response.statusCode < 300) {
        final data = jsonDecode(response.body);
        logger.i('✅ ZainCash transaction created');
        return Map<String, dynamic>.from(data);
      } else {
        final errorBody = response.body;
        logger.e('❌ ${response.statusCode}: $errorBody');
        
        try {
          final errorData = jsonDecode(errorBody);
          return {
            'success': false, 
            'message': errorData['message'] ?? 'فشل العملية',
            'details': errorData['details']
          };
        } catch (_) {
          return {'success': false, 'message': 'خطأ في الخادم: ${response.statusCode}'};
        }
      }
    } catch (e) {
      logger.e('❌ Network error: $e');
      return {'success': false, 'message': 'خطأ في الاتصال: ${e.toString()}'};
    }
  }

  Future<Map<String, dynamic>> initiateWithdrawal({
    required String userId,
    required double amount,
    required String phoneNumber,
    String? description,
  }) async {
    try {
      if (amount < 1000) {
        return {'success': false, 'message': 'الحد الأدنى للسحب: 1000 د.ع'};
      }

      isLoading.value = true;
      final orderId = 'WITHDRAW_${userId}_${DateTime.now().millisecondsSinceEpoch}';

      final withdrawalId = 'WD_${DateTime.now().millisecondsSinceEpoch}';
      final withdrawalData = {
        'id': withdrawalId,
        'userId': userId,
        'amount': amount,
        'phoneNumber': phoneNumber,
        'orderId': orderId,
        'status': 'pending_admin_approval',
        'description': description ?? 'سحب أرباح عبر زين كاش',
        'createdAt': DateTime.now().toIso8601String(),
        'metadata': {'merchantId': merchantId},
      };
      
      await _backend.saveToCollection('zaincash_withdrawals', withdrawalData);
      await _notifyAdminForWithdrawal(withdrawalId, userId, amount, phoneNumber);

      return {
        'success': true,
        'withdrawalId': withdrawalId,
        'message': 'تم إرسال طلب السحب. سيتم المعالجة خلال 24 ساعة.',
      };
    } catch (e) {
      logger.e('❌ خطأ في إنشاء طلب السحب: $e');
      return {'success': false, 'message': 'فشل: $e'};
    } finally {
      isLoading.value = false;
    }
  }

  Future<Map<String, dynamic>> verifyPayment(String transactionId) async {
    try {
      final data = await _backend.getDocument('zaincash_transactions', transactionId);

      if (data == null) {
        return {'success': false, 'message': 'المعاملة غير موجودة'};
      }

      return {
        'success': true,
        'status': data['status'],
        'amount': data['amount'],
        'orderId': data['orderId'],
      };
    } catch (e) {
      logger.e('❌ خطأ في التحقق: $e');
      return {'success': false, 'message': 'فشل التحقق: $e'};
    }
  }

  Future<void> openPaymentPage(BuildContext context, String paymentUrl) async {
    await Get.to(
      () => _ZainCashWebView(paymentUrl: paymentUrl),
      fullscreenDialog: true,
    );
  }

  Future<Map<String, dynamic>> handleCallback(String token) async {
    try {
      final decodedToken = _decodeJWT(token);
      final status = decodedToken['status'];
      final orderId = decodedToken['orderid'];
      final transactionId = decodedToken['id'];

      logger.i('✅ رد من زين كاش: $status - $orderId');

      final docs = await _backend.queryCollection(
        'zaincash_transactions',
        filters: {'orderId': orderId},
        limit: 1,
      );

      if (docs.isNotEmpty) {
        final doc = docs.first;
        final docId = doc['id'] ?? doc['_id'];
        await _backend.updateDocument('zaincash_transactions', docId, {
          'status': status,
          'completedAt': DateTime.now().toIso8601String(),
        });

        if (status == 'success' || status == 'completed') {
          await _creditUserBalance(
            userId: doc['userId'],
            amount: (doc['amount'] as num).toDouble(),
            transactionId: transactionId,
          );
        }
      }

      return {
        'success': status == 'success' || status == 'completed',
        'status': status,
        'orderId': orderId,
        'transactionId': transactionId,
      };
    } catch (e) {
      logger.e('❌ خطأ في معالجة الرد: $e');
      return {'success': false, 'message': 'فشل: $e'};
    }
  }

  Future<void> _creditUserBalance({
    required String userId,
    required double amount,
    required String transactionId,
  }) async {
    try {
      final user = await _backend.getUser(userId);
      if (user == null) throw 'المستخدم غير موجود';

      final currentBalance = (user['balance'] ?? 0.0).toDouble();
      final newBalance = currentBalance + amount;

      await _backend.updateUser(userId, {
        'balance': newBalance,
        'lastUpdated': DateTime.now().toIso8601String(),
      });

      final txnId = 'TXN_${DateTime.now().millisecondsSinceEpoch}';
      await _backend.saveToCollection('transactions', {
        'id': txnId,
        'userId': userId,
        'amount': amount,
        'type': 'credit',
        'status': 'completed',
        'description': 'شحن رصيد عبر زين كاش',
        'createdAt': DateTime.now().toIso8601String(),
        'metadata': {
          'zaincashTransactionId': transactionId,
          'paymentMethod': 'zaincash',
        },
      });

      logger.i('✅ تم إضافة $amount د.ع لحساب $userId');
    } catch (e) {
      logger.e('❌ خطأ في إضافة الرصيد: $e');
      rethrow;
    }
  }

  Future<void> _notifyAdminForWithdrawal(
    String withdrawalId,
    String userId,
    double amount,
    String phoneNumber,
  ) async {
    try {
      final notifId = 'NOTIF_${DateTime.now().millisecondsSinceEpoch}';
      await _backend.saveToCollection('admin_notifications', {
        'id': notifId,
        'type': 'withdrawal_request',
        'withdrawalId': withdrawalId,
        'userId': userId,
        'amount': amount,
        'phoneNumber': phoneNumber,
        'status': 'pending',
        'createdAt': DateTime.now().toIso8601String(),
      });
    } catch (e) {
      logger.w('⚠️ فشل إرسال notification: $e');
    }
  }

  Map<String, dynamic> _decodeJWT(String token) {
    try {
      final parts = token.split('.');
      if (parts.length != 3) throw 'JWT غير صالح';
      final payload = parts[1];
      final normalized = base64Url.normalize(payload);
      final decoded = utf8.decode(base64Url.decode(normalized));
      return json.decode(decoded);
    } catch (e) {
      logger.e('❌ خطأ في فك تشفير JWT: $e');
      return {};
    }
  }
}

class _ZainCashWebView extends StatefulWidget {
  final String paymentUrl;
  const _ZainCashWebView({required this.paymentUrl});

  @override
  State<_ZainCashWebView> createState() => _ZainCashWebViewState();
}

class _ZainCashWebViewState extends State<_ZainCashWebView> {
  late final WebViewController _controller;
  final RxBool isLoading = true.obs;

  @override
  void initState() {
    super.initState();
    _controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setNavigationDelegate(
        NavigationDelegate(
          onPageStarted: (url) {
            isLoading.value = true;
            _checkCallback(url);
          },
          onPageFinished: (url) => isLoading.value = false,
        ),
      )
      ..loadRequest(Uri.parse(widget.paymentUrl));
  }

  void _checkCallback(String url) {
    if (url.contains('basrataksi://zaincash/callback')) {
      final uri = Uri.parse(url);
      final token = uri.queryParameters['token'];

      if (token != null) {
        ZainCashService.to.handleCallback(token).then((result) {
          Get.back(result: result);

          if (result['success'] == true) {
            Get.snackbar(
              '✅ نجح الدفع',
              'تم شحن رصيدك بنجاح',
              backgroundColor: Colors.green,
              colorText: Colors.white,
            );
          } else {
            Get.snackbar(
              '❌ فشل الدفع',
              'لم يتم إتمام العملية',
              backgroundColor: Colors.red,
              colorText: Colors.white,
            );
          }
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('زين كاش'),
        backgroundColor: Colors.blue,
        foregroundColor: Colors.white,
      ),
      body: Stack(
        children: [
          WebViewWidget(controller: _controller),
          Obx(() => isLoading.value
              ? const Center(child: CircularProgressIndicator())
              : const SizedBox()),
        ],
      ),
    );
  }
}

