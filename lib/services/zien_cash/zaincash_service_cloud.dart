import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:basra_taksi/controllers/auth_controller.dart';
import 'package:basra_taksi/main.dart';
import 'package:basra_taksi/services/auth/session_auth.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:http/http.dart' as http;
import '../../config/backend_config.dart';
import '../backend_service.dart';


/// ZainCash top-up client.
///
/// Provider secrets (merchantId / msisdn / secretKey) live on the server only. The client
/// never decides the amount or credits the wallet: it calls `/create`, opens the payment page,
/// then asks the server to `/verify-and-credit` the transaction (server-verified, credited once).
class ZainCashService extends GetxService {
  static ZainCashService get to => Get.find();

  static const _terminalStatuses = {'failed', 'rejected', 'cancelled', 'canceled', 'expired'};
  static const _verifyAttempts = 3;
  static const _verifyDelay = Duration(seconds: 2);

  final BackendService _backend = BackendService();
  final RxBool isLoading = false.obs;

  /// Provider transaction id of the top-up currently in the payment page (fallback for the callback).
  String? _pendingTxId;

  Future<Map<String, dynamic>> initiateTopUp({
    required String userId,
    required double amount,
    String? description,
  }) async {
    if (userId.isEmpty) {
      logger.e("❌ خطأ: userId مطلوب");
      return {'success': false, 'message': 'userId مطلوب'};
    }

    try {
      if (amount < 5000) {
        return {'success': false, 'message': 'الحد الأدنى للشحن: 5000 د.ع'};
      }

      isLoading.value = true;
      final orderId = 'TOPUP_${userId}_${DateTime.now().millisecondsSinceEpoch}';

      logger.i('💡 إنشاء معاملة شحن: $amount د.ع');

      final localDocId = 'ZC_${DateTime.now().millisecondsSinceEpoch}';
      await _backend.saveToCollection('zaincash_transactions', {
        'id': localDocId,
        'userId': userId,
        'type': 'topup',
        'amount': amount,
        'orderId': orderId,
        'status': 'pending',
        'description': description ?? 'شحن رصيد عبر زين كاش',
        'createdAt': DateTime.now().toIso8601String(),
      });

      final response = await _post('create', {
        'amount': amount,
        'orderId': orderId,
        'serviceType': 'شحن رصيد',
        'redirectUrl': 'basrataksi://zaincash/callback',
        'userId': userId,
      });

      if (response['success'] == true) {
        final transactionId = response['transactionId'];
        final paymentUrl = response['paymentUrl'];
        _pendingTxId = transactionId?.toString();

        await _backend.updateDocument('zaincash_transactions', localDocId, {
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
        await _backend.updateDocument('zaincash_transactions', localDocId, {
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

  /// POST to `/api/zaincash/<path>` with the session headers (Bearer JWT + x-api-key).
  Future<Map<String, dynamic>> _post(String path, Map<String, dynamic> body) async {
    try {
      final response = await http.post(
        Uri.parse('${BackendConfig.backendUrl}/api/zaincash/$path'),
        headers: await SessionAuth.headers(),
        body: jsonEncode(body),
      ).timeout(const Duration(seconds: 30));

      if (response.statusCode >= 200 && response.statusCode < 300) {
        return Map<String, dynamic>.from(jsonDecode(response.body));
      }

      logger.e('❌ zaincash/$path ${response.statusCode}: ${response.body}');
      try {
        final errorData = jsonDecode(response.body);
        return {
          'success': false,
          'message': (errorData['details'] == 'ZainCash request failed' &&
                  (errorData['providerStatus'] is! num || (errorData['providerStatus'] as num) >= 500))
              ? 'خدمة زين كاش غير متاحة حالياً، حاول بعد قليل'
              : (errorData['message'] ?? 'فشل العملية'),
          'code': errorData['code'],
          'details': errorData['details'],
        };
      } catch (_) {
        return {'success': false, 'message': 'خطأ في الخادم: ${response.statusCode}'};
      }
    } catch (e) {
      logger.e('❌ Network error: $e');
      return {'success': false, 'message': 'خطأ في الاتصال: ${e.toString()}'};
    }
  }

  /// Asks the server to verify the transaction with ZainCash and credit the wallet (idempotent).
  /// Retries a few times while the provider still reports it as not paid yet.
  Future<Map<String, dynamic>> _verifyAndCredit(String txId) async {
    Map<String, dynamic> out = {'success': false, 'message': 'تعذر التحقق من الدفع'};
    for (var attempt = 1; attempt <= _verifyAttempts; attempt++) {
      out = await _post('verify-and-credit', {'transactionId': txId});
      if (out['credited'] == true) return out;
      final providerDown = out['code'] == 'PROVIDER_UNAVAILABLE';
      if (out['success'] != true && !providerDown) return out;
      final status = '${out['status'] ?? ''}'.toLowerCase();
      if (_terminalStatuses.contains(status)) return out;
      if (attempt < _verifyAttempts) await Future.delayed(_verifyDelay);
    }
    return out;
  }

  /// Refreshes the cached balance/user from the server-confirmed result (never computed locally).
  void _syncUserAfterCredit(Map<String, dynamic> out) {
    try {
      if (!Get.isRegistered<AuthController>()) return;
      final auth = Get.find<AuthController>();
      final balance = out['balance'];
      if (balance is num) {
        auth.updateBalanceLocally(balance.toDouble());
        return;
      }
      final uid = auth.currentUser.value?.id;
      if (uid != null) unawaited(auth.loadUserData(uid));
    } catch (e) {
      logger.w('⚠️ فشل تحديث بيانات المستخدم بعد الشحن: $e');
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

  /// Server-side status check for a provider transaction id (also credits it once if paid).
  Future<Map<String, dynamic>> verifyPayment(String transactionId) async {
    final out = await _post('verify-and-credit', {'transactionId': transactionId});
    if (out['success'] != true) {
      return {'success': false, 'message': out['message'] ?? 'فشل التحقق'};
    }
    if (out['credited'] == true) _syncUserAfterCredit(out);
    return {
      'success': true,
      'status': out['credited'] == true ? 'completed' : out['status'],
      'amount': out['amount'],
    };
  }

  Future<void> openPaymentPage(BuildContext context, String paymentUrl) async {
    await Get.to(
      () => _ZainCashWebView(paymentUrl: paymentUrl),
      fullscreenDialog: true,
    );
  }

  /// Called with the redirect token. The token is only a hint for the transaction id: whether
  /// the payment is real and how much to credit is decided by the server, never by this client.
  Future<Map<String, dynamic>> handleCallback(String token) async {
    try {
      final decoded = _decodeJWT(token);
      final orderId = decoded['orderid']?.toString();
      final txId = decoded['id']?.toString() ?? _pendingTxId;

      if (txId == null || txId.isEmpty) {
        return {'success': false, 'message': 'معاملة غير معروفة'};
      }

      final out = await _verifyAndCredit(txId);
      final answered = out['success'] == true;
      final credited = answered && out['credited'] == true;
      final status = credited ? 'completed' : (answered ? '${out['status'] ?? 'pending'}' : 'unverified');

      logger.i('✅ نتيجة التحقق من زين كاش: $status - $orderId');

      if (answered && orderId != null) {
        await _recordStatus(orderId, status);
      }

      if (credited) {
        _pendingTxId = null;
        _syncUserAfterCredit(out);
      }

      return {
        'success': credited,
        'status': status,
        'orderId': orderId,
        'transactionId': txId,
        if (!credited && out['message'] != null) 'message': out['message'],
      };
    } catch (e) {
      logger.e('❌ خطأ في معالجة الرد: $e');
      return {'success': false, 'message': 'فشل: $e'};
    }
  }

  /// Best-effort status mirror on the client-written history doc (informational only, never trusted).
  Future<void> _recordStatus(String orderId, String status) async {
    try {
      final docs = await _backend.queryCollection(
        'zaincash_transactions',
        filters: {'orderId': orderId},
        limit: 1,
      );
      if (docs.isEmpty) return;
      final docId = docs.first['id'] ?? docs.first['_id'];
      await _backend.updateDocument('zaincash_transactions', docId, {
        'status': status,
        'completedAt': DateTime.now().toIso8601String(),
      });
    } catch (e) {
      logger.w('⚠️ فشل تحديث حالة المعاملة: $e');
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

  /// Unverified payload decode — used only to read the transaction id / order id hint.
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
      ),
      body: SafeArea(
        top: false,
        child: Stack(
          children: [
            WebViewWidget(controller: _controller),
            Obx(() => isLoading.value
                ? const Center(child: CircularProgressIndicator())
                : const SizedBox()),
          ],
        ),
      ),
    );
  }
}
