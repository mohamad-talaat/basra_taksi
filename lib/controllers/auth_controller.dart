import 'dart:async';

import 'package:basra_taksi/main.dart';
import 'package:basra_taksi/services/backend_service.dart';
import 'package:basra_taksi/services/auth/account_deletion_service.dart';
import 'package:basra_taksi/services/auth/auth_navigation_service.dart';
import 'package:basra_taksi/services/auth/auth_storage_helper.dart';
import 'package:basra_taksi/services/auth/deletion_messages.dart';
import 'package:basra_taksi/services/auth/secure_session_service.dart';
import 'package:basra_taksi/services/auth/session_auth.dart';
import 'package:basra_taksi/services/socket_location_service.dart';
import 'package:basra_taksi/utils/safe_log.dart';
import 'package:basra_taksi/utils/ui/unified_toast.dart';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:device_info_plus/device_info_plus.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:firebase_auth/firebase_auth.dart';
import '../services/backend_adapter.dart';
import 'package:get_storage/get_storage.dart';
import 'package:sign_in_with_apple/sign_in_with_apple.dart';
import 'package:basra_taksi/models/user_model.dart';
import 'package:basra_taksi/routes/app_routes.dart';
import 'package:basra_taksi/views/common/account_suspended_view.dart';
import 'package:basra_taksi/services/image_service.dart';
import 'package:basra_taksi/utils/ui/iraqi_currency_helper.dart';
import 'package:google_sign_in/google_sign_in.dart';
class AuthController extends GetxController {
  static AuthController get to => Get.find();

  final FirebaseAuth _auth = FirebaseAuth.instance;
  final BackendService _backend = BackendService();


  final Completer<void> _initCompleter = Completer<void>();
  Future<void> get initializationComplete => _initCompleter.future;

  
  final GoogleSignIn _googleSignIn = GoogleSignIn(
    scopes: ['email', 'profile'],
  );

  final Rx<User?> _firebaseUser = Rx<User?>(null);
  final Rx<UserModel?> currentUser = Rx<UserModel?>(null);
  final RxBool isLoggedIn = false.obs;
  final RxBool isLoading = false.obs;

  bool _isInitialized = false;
  bool _authStreamReady = false;

  final RxString phoneNumber = ''.obs;
  final RxString verificationId = ''.obs;
  final Rx<UserType?> selectedUserType = Rx<UserType?>(null);

  final TextEditingController phoneController = TextEditingController();
  final TextEditingController otpController = TextEditingController();
  final TextEditingController nameController = TextEditingController();
  final TextEditingController emailController = TextEditingController();

  final RxDouble currentBalance = 0.0.obs;
  StreamSubscription<DocumentSnapshot>? _balanceSubscription;


  void updateBalanceLocally(double newBalance) {
    if (currentUser.value != null) {
      currentUser.value = currentUser.value!.copyWith(balance: newBalance);
      currentBalance.value = newBalance; 
      GetStorage().write('user_balance', newBalance);
    }
  }

  @override
  void onInit() {
    super.onInit();
    _initializeController(); 

    FirebaseMessaging.instance.onTokenRefresh.listen((newToken) {
      saveFCMToken();
    });
  }

  Future<void> _createNewUser(
      User firebaseUser, Map<String, dynamic> userInfo) async {
    final now = DateTime.now();

    final userData = {
      'uid': firebaseUser.uid,
      'name': userInfo['name']?.toString().trim() ?? 'مستخدم جديد',
      'phone': firebaseUser.phoneNumber ?? '',
      'email': userInfo['email']?.toString().trim() ?? firebaseUser.email ?? '',
      'profileImage': userInfo['profileImage'],
      'userType': selectedUserType.value!.name,
      'balance': 0,
      'createdAt': now,
      'updatedAt': now,
      'isActive': true,
      'isApproved': false,
      'isBanned': false,
      'isBlocked': false,
      'isSuspended': false,
      'isVerified': false,
      'isOnline': false,
      'isAvailable': true,
    };

    if (selectedUserType.value == UserType.driver) {
      userData.addAll({
        'isProfileComplete': false,
        'isEditing': false,
        'isVehicleOwned': false,
        'status': 'pending',
      });
    }

    try {
      final saved = await _backend.saveUser(userData);

      if (!saved) {
        throw Exception('فشل في حفظ البيانات على السيرفر');
      }

      currentUser.value = UserModel.fromMap(userData);
      

      Future.delayed(const Duration(milliseconds: 500), () {
        if (Get.context != null) UnifiedToast.success('تم إنشاء حسابك بنجاح');
      });
    } catch (e) {
      

      Future.delayed(const Duration(milliseconds: 300), () {
        if (Get.context != null) {
          UnifiedToast.error('تعذر الاتصال بالسيرفر');
        }
      });

      throw Exception('فشل في حفظ البيانات: $e');
    }
  }

  Future<void> _handleSuccessfulLogin(
      User firebaseUser, Map<String, dynamic> userInfo) async {
    try {
      final lookup = await _backend.lookupUser(firebaseUser.uid);
      if (lookup.status == UserLookupStatus.unavailable) {
        // Server unreachable / rejected the call: NEVER fall through to _createNewUser, it would
        // POST blank defaults over a real profile (name/phone/isProfileComplete wipe).
        throw Exception('user lookup unavailable');
      }
      final userData = lookup.data; // null only on a definitive 404 (account really is new)

      if (userData != null) {
        currentUser.value = UserModel.fromMap(userData);

        if (selectedUserType.value != null &&
            currentUser.value!.userType != selectedUserType.value) {
          // A draft (never pressed "Save") may still pick the other role; a saved/approved one may not.
          final switched = await _switchDraftRole(firebaseUser.uid, selectedUserType.value!);
          if (!switched) {
            final existingType =
                currentUser.value!.userType == UserType.rider ? 'راكب' : 'سائق';
            await signOut();
            Future.delayed(const Duration(milliseconds: 500), () {
              if (Get.context != null)
                UnifiedToast.error('هذا البريد مسجل مسبقاً كـ $existingType');
            });
            return;
          }
        }

        Future.delayed(const Duration(milliseconds: 500), () {
          if (Get.context != null)
            UnifiedToast.success('مرحباً بعودتك ${currentUser.value!.name}');
        });
      } else {
        await _createNewUser(firebaseUser, userInfo);
        if (currentUser.value == null)
          throw Exception('فشل في إنشاء حساب المستخدم');
      }

      if (currentUser.value == null) throw Exception('currentUser is still null');

      isLoggedIn.value = true;
      navigateToHome(); // the session is valid: nothing else may delay the home screen
      unawaited(_hydrateSession(firebaseUser));
    } catch (e) {
      isLoading.value = false;
      Future.delayed(const Duration(milliseconds: 500), () {
        if (Get.context != null) UnifiedToast.error('فشل الاتصال بالسيرفر');
      });
    } finally {
      isLoading.value = false;
    }
  }

  /// Mirrors the backend rule (routes/user_routes.js `isRoleLocked`): the role is pinned only after
  /// the user pressed "Save" (rider: phone saved, driver: profile submitted) or an admin approved them.
  bool _isRoleLocked(UserModel u) =>
      u.isApproved ||
      u.isProfileComplete ||
      (u.userType == UserType.rider && u.phone.trim().isNotEmpty);

  Future<bool> _switchDraftRole(String uid, UserType target) async {
    final existing = currentUser.value;
    if (existing == null || _isRoleLocked(existing)) return false;
    try {
      final saved = await _backend.saveUser({
        'uid': uid,
        'userType': target.name,
        if (target == UserType.driver) ...{
          'status': 'pending',
          'isEditing': false,
          'isVehicleOwned': false,
        },
      });
      if (!saved) return false;
      final lookup = await _backend.lookupUser(uid);
      final data = lookup.data;
      if (lookup.status != UserLookupStatus.found || data == null) return false;
      final refreshed = UserModel.fromMap(data);
      if (refreshed.userType != target) return false; // the server kept the old role
      currentUser.value = refreshed;
      return true;
    } catch (e) {
      logger.w('draft role switch failed: $e');
      return false;
    }
  }

  /// First-time profile step abandoned before "Save": drop the temporary session so the user can
  /// pick a role and account again.
  Future<void> cancelOnboarding() => signOut();

  /// Secondary session work, run in PARALLEL after navigation. Each task is isolated, so one
  /// failure never delays or breaks the others.
  Future<void> _hydrateSession(User firebaseUser) async {
    final tasks = <Future<void>>[
      _saveLoginState(),
      _performJwtHandshake(firebaseUser),
      saveFCMToken(),
      Future<void>.sync(() => SocketLocationService.to.joinUserRoom(firebaseUser.uid)),
    ];
    await Future.wait(tasks.map((task) => task.catchError((Object e) {
          logger.w('Session hydration task failed (non-critical): $e');
        })));
  }
  Future<void> _performJwtHandshake(User firebaseUser) async {
    try {
      final fcmToken = await FirebaseMessaging.instance.getToken();
      final saved =
          await SessionAuth.establish(firebaseUser, fcmToken: fcmToken);
      if (saved) logger.i('✅ Node.js JWT saved securely');
    } catch (e) {
      logger.w('⚠️ JWT handshake failed (non-critical): $e');
    }
  }

  Future<void> loadUserData(String uid) async {
    
    final connectivity = await Connectivity().checkConnectivity();
    final hasInternet = connectivity.any((r) => r != ConnectivityResult.none);
    if (!hasInternet) {
      final cached = _loadCachedUserData(uid);
      if (cached != null) {
        currentUser.value = UserModel.fromMap(cached);
        currentBalance.value = currentUser.value?.balance ?? 0.0;
        
        Future.delayed(const Duration(milliseconds: 1500), () {
          if (Get.context != null) {
            UnifiedToast.warning('لا يوجد اتصال بالإنترنت • تم الدخول ببيانات محفوظة');
          }
        });
      }
      return;
    }

    final lookup = await _backend.lookupUser(uid);
    if (lookup.status == UserLookupStatus.found) {
      final data = lookup.data!;
      currentUser.value = UserModel.fromMap(data);
      currentBalance.value = currentUser.value?.balance ?? 0.0;
      _cacheUserData(data);
      return;
    }
    if (lookup.status == UserLookupStatus.notFound) {
      currentUser.value = null;
      currentBalance.value = 0.0;
      return;
    }
    // Transient failure: keep whatever profile we already have (memory, then cache).
    final cached = _loadCachedUserData(uid);
    if (cached != null) {
      currentUser.value = UserModel.fromMap(cached);
      currentBalance.value = currentUser.value?.balance ?? 0.0;
    }
  }

  void _cacheUserData(Map<String, dynamic> data) => AuthStorageHelper.cacheUserData(data);

  Map<String, dynamic>? _loadCachedUserData(String uid) =>
      AuthStorageHelper.loadCachedUserData(uid);

  Future<void> saveFCMToken() async {
    try {
      final userId = _auth.currentUser?.uid;
      if (userId == null) return;

      final fcmToken = await FirebaseMessaging.instance.getToken();
      if (fcmToken == null) return;

      
      await SecureSessionService.saveFcmToken(fcmToken);

      
      final jwt = await SessionAuth.validJwt();
      bool synced = false;
      if (jwt != null) {
        synced = await _backend.updateFcmToken(fcmToken);
      }
      if (!synced) {
        
        await _backend.updateUser(userId, {
          'fcmToken': fcmToken,
          'lastTokenUpdate': DateTime.now().toIso8601String(),
        });
      }
    } catch (e) {
      logger.w('⚠️ saveFCMToken: $e');
    }
  }

  void _initializeBalanceListener() {
    final userId = _auth.currentUser?.uid;
    if (userId == null) return;

    
    if (Get.isRegistered<SocketLocationService>()) {
      final socket = SocketLocationService.to;

      socket.onBalanceUpdate((data) {
        final newBalance = (data['balance'] ?? 0).toDouble();
        
        updateBalanceLocally(newBalance);
      });

      
    } else {
      
    }
  }

  Future<String> getDeviceId() async {
    final deviceInfo = DeviceInfoPlugin();

    if (GetPlatform.isAndroid) {
      final info = await deviceInfo.androidInfo;
      return info.id;
    }

    if (GetPlatform.isIOS) {
      final info = await deviceInfo.iosInfo;
      return info.identifierForVendor ?? "unknown-ios";
    }

    return "unknown-device";
  }

  Future<UserModel?> getUserById(String userId) async {
    try {
      final userData = await _backend.getUser(userId);
      if (userData != null) {
        return UserModel.fromMap(userData);
      }
      return null;
    } catch (e) {
      
      return null;
    }
  }

  void initializeRiderBalanceListener() {
    _initializeBalanceListener();
  }

  void initializeDriverBalanceListener() {
    _initializeBalanceListener();
  }

Future<void> _initializeController() async {
    if (_isInitialized) return;

    try {
      // ── Fresh-install guard ──────────────────────────────────────────────
      // SharedPreferences يتمسح مع التطبيق دايماً، GetStorage أحياناً لأ.
      // لو 'app_installed' مش موجود في SharedPreferences → fresh install
      // → نمسح GetStorage كله + نعمل sign-out من Firebase.
      final prefs = await SharedPreferences.getInstance();
      final alreadyInstalled = prefs.getBool('app_installed') ?? false;
      if (!alreadyInstalled) {
        await prefs.setBool('app_installed', true);
        final box = GetStorage();
        await box.erase();
        try { await _auth.signOut(); } catch (e) { logSwallowed('auth.logout.signOut', e); }
        try { await SecureSessionService.clearAll(); } catch (e) { logSwallowed('auth.logout.clearSession', e); }
      }
      // ────────────────────────────────────────────────────────────────────

      final box = GetStorage();
      final wasLoggedIn = box.read<bool>('is_logged_in') ?? false;
      final cachedId    = box.read<String>('user_id') ?? '';

      if (wasLoggedIn && cachedId.isNotEmpty) {
        final cached = _loadCachedUserData(cachedId);
        if (cached != null) {
          currentUser.value = UserModel.fromMap(cached);
          currentBalance.value = currentUser.value?.balance ?? 0.0;
          isLoggedIn.value = true;
          selectedUserType.value = UserType.values.firstWhere(
            (e) => e.name == box.read<String>('user_type'),
            orElse: () => UserType.rider,
          );
        }
      }

      
      _isInitialized = true;
      if (!_initCompleter.isCompleted) _initCompleter.complete();

      
      _auth.authStateChanges()
          .first
          .timeout(const Duration(seconds: 4), onTimeout: () => null)
          .then((firebaseUser) async {
            if (firebaseUser != null) {
              _firebaseUser.value = firebaseUser;
              
              await loadUserData(firebaseUser.uid);
              if (currentUser.value != null) {
                isLoggedIn.value = true;
                unawaited(_saveLoginState());
                // Sessions created by older builds have no JWT yet: mint it silently.
                unawaited(SessionAuth.ensureSession());
                unawaited(saveFCMToken().catchError((_) {  logger.e("Error:");}));
                
                Future.delayed(const Duration(seconds: 2), _precacheUserImages);
                if (currentUser.value!.userType == UserType.rider) {
                  initializeRiderBalanceListener();
                } else {
                  initializeDriverBalanceListener();
                }
              }
            } else if (!wasLoggedIn) {
              
              currentUser.value = null;
              isLoggedIn.value  = false;
            }
          }).catchError((_) {  false;});

      
      _firebaseUser.bindStream(_auth.authStateChanges());
      
      
      
      Future.delayed(const Duration(seconds: 5), () {
        _authStreamReady = true;
        ever(_firebaseUser, _handleAuthStateChange);
      });

    } catch (e) {
      try {
        _firebaseUser.bindStream(_auth.authStateChanges());
        Future.delayed(const Duration(seconds: 5), () {
          _authStreamReady = true;
          ever(_firebaseUser, _handleAuthStateChange);
        });
      } catch (e) { logSwallowed('auth.init.authStream', e); }  
      _isInitialized = true;
      if (!_initCompleter.isCompleted) _initCompleter.complete();
    }
  }
  


  void _handleAuthStateChange(User? user) async {
    if (!_isInitialized || !_authStreamReady) return;

    if (user == null) {
      
      
      if (currentUser.value != null) {
        final connectivity = await Connectivity().checkConnectivity();
        final hasInternet = connectivity.any((r) => r != ConnectivityResult.none);
        if (!hasInternet) {
          UnifiedToast.warning('انقطع الاتصال بالإنترنت');
          return; 
        }
      }
      currentUser.value = null;
      isLoggedIn.value = false;
      await _clearSavedLoginState();
      await SecureSessionService.clearAll();
      return;
    }

    try {
      await loadUserData(user.uid);

      if (currentUser.value == null) {
        
        return;
      }
    } catch (e) {
      
      return;
    }

    isLoggedIn.value = true;

    
    saveFCMToken().catchError((e) {
      
      return Future<void>.value(); 
    });

    _saveLoginState().catchError((e) {
      
      return Future<void>.value(); 
    });

    
    // The account exists server-side at this point, so a silent JWT renewal is safe.
    unawaited(SessionAuth.ensureSession());

    final userType = currentUser.value?.userType;
    if (userType == UserType.rider) {
      initializeRiderBalanceListener();
    } else if (userType == UserType.driver) {
      initializeDriverBalanceListener();
    }
  }

  Future<void> loadLoginState() async {
    try {
      final box = GetStorage();
      final isLoggedInSaved = box.read('is_logged_in') ?? false;

      if (isLoggedInSaved) {
        final String? userId = box.read('user_id');
        final String? userType = box.read('user_type');

        if (userId != null && userType != null) {
          

          
          await loadUserData(userId);

          if (currentUser.value != null) {
            isLoggedIn.value = true;
            selectedUserType.value = UserType.values.firstWhere(
              (e) => e.name == userType || e.toString() == userType,
              orElse: () => UserType.rider,
            );
          } else {
            
            final connectivity = await Connectivity().checkConnectivity();
            final hasInternet = connectivity.any((r) => r != ConnectivityResult.none);
            if (!hasInternet) {
              
              isLoggedIn.value = true;
              selectedUserType.value = UserType.values.firstWhere(
                (e) => e.name == userType || e.toString() == userType,
                orElse: () => UserType.rider,
              );
            } else {
              await _clearSavedLoginState();
            }
          }
        } else {
          
          await _clearSavedLoginState();
        }
      } else {
        
      }
    } catch (e) {
      
      await _clearSavedLoginState();
    }
  }

  
  
  

  
  
  
  

  
  
  
  
  
  Future<void> _saveLoginState() => AuthStorageHelper.saveLoginState(currentUser.value);

  Future<void> _clearSavedLoginState() => AuthStorageHelper.clearLoginState();

  void navigateToHome() {
    final user = currentUser.value;
    if (user != null) AuthNavigationService.navigateHome(user);
  }

  Future<bool> selectUserTypeForSocialLogin(UserType type) async {
    
    selectedUserType.value = type;
    return true;
  }

  void selectUserType() {
    UnifiedToast.info('تسجيل الدخول بالهاتف سيكون متاحاً قريباً');
  }

  
  Future<void> signInWithGoogle() async {
    if (selectedUserType.value == null) {
      Get.snackbar(
        'خطأ',
        'يرجى اختيار نوع المستخدم أولاً',
        snackPosition: SnackPosition.BOTTOM,
        backgroundColor: Colors.red,
        colorText: Colors.white,
      );
      return;
    }

    try {
      isLoading.value = true;

      
      await _googleSignIn.signOut();

      
      final GoogleSignInAccount? googleUser = await _googleSignIn.signIn();

      if (googleUser == null) {
        
        isLoading.value = false;
        return;
      }

      
      final GoogleSignInAuthentication googleAuth =
          await googleUser.authentication;

      
      if (googleAuth.idToken == null) {
        throw Exception('فشل في الحصول على Token من Google');
      }

      
      final credential = GoogleAuthProvider.credential(
        accessToken: googleAuth.accessToken,
        idToken: googleAuth.idToken,
      );

      
      final UserCredential result =
          await _auth.signInWithCredential(credential);

      if (result.user != null) {
        Map<String, dynamic> userInfo = {
          'name': result.user!.displayName ?? googleUser.displayName ?? '',
          'email': result.user!.email ?? googleUser.email,
          'profileImage': result.user!.photoURL ?? googleUser.photoUrl,
        };

        await _handleSuccessfulLogin(result.user!, userInfo);
      }
    } on FirebaseAuthException catch (e) {
      isLoading.value = false;
      

      String errorMessage = 'فشل في تسجيل الدخول';
      if (e.code == 'account-exists-with-different-credential') {
        errorMessage = 'هذا البريد مسجل بطريقة أخرى. جرب Apple أو الهاتف';
      } else if (e.code == 'invalid-credential') {
        errorMessage = 'بيانات التسجيل غير صحيحة';
      }

      Get.snackbar('خطأ', errorMessage,
          snackPosition: SnackPosition.BOTTOM,
          backgroundColor: Colors.red,
          colorText: Colors.white);
    } catch (e) {
      isLoading.value = false;
      
      Get.snackbar('خطأ', 'حدث خطأ غير متوقع. يرجى المحاولة مرة أخرى',
          snackPosition: SnackPosition.BOTTOM,
          backgroundColor: Colors.red,
          colorText: Colors.white);
    } finally {
      isLoading.value = false;
    }
  }

  Future<void> signInWithApple() async {
    if (selectedUserType.value == null) {
      Get.snackbar(
        'خطأ',
        'يرجى اختيار نوع المستخدم أولاً',
        snackPosition: SnackPosition.BOTTOM,
        backgroundColor: Colors.red,
        colorText: Colors.white,
      );
      return;
    }

    try {
      isLoading.value = true;

      final credential = await SignInWithApple.getAppleIDCredential(
        scopes: [
          AppleIDAuthorizationScopes.email,
          AppleIDAuthorizationScopes.fullName,
        ],
      );

      final oauthCredential = OAuthProvider("apple.com").credential(
        idToken: credential.identityToken,
        accessToken: credential.authorizationCode,
      );

      UserCredential result = await _auth.signInWithCredential(oauthCredential);

      if (result.user != null) {
        String displayName = '';
        if (credential.givenName != null && credential.familyName != null) {
          displayName = '${credential.givenName} ${credential.familyName}';
        } else if (result.user!.displayName != null) {
          displayName = result.user!.displayName!;
        }

        Map<String, dynamic> userInfo = {
          'name': displayName,
          'email': credential.email ?? result.user!.email ?? '',
          'profileImage': result.user!.photoURL,
        };

        await _handleSuccessfulLogin(result.user!, userInfo);
      }
    } on SignInWithAppleAuthorizationException catch (e) {
      isLoading.value = false;
      String errorMessage = 'فشل في تسجيل الدخول بـ Apple';

      switch (e.code) {
        case AuthorizationErrorCode.canceled:
          return;
        case AuthorizationErrorCode.failed:
          errorMessage = 'فشلت عملية المصادقة مع Apple';
          break;
        case AuthorizationErrorCode.invalidResponse:
          errorMessage = 'استجابة غير صالحة من Apple';
          break;
        case AuthorizationErrorCode.notHandled:
          errorMessage = 'لم تتم معالجة الطلب';
          break;
        case AuthorizationErrorCode.unknown:
          errorMessage = 'خطأ غير معروف في تسجيل الدخول بـ Apple';
          break;
        default:
          errorMessage = 'خطأ في تسجيل الدخول بـ Apple: ${e.code}';
      }

      
      Get.snackbar(
        'خطأ',
        errorMessage,
        snackPosition: SnackPosition.BOTTOM,
        backgroundColor: Colors.red,
        colorText: Colors.white,
        duration: const Duration(seconds: 3),
      );
    } on FirebaseAuthException catch (e) {
      isLoading.value = false;
      
      Get.snackbar(
        'خطأ في المصادقة',
        'فشل في ربط حساب Apple مع Firebase: ${e.message}',
        snackPosition: SnackPosition.BOTTOM,
        backgroundColor: Colors.red,
        colorText: Colors.white,
        duration: const Duration(seconds: 4),
      );
    } catch (e) {
      isLoading.value = false;
      
      Get.snackbar(
        'خطأ',
        'خطأ غير متوقع في تسجيل الدخول بـ Apple',
        snackPosition: SnackPosition.BOTTOM,
        backgroundColor: Colors.red,
        colorText: Colors.white,
        duration: const Duration(seconds: 3),
      );
    }
  }

  Future<void> sendOTP() async {
    Get.snackbar(
      'قريباً',
      'تسجيل الدخول بالهاتف سيكون متاحاً قريباً',
      snackPosition: SnackPosition.BOTTOM,
      backgroundColor: Colors.orange,
      colorText: Colors.white,
    );
  }

  Future<void> verifyOTP(String otp) async {
    Get.snackbar(
      'قريباً',
      'تسجيل الدخول بالهاتف سيكون متاحاً قريباً',
      snackPosition: SnackPosition.BOTTOM,
      backgroundColor: Colors.orange,
      colorText: Colors.white,
    );
  }

  Future<void> completeProfile({
    required String name,
    required String email,
    String? profileImage,
    Map<String, dynamic>? additionalData,
  }) async {
    if (_auth.currentUser == null) {
      Get.snackbar(
        'خطأ',
        'يرجى تسجيل الدخول أولاً',
        snackPosition: SnackPosition.BOTTOM,
      );
      return;
    }

    if (selectedUserType.value == null) {
      Get.snackbar(
        'خطأ',
        'يرجى اختيار نوع المستخدم',
        snackPosition: SnackPosition.BOTTOM,
      );
      return;
    }

    try {
      isLoading.value = true;

      UserModel user = UserModel(
        id: _auth.currentUser!.uid,
        name: name,
        phone: phoneNumber.value,
        email: email,
        profileImage: profileImage,
        userType: selectedUserType.value!,
        createdAt: DateTime.now(),
        additionalData: additionalData,
      );

      await _backend.saveUser(user.toMap());

      currentUser.value = user;
      isLoggedIn.value = true;

      Get.snackbar(
        'تم بنجاح',
        'تم إنشاء الحساب بنجاح',
        snackPosition: SnackPosition.BOTTOM,
        backgroundColor: Colors.green,
        colorText: Colors.white,
      );

      navigateToHome();
    } catch (e) {
      
      Get.snackbar(
        'خطأ',
        'فشل في حفظ البيانات',
        snackPosition: SnackPosition.BOTTOM,
        backgroundColor: Colors.red,
        colorText: Colors.white,
      );
    } finally {
      isLoading.value = false;
    }
  }

  Future<void> updateUser(UserModel updatedUser) async {
    try {
      await _backend.updateUser(updatedUser.id, updatedUser.toMap());

      currentUser.value = updatedUser;

      Get.snackbar(
        'تم بنجاح',
        'تم تحديث البيانات بنجاح',
        snackPosition: SnackPosition.BOTTOM,
        backgroundColor: Colors.green,
        colorText: Colors.white,
      );
    } catch (e) {
      
      Get.snackbar(
        'خطأ',
        'فشل في تحديث البيانات',
        snackPosition: SnackPosition.BOTTOM,
      );
    }
  }

  Future<void> updateBalance(double amount) async {
    if (currentUser.value == null) return;

    try {
      final rawBalance = currentUser.value!.balance + amount;
      final newBalance = IraqiCurrencyHelper.roundDownTo250(rawBalance);

      await _backend.updateUser(currentUser.value!.id, {
        'balance': newBalance,
        'updatedAt': DateTime.now().toIso8601String(),
      });
    } catch (e) { logSwallowed('auth.balanceUpdate', e); }
  }

  Future<void> _removeFCMTokenFromFirestore() async {
    try {
      final userId = _auth.currentUser?.uid;
      if (userId == null) return;

      Map<String, dynamic> updates = {
        'updatedAt': DateTime.now().toIso8601String(),
      };

      if (currentUser.value?.userType == UserType.driver) {
        updates['isOnline'] = false;
      }

      await _backend.updateUser(userId, updates);
      await FirebaseMessaging.instance.deleteToken();
      
    } catch (e) { logSwallowed('auth.clearFcmToken', e); }
  }

  Future<void> signOut() async {
    try {
      
      
      await _removeFCMTokenFromFirestore();

      await _balanceSubscription?.cancel();
      _balanceSubscription = null;
      

      await _auth.signOut();
      await _googleSignIn.signOut();

      await _clearSavedLoginState();
      await SecureSessionService.clearAll();

      final box = GetStorage();
      await box.erase();
      

      currentUser.value = null;
      isLoggedIn.value = false;
      selectedUserType.value = null;
      currentBalance.value = 0.0;
      phoneNumber.value = '';
      verificationId.value = '';
      

      Get.offAllNamed(AppRoutes.USER_TYPE_SELECTION);
      
    } catch (e) {
      

      try {
        await _clearSavedLoginState();
        final box = GetStorage();
        await box.erase();
        currentUser.value = null;
        isLoggedIn.value = false;
        currentBalance.value = 0.0;
      } catch (clearError) { logSwallowed('auth.forceClearAfterFailure', clearError); }

      Get.snackbar(
        'خطأ',
        'حدث خطأ في تسجيل الخروج، لكن تم مسح البيانات',
        snackPosition: SnackPosition.BOTTOM,
        backgroundColor: Colors.orange,
        colorText: Colors.white,
      );

      Get.offAllNamed(AppRoutes.USER_TYPE_SELECTION);
    }
  }

  Future<void> resendOTP() async {
    Get.snackbar(
      'قريباً',
      'تسجيل الدخول بالهاتف سيكون متاحاً قريباً',
      snackPosition: SnackPosition.BOTTOM,
      backgroundColor: Colors.orange,
      colorText: Colors.white,
    );
  }

  Future<bool> _updateDriverStatus(
      String driverId, Map<String, dynamic> statusData) async {
    try {
      statusData['updatedAt'] = DateTime.now().toIso8601String();
      return await _backend.updateUser(driverId, statusData);
    } catch (e) {
      
      return false;
    }
  }

  Future<bool> approveDriver(String driverId) async {
    final Map<String, dynamic> approvedData = {
      'isApproved': true,
      'approvedAt': DateTime.now().toIso8601String(),
      'status': 'approved',
      'approvedBy': currentUser.value?.id,
      'isRejected': false,
    };
    return _updateDriverStatus(driverId, approvedData);
  }

  Future<bool> rejectDriver(String driverId, String reason) async {
    final Map<String, dynamic> rejectedData = {
      'isRejected': true,
      'status': 'rejected',
      'rejectionReason': reason,
      'rejectedAt': DateTime.now().toIso8601String(),
      'rejectedBy': currentUser.value?.id,
      'isApproved': false,
    };
    return _updateDriverStatus(driverId, rejectedData);
  }

  Future<void> updateUserRiderType(String riderType) async {
    try {
      final user = currentUser.value;
      if (user == null || user.userType != UserType.rider) return;

      await _backend.updateUser(user.id, {
        'riderType': riderType,
        'updatedAt': DateTime.now().toIso8601String(),
      });

      currentUser.value = user.copyWith(riderType: riderType);
    } catch (e) {
      
      rethrow;
    }
  }

  void showDeleteAccountDialog({required String userType}) {
    final context = Get.context;
    if (context == null) return;

    showDialog(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('⚠️ حذف الحساب نهائياً',
            style: TextStyle(color: Colors.red, fontWeight: FontWeight.bold)),
        content: const Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('سيتم حذف جميع بياناتك ورحلاتك بشكل نهائي.',
                style: TextStyle(fontSize: 15)),
            SizedBox(height: 8),
            Text('هذا الإجراء لا يمكن التراجع عنه!',
                style:
                    TextStyle(color: Colors.red, fontWeight: FontWeight.bold)),
          ],
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('إلغاء', style: TextStyle(fontSize: 16))),
          ElevatedButton(
            onPressed: () {
              Navigator.pop(dialogContext);
              _deleteAccountWithReauth(userType: userType);
            },
            style: ElevatedButton.styleFrom(
                backgroundColor: Colors.red,
                foregroundColor: Colors.white,
                padding:
                    const EdgeInsets.symmetric(horizontal: 20, vertical: 12)),
            child: const Text('حذف الحساب',
                style: TextStyle(fontWeight: FontWeight.bold)),
          ),
        ],
      ),
    );
  }

  Future<void> _deleteAccountWithReauth({required String userType}) async {
    final context = Get.context;
    if (context == null) return;

    final confirmDelete = await showDialog<bool>(
          context: context,
          builder: (dialogContext) => AlertDialog(
            title: const Text('⚠️ تأكيد نهائي',
                style:
                    TextStyle(fontWeight: FontWeight.bold, color: Colors.red)),
            content: const Text(
                'هل أنت متأكد تماماً?\n\nسيتم حذف:\n• جميع بياناتك الشخصية\n• سجل رحلاتك\n• رصيد محفظتك\n\n❌ لا يمكن التراجع عن هذا الإجراء!'),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext, false),
                child: const Text('تراجع', style: TextStyle(fontSize: 16)),
              ),
              ElevatedButton(
                onPressed: () => Navigator.pop(dialogContext, true),
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.red,
                  padding:
                      const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
                ),
                child: const Text(
                  'نعم، احذف حسابي',
                  style: TextStyle(
                      color: Colors.white, fontWeight: FontWeight.bold),
                ),
              ),
            ],
          ),
        ) ??
        false;

    if (!confirmDelete) return;
    if (!context.mounted) return;

    
    var loadingOpen = false;
    void closeLoading() {
      if (loadingOpen && context.mounted) Navigator.of(context).pop();
      loadingOpen = false;
    }

    try {
      showDialog(
        context: context,
        barrierDismissible: false,
        builder: (_) => const PopScope(
          canPop: false,
          child: Center(child: CircularProgressIndicator(color: Colors.white)),
        ),
      );
      loadingOpen = true;

      final result = await AccountDeletionService(googleSignIn: _googleSignIn).deleteAccount();
      closeLoading();

      if (result != AccountDeletionResult.success) {
        _showDeletionError(DeletionMessages.forFailure(result));
        return;
      }

      await _resetSessionState();
      Get.offAllNamed(AppRoutes.USER_TYPE_SELECTION);
      Get.snackbar(
        DeletionMessages.successTitle,
        DeletionMessages.successBody,
        snackPosition: SnackPosition.BOTTOM,
        backgroundColor: Colors.grey[900],
        colorText: Colors.white,
        duration: const Duration(seconds: 4),
        icon: const Icon(Icons.delete_forever, color: Colors.white),
      );
    } catch (e) {
      closeLoading();
      _showDeletionError(DeletionMessages.unexpected);
    }
  }

  void _showDeletionError(String message) {
    Get.snackbar(
      DeletionMessages.errorTitle,
      message,
      snackPosition: SnackPosition.TOP,
      backgroundColor: Colors.red,
      colorText: Colors.white,
    );
  }

  /// Clears every in-memory trace of the session (persistent stores are wiped by the service).
  Future<void> _resetSessionState() async {
    await _balanceSubscription?.cancel();
    _balanceSubscription = null;
    try {
      SocketLocationService.to.disconnect();
    } catch (e) { logSwallowed('auth.cleanup.socket', e); }
    try {
      await _auth.signOut();
    } catch (e) { logSwallowed('auth.cleanup.firebaseSignOut', e); }
    try {
      await _googleSignIn.signOut();
    } catch (e) { logSwallowed('auth.cleanup.googleSignOut', e); }

    currentUser.value = null;
    isLoggedIn.value = false;
    selectedUserType.value = null;
    currentBalance.value = 0.0;
    phoneNumber.value = '';
    verificationId.value = '';
  }
  Future<bool> checkAccountSuspension() async {
    try {
      final user = currentUser.value;
      if (user == null) return false;

      final userData = await _backend.getUser(user.id);
      if (userData == null) return false;

      final additionalData =
          userData['additionalData'] as Map<String, dynamic>?;
      final isSuspended = additionalData?['isSuspended'] ?? false;

      if (isSuspended) {
        final suspensionEndStr =
            additionalData?['suspensionEndDate'] as String?;
        if (suspensionEndStr != null) {
          final suspensionEndDate = DateTime.parse(suspensionEndStr);
          if (DateTime.now().isAfter(suspensionEndDate)) {
            await _backend.updateUser(user.id, {
              'isSuspended': false,
              'reactivatedAt': DateTime.now().toIso8601String(),
            });
            return false;
          }
        }

        Get.offAll(() => const AccountSuspendedView());
        return true;
      }

      return false;
    } catch (e) {
      
      return false;
    }
  }

  void _precacheUserImages() {
    final user = currentUser.value;
    if (user == null) return;

    final imagesToCache = <String>[];

    if (user.profileImage != null && user.profileImage!.isNotEmpty) {
      imagesToCache.add(user.profileImage!);
    }

    if (user.userType == UserType.driver && user.additionalData != null) {
      final data = user.additionalData!;

      final carImages = data['carImages'] as List?;
      if (carImages != null) {
        for (var img in carImages) {
          if (img is String && img.isNotEmpty) imagesToCache.add(img);
        }
      }

      final docs = [
        'nationalIdImageFront',
        'nationalIdImageBack',
        'drivingLicenseImageFront',
        'drivingLicenseImageBack',
        'vehicleRegistrationImage',
        'insuranceImage',
      ];

      for (final docKey in docs) {
        final img = data[docKey];
        if (img is String && img.isNotEmpty) imagesToCache.add(img);
      }
    }

    if (imagesToCache.isNotEmpty) {
      ImageUploadService.to.precacheMultipleImages(imagesToCache);
      
    }
  }

  
  
  
  
  

  @override
  void onClose() {
    

    try {
      _balanceSubscription?.cancel();

      phoneController.dispose();
      otpController.dispose();
      nameController.dispose();
      emailController.dispose();

      phoneNumber.value = '';
      verificationId.value = '';
      selectedUserType.value = null;

      
    } catch (e) { logSwallowed('auth.resetFormState', e); }

    super.onClose();
  }
}
