import 'dart:io';
import 'package:basra_taksi/widgets/state_views.dart';
import 'package:basra_taksi/core/theme/app_colors.dart';
import 'package:basra_taksi/services/backend_service.dart';
import 'package:basra_taksi/utils/ui/unified_toast.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:image_picker/image_picker.dart';
import 'package:basra_taksi/main.dart';
import 'package:basra_taksi/models/user_model.dart';
import 'package:basra_taksi/services/image_service.dart';
import 'package:basra_taksi/services/auth/user_management_service.dart';
import 'package:basra_taksi/controllers/auth_controller.dart';
import 'package:basra_taksi/routes/app_routes.dart';
import 'package:basra_taksi/widgets/onboarding_back_guard.dart';

class DriverProfileCompletionView extends StatefulWidget {
  const DriverProfileCompletionView({super.key});

  @override
  State<DriverProfileCompletionView> createState() =>
      _DriverProfileCompletionViewEnhancedState();
}

class _DriverProfileCompletionViewEnhancedState
    extends State<DriverProfileCompletionView> {
  final UserManagementService _userService = Get.find<UserManagementService>();
  final ImageUploadService _imageService = Get.find<ImageUploadService>();
  final BackendService _backend = BackendService();

  final _formKey = GlobalKey<FormState>();
  final _nameController = TextEditingController();
  final _phoneController = TextEditingController();
  final _emailController = TextEditingController();

  final _vehicleModelController = TextEditingController();
  final _vehicleColorController = TextEditingController();
  final _vehicleYearController = TextEditingController();

  final _emergencyContactController = TextEditingController();

  final _vehicleNumberController = TextEditingController();
  final _vehicleLetterController = TextEditingController();
  final _vehicleGovernorateController = TextEditingController();

  VehicleType _selectedVehicleType = VehicleType.car;
  bool _isLoading = false;
  bool _isInitializing = true;
  final Map<String, bool> _activeUploads = {};

  String? _profileImage;
  String? _nationalIdImageFront;
  String? _nationalIdImageBack;
  String? _drivingLicenseImageFront;
  String? _drivingLicenseImageBack;
  String? _vehicleImage;
  String? _vehicleRegistrationImageFront;
  String? _vehicleRegistrationImageBack;
  String? _ownershipDocumentImage;

  bool _isVehicleOwned = true;

  /// First-time completion (never submitted, never approved): nothing is saved yet, so back = sign out.
  bool get _isOnboarding {
    final u = Get.find<AuthController>().currentUser.value;
    return u != null && u.isDriver && !u.isApproved && !u.isProfileComplete;
  }

  @override
  void initState() {
    super.initState();
    _initializeDriverData();
  }

  Future<void> _initializeDriverData() async {
    try {
      setState(() => _isInitializing = true);

      final authController = Get.find<AuthController>();
      final userId = authController.currentUser.value?.id;

      if (userId == null) {
        UnifiedToast.error('لم يتم العثور على بيانات المستخدم');

        Get.back();
        return;
      }

      final driver = await _userService.getDriver(userId);
      if (!mounted) return;

      final current = authController.currentUser.value!;
      if (driver != null) {
        _loadDriverDataToForm(driver);
      } else if (current.userType == UserType.driver) {
        // Lookup failed but the session already holds this driver: never re-create the account.
        _loadDriverDataToForm(current);
      } else {
        await _createNewDriver(userId, current);
      }
    } catch (e) {
      UnifiedToast.error('فشل في تحميل بيانات السائق: $e');

      logger.w('خطأ في تحميل بيانات السائق: $e');
    } finally {
      if (mounted) setState(() => _isInitializing = false);
    }
  }

  Future<void> _pickImage(String imageType) async {
    try {
      final ImagePicker picker = ImagePicker();
      final XFile? image = await picker.pickImage(
        source: ImageSource.gallery,
        imageQuality: 40,
        maxWidth: 1024,
        maxHeight: 1024,
      );

      if (image != null && mounted) {
        final File localFile = File(image.path);

        String? oldUrlToDelete;
        final authController = Get.find<AuthController>();
        final currentUserId = authController.currentUser.value?.id;
        logger.w('📤 رفع صورة: $imageType للمستخدم: $currentUserId');
        switch (imageType) {
          case 'profile':
            oldUrlToDelete = _profileImage;
            break;
          case 'nationalIdFront':
            oldUrlToDelete = _nationalIdImageFront;
            break;
          case 'nationalIdBack':
            oldUrlToDelete = _nationalIdImageBack;
            break;
          case 'drivingLicenseFront':
            oldUrlToDelete = _drivingLicenseImageFront;
            break;
          case 'drivingLicenseBack':
            oldUrlToDelete = _drivingLicenseImageBack;
            break;
          case 'vehicle':
            oldUrlToDelete = _vehicleImage;
            break;
          case 'vehicleRegFront':
            oldUrlToDelete = _vehicleRegistrationImageFront;
            break;
          case 'vehicleRegBack':
            oldUrlToDelete = _vehicleRegistrationImageBack;
            break;
          case 'ownershipDocument':
            oldUrlToDelete = _ownershipDocumentImage;
            break;
        }

        if (oldUrlToDelete != null && !oldUrlToDelete.startsWith('http')) {
          oldUrlToDelete = null;
        }

        setState(() {
          _activeUploads[imageType] = true;
          _updateImageVariable(imageType, localFile.path);
        });

        _imageService
            .uploadImage(
          imageFile: localFile,
          folder: 'driver_documents_iraq',
          fileName: '${imageType}_${DateTime.now().millisecondsSinceEpoch}',
          userId: currentUserId,
          oldImageUrl: oldUrlToDelete,
        )
            .then((imageUrl) {
          if (mounted && imageUrl != null) {
            setState(() {
              _updateImageVariable(imageType, imageUrl);
              _activeUploads[imageType] = false;
            });
            logger.i('✅ تم رفع $imageType بنجاح وحذف القديم إن وجد');
          }
        }).catchError((e) {
          if (mounted) {
            setState(() => _activeUploads[imageType] = false);
            UnifiedToast.error('فشل الرفع، يرجى المحاولة مرة أخرى');
          }
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() => _activeUploads[imageType] = false);
      }
    }
  }

  void _loadDriverDataToForm(UserModel driver) {
    _nameController.text = driver.name;
    _profileImage = driver.profileImage;

    _phoneController.text = driver.phone;
    _emailController.text = driver.email;

    _vehicleModelController.text = driver.vehicleModel ?? '';
    _vehicleColorController.text = driver.vehicleColor ?? '';
    _vehicleYearController.text =
        (driver.vehicleYear == null || driver.vehicleYear.toString() == 'null')
            ? ''
            : driver.vehicleYear.toString();

    _vehicleNumberController.text = driver.provinceCode ?? '';
    _vehicleLetterController.text = driver.plateLetter ?? '';
    _vehicleGovernorateController.text = driver.provinceName ?? '';

    _emergencyContactController.text = driver.emergencyContact ?? '';

    _nationalIdImageFront = driver.nationalIdImage;
    _drivingLicenseImageFront = driver.drivingLicenseImage;
    _vehicleImage = driver.vehicleImage;

    if (driver.additionalData != null) {
      final additionalData = driver.additionalData!;
      _nationalIdImageBack = additionalData['nationalIdImageBack'];
      _drivingLicenseImageBack = additionalData['drivingLicenseImageBack'];
      _vehicleRegistrationImageFront =
          additionalData['vehicleRegistrationImageFront'];
      _vehicleRegistrationImageBack =
          additionalData['vehicleRegistrationImageBack'];
      _ownershipDocumentImage = additionalData['ownershipDocumentImage'];
      _isVehicleOwned = additionalData['isVehicleOwned'] ?? true;
    }

    if (driver.vehicleType != null) {
      _selectedVehicleType = driver.vehicleType!;
    }
  }

  Future<void> _createNewDriver(String userId, UserModel user) async {
    try {
      final driver = await _userService.createDriver(
        id: userId,
        name: user.name.trim(),
        phone: user.phone.trim(),
        email: user.email,
        profileImage: user.profileImage,
      );
      if (!mounted) return;

      if (driver != null) {
        _loadDriverDataToForm(driver);
      }
    } catch (e) {
      logger.w('خطأ في إنشاء سائق جديد: $e');
    }
  }

  @override
  void dispose() {
    _nameController.dispose();
    _phoneController.dispose();
    _emailController.dispose();

    _vehicleModelController.dispose();
    _vehicleColorController.dispose();
    _vehicleYearController.dispose();

    _vehicleNumberController.dispose();
    _vehicleLetterController.dispose();
    _vehicleGovernorateController.dispose();

    _emergencyContactController.dispose();
    super.dispose();
  }

  bool _hasLocalFile(String? path) {
    if (path == null) return false;
    return !path.startsWith('http');
  }

  Future<void> _saveProfile() async {
    if (_activeUploads.containsValue(true)) {
      Get.dialog(
        const Center(
          child: Card(
            child: Padding(
              padding: EdgeInsets.all(20.0),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  CircularProgressIndicator(),
                  SizedBox(height: 15),
                  Text('جاري إنهاء رفع الصور...',
                      style: TextStyle(fontFamily: 'Cairo')),
                ],
              ),
            ),
          ),
        ),
        barrierDismissible: false,
      );

      int retry = 0;
      while (_activeUploads.containsValue(true) && retry < 15) {
        await Future.delayed(const Duration(milliseconds: 800));
        retry++;
      }
      if (Get.isDialogOpen == true) Get.back();
      if (!mounted) return;

      if (_activeUploads.containsValue(true)) {
        UnifiedToast.error(
            'لا تزال بعض الصور قيد الرفع. تأكد من الاتصال وحاول ثانية.');
        return;
      }
    }

    Future.delayed(const Duration(seconds: 2), () {});

    bool isFormValid = _formKey.currentState!.validate();

    List<String> missing = _getMissingFields();

    if (!isFormValid || missing.isNotEmpty) {
      UnifiedToast.error(
          'يرجى مراجعة الآتي: ${missing.join(' - ')} ، بيانات ناقصة أو غير صحيحة');

      return;
    }

    if (!_formKey.currentState!.validate()) return;

    if (!_isProfileComplete()) {
      UnifiedToast.error('يرجى التأكد من رفع جميع الصور المطلوبة بشكل كامل');
      return;
    }

    setState(() => _isLoading = true);

    try {
      final driver = _userService.currentDriver.value;
      final data = {
        'name': _nameController.text.trim(),
        'phone': _phoneController.text.trim(),
        'email': _emailController.text.trim(),
        'profileImage': _profileImage,
        'nationalIdImage': _nationalIdImageFront,
        'drivingLicenseImage': _drivingLicenseImageFront,
        'provinceCode': _vehicleNumberController.text.trim(),
        'plateLetter': _vehicleLetterController.text.trim(),
        'provinceName': _vehicleGovernorateController.text.trim(),
        'vehicleYear': int.tryParse(_vehicleYearController.text.trim()) ?? 0,
        'vehicleType': (driver?.vehicleType?.name == 'plus')
            ? 'plus'
            : _selectedVehicleType.name,
        'emergencyContact': _emergencyContactController.text.trim(),
        'isProfileComplete': _isProfileComplete(),
        'isEditing': true,
        'updatedAt': DateTime.now(),
        'additionalData': {
          'nationalIdImageBack': _nationalIdImageBack,
          'drivingLicenseImageBack': _drivingLicenseImageBack,
          'vehicleRegistrationImageFront': _vehicleRegistrationImageFront,
          'vehicleRegistrationImageBack': _vehicleRegistrationImageBack,
          'ownershipDocumentImage': _ownershipDocumentImage,
          'isVehicleOwned': _isVehicleOwned,
          'carModel': _vehicleModelController.text.trim(),
          'carColor': _vehicleColorController.text.trim(),
          'carImage': _vehicleImage,
        },
      };

      if (_isProfileComplete()) {
        data['status'] = 'pending';
        data['submittedForApprovalAt'] = DateTime.now();
      }

      final success = await _backend.updateUser(
          driver?.id ?? Get.find<AuthController>().currentUser.value!.id, data);

      if (success) {
        UnifiedToast.success('تم حفظ بياناتك بنجاح');
        Get.offAllNamed(AppRoutes.DRIVER_HOME);
      }
    } catch (e) {
      UnifiedToast.error('حدث خطأ غير متوقع: $e');
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  bool _isImageUploaded(String? path) {
    if (path == null) return false;
    return path.startsWith('http');
  }

  bool _isProfileComplete() {
    final phoneText = _phoneController.text.trim();

    return _isImageUploaded(_profileImage) &&
        _isImageUploaded(_nationalIdImageFront) &&
        _isImageUploaded(_nationalIdImageBack) &&
        _isImageUploaded(_drivingLicenseImageFront) &&
        _isImageUploaded(_drivingLicenseImageBack) &&
        _isImageUploaded(_vehicleImage) &&
        _isImageUploaded(_vehicleRegistrationImageFront) &&
        _isImageUploaded(_vehicleRegistrationImageBack) &&
        _nameController.text.isNotEmpty &&
        phoneText.length == 11 &&
        phoneText.startsWith('07') &&
        _profileImage != null;
  }

  Widget _buildImagePicker(String title, String imageType, String? currentImage,
      {String? subtitle}) {
    bool isUploading = _activeUploads[imageType] == true;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title,
                style:
                    const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
            if (subtitle != null) ...[
              const SizedBox(height: 4),
              Text(subtitle,
                  style: TextStyle(fontSize: 12, color: context.palette.textSecondary)),
            ],
            const SizedBox(height: 8),
            if (currentImage != null)
              Container(
                height: 120,
                width: double.infinity,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: context.palette.border),
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: currentImage.startsWith('http')
                      ? CachedNetworkImage(
                          imageUrl: currentImage,
                          fit: BoxFit.cover,
                          placeholder: (context, url) =>
                              Container(color: context.palette.skeletonBase),
                          errorWidget: (context, url, error) =>
                              const Icon(Icons.error),
                        )
                      : Image.file(
                          File(currentImage),
                          fit: BoxFit.cover,
                        ),
                ),
              )
            else
              Container(
                height: 120,
                width: double.infinity,
                color: context.isDarkTheme
                    ? context.palette.surfaceVariant
                    : context.palette.surfaceVariant,
                child: Center(
                  child: Text('لا توجد صورة لـ $title',
                      style: TextStyle(color: context.palette.textSecondary)),
                ),
              ),
            const SizedBox(height: 8),
            ElevatedButton.icon(
              onPressed: isUploading ? null : () => _pickImage(imageType),
              icon: const Icon(Icons.upload),
              label: Text(currentImage != null ? 'تغيير الصورة' : 'رفع صورة'),
              style: ElevatedButton.styleFrom(
                backgroundColor:
                    currentImage != null ? Colors.orange : Colors.blue,
                foregroundColor: Colors.white,
                minimumSize: const Size(double.infinity, 48),
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _updateImageVariable(String imageType, String path) {
    String finalPath = path;
    logger.w('🔗 تحديث $imageType: $finalPath');

    setState(() {
      switch (imageType) {
        case 'profile':
          _profileImage = finalPath;
          break;
        case 'nationalIdFront':
          _nationalIdImageFront = finalPath;
          break;
        case 'nationalIdBack':
          _nationalIdImageBack = finalPath;
          break;
        case 'drivingLicenseFront':
          _drivingLicenseImageFront = finalPath;
          break;
        case 'drivingLicenseBack':
          _drivingLicenseImageBack = finalPath;
          break;
        case 'vehicle':
          _vehicleImage = finalPath;
          break;
        case 'vehicleRegFront':
          _vehicleRegistrationImageFront = finalPath;
          break;
        case 'vehicleRegBack':
          _vehicleRegistrationImageBack = finalPath;
          break;
        case 'ownershipDocument':
          _ownershipDocumentImage = finalPath;
          break;
      }
    });
  }

  List<String> _getMissingFields() {
    final List<String> missingFields = [];
    final phone = _phoneController.text.trim();

    if (_nameController.text.trim().isEmpty) missingFields.add('الاسم الكامل');
    if (phone.length != 11 || !phone.startsWith('07')) {
      missingFields.add('رقم الهاتف (11 رقم يبدأ بـ 07)');
    }
    if (_emailController.text.trim().isEmpty) {
      missingFields.add('البريد الإلكتروني');
    }

    if (_vehicleModelController.text.trim().isEmpty) {
      missingFields.add('نوع السيارة');
    }
    if (_vehicleColorController.text.trim().isEmpty) {
      missingFields.add('لون السيارة');
    }
    if (_vehicleYearController.text.trim().isEmpty) {
      missingFields.add('سنة الصنع');
    }
    if (_vehicleNumberController.text.trim().isEmpty) {
      missingFields.add('أرقام اللوحة');
    }

    if (_vehicleGovernorateController.text.trim().isEmpty) {
      missingFields.add('المحافظة');
    }

    if (!_isImageUploaded(_profileImage)) missingFields.add('الصورة الشخصية');
    if (!_isImageUploaded(_nationalIdImageFront)) {
      missingFields.add('وجه الهوية الأمامي');
    }
    if (!_isImageUploaded(_nationalIdImageBack)) {
      missingFields.add('وجه الهوية الخلفي');
    }
    if (!_isImageUploaded(_drivingLicenseImageFront)) {
      missingFields.add('وجه الإجازة الأمامي');
    }
    if (!_isImageUploaded(_drivingLicenseImageBack)) {
      missingFields.add('وجه الإجازة الخلفي');
    }
    if (!_isImageUploaded(_vehicleImage)) {
      missingFields.add('صورة لوحة السيارة');
    }
    if (!_isImageUploaded(_vehicleRegistrationImageFront)) {
      missingFields.add('وجه السنوية الأمامي');
    }
    if (!_isImageUploaded(_vehicleRegistrationImageBack)) {
      missingFields.add('وجه السنوية الخلفي');
    }

    if (!_isVehicleOwned && !_isImageUploaded(_ownershipDocumentImage)) {
      missingFields.add('صورة المكاتبة');
    }

    return missingFields;
  }

  @override
  Widget build(BuildContext context) {
    final onboarding = _isOnboarding;
    return OnboardingBackGuard(
      enabled: onboarding,
      child: Scaffold(
        appBar: AppBar(
          leading: OnboardingBackGuard.leading(onboarding),
          title: const Text('إكمال الملف الشخصي - العراق'),
        ),
        body: _isInitializing
            ? const SingleChildScrollView(child: SkeletonList(itemCount: 5))
            : Obx(() {
                final driver = _userService.currentDriver.value;
                if (driver == null) {
                  return const Center(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(Icons.error, size: 64, color: Colors.red),
                        SizedBox(height: 16),
                        Text('فشل في تحميل بيانات السائق'),
                      ],
                    ),
                  );
                }

                return SingleChildScrollView(
                  padding: EdgeInsets.fromLTRB(16, 16, 16,
                      16 + MediaQuery.viewPaddingOf(context).bottom),
                  child: Form(
                    key: _formKey,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Card(
                          color: context.tintOf(driver.isDriverProfileComplete
                              ? Colors.green
                              : Colors.orange),
                          child: Padding(
                            padding: const EdgeInsets.all(16.0),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Icon(
                                      driver.isDriverProfileComplete
                                          ? Icons.check_circle
                                          : Icons.warning,
                                      color: driver.isDriverProfileComplete
                                          ? Colors.green
                                          : Colors.orange,
                                    ),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: Text(
                                        driver.isDriverProfileComplete
                                            ? 'ملفك الشخصي مكتمل'
                                            : 'يرجى إكمال جميع البيانات المطلوبة',
                                        style: TextStyle(
                                          fontWeight: FontWeight.bold,
                                          color: driver.isDriverProfileComplete
                                              ? Colors.green
                                              : Colors.orange,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                                if (!driver.isDriverProfileComplete) ...[
                                  const SizedBox(height: 8),
                                  Text(
                                    'الحقول الناقصة: ${_getMissingFields().join(', ')}',
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: context.accentOf(Colors.orange),
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(height: 16),
                        if (!onboarding) ...[
                          Card(
                            color: context.tintOf(Colors.blue),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                              side: BorderSide(
                                  color: context.edgeOf(Colors.blue)),
                            ),
                            child: Padding(
                              padding: const EdgeInsets.all(16.0),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Icon(
                                        Icons.badge,
                                        color: context.accentOf(Colors.blue),
                                        size: 24,
                                      ),
                                      const SizedBox(width: 12),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              'معرّف السائق',
                                              style: TextStyle(
                                                fontSize: 12,
                                                color: context
                                                    .accentOf(Colors.blue),
                                                fontWeight: FontWeight.w600,
                                              ),
                                            ),
                                            const SizedBox(height: 4),
                                            SelectableText(
                                              driver.id,
                                              style: const TextStyle(
                                                fontSize: 13,
                                                fontWeight: FontWeight.bold,
                                                color: Colors.blue,
                                                fontFamily: 'Courier',
                                                letterSpacing: 0.5,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                      GestureDetector(
                                        onTap: () {
                                          Clipboard.setData(
                                            ClipboardData(text: driver.id),
                                          );
                                          final messenger =
                                              ScaffoldMessenger.of(context);
                                          messenger.showSnackBar(
                                            const SnackBar(
                                              content: Text(
                                                '✅ تم نسخ معرّف السائق بنجاح',
                                                style: TextStyle(
                                                    color: Colors.white),
                                              ),
                                              backgroundColor: Colors.green,
                                              duration: Duration(seconds: 2),
                                            ),
                                          );
                                        },
                                        child: Container(
                                          padding: const EdgeInsets.all(8),
                                          decoration: BoxDecoration(
                                            color: context.isDarkTheme
                                                ? context.tintOf(Colors.blue)
                                                : Colors.blue.shade100,
                                            shape: BoxShape.circle,
                                          ),
                                          child: Icon(
                                            Icons.copy,
                                            color:
                                                context.accentOf(Colors.blue),
                                            size: 20,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 12),
                                  Text(
                                    'استخدم هذا الرقم عند التواصل مع الإدارة أو تقديم شكوى',
                                    style: TextStyle(
                                      fontSize: 11,
                                      color: context.accentOf(Colors.blue),
                                      height: 1.4,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                          const SizedBox(height: 24),
                        ],
                        const Text(
                          'البيانات الأساسية',
                          style: TextStyle(
                              fontSize: 18, fontWeight: FontWeight.bold),
                        ),
                        const SizedBox(height: 8),
                        TextFormField(
                          controller: _nameController,
                          decoration: const InputDecoration(
                            labelText: 'الاسم الكامل',
                            border: OutlineInputBorder(),
                            prefixIcon: Icon(Icons.person),
                          ),
                          validator: (value) {
                            if (value?.isEmpty ?? true)
                              return 'يرجى إدخال الاسم';
                            return null;
                          },
                        ),
                        const SizedBox(height: 8),
                        TextFormField(
                          controller: _phoneController,
                          keyboardType: TextInputType.phone,
                          inputFormatters: [
                            FilteringTextInputFormatter.digitsOnly,
                            LengthLimitingTextInputFormatter(11),
                          ],
                          decoration: const InputDecoration(
                            labelText: 'رقم الهاتف',
                            hintText: '07xxxxxxxx',
                            border: OutlineInputBorder(),
                            prefixIcon: Icon(Icons.phone),
                          ),
                          validator: (value) {
                            final phone = value?.trim() ?? '';
                            if (phone.isEmpty) return 'يرجى إدخال رقم الهاتف';
                            if (phone.length != 11) return 'يجب أن يكون 11 رقم';
                            if (!phone.startsWith('07')) {
                              return 'يجب أن يبدأ بـ 07';
                            }
                            return null;
                          },
                        ),
                        const SizedBox(height: 8),
                        TextFormField(
                          controller: _emailController,
                          decoration: const InputDecoration(
                            labelText: 'البريد الإلكتروني',
                            border: OutlineInputBorder(),
                            prefixIcon: Icon(Icons.email),
                          ),
                          keyboardType: TextInputType.emailAddress,
                          validator: (value) {
                            if (value?.isEmpty ?? true) {
                              return 'يرجى إدخال البريد الإلكتروني';
                            }
                            if (!GetUtils.isEmail(value!)) {
                              return 'يرجى إدخال بريد إلكتروني صحيح';
                            }
                            return null;
                          },
                        ),
                        const SizedBox(height: 8),
                        _buildImagePicker(
                          'الصورة الشخصية',
                          'profile',
                          _profileImage,
                          subtitle: 'صورة واضحة لوجهك بدون نظارة شمسية',
                        ),
                        const SizedBox(height: 24),
                        const SizedBox(height: 8),
                        _buildImagePicker(
                          'صورة الهوية الوطنية (الوجه الأمامي)',
                          'nationalIdFront',
                          _nationalIdImageFront,
                          subtitle: 'صورة واضحة للوجه الأمامي للهوية',
                        ),
                        _buildImagePicker(
                          'صورة الهوية الوطنية (الوجه الخلفي)',
                          'nationalIdBack',
                          _nationalIdImageBack,
                          subtitle: 'صورة واضحة للوجه الخلفي للهوية',
                        ),
                        const SizedBox(height: 24),
                        const SizedBox(height: 8),
                        _buildImagePicker(
                          'صورة اجازة السائق (الوجه الأمامي)',
                          'drivingLicenseFront',
                          _drivingLicenseImageFront,
                          subtitle: 'صورة واضحة للوجه الأمامي للاجازة ',
                        ),
                        _buildImagePicker(
                          'صورة اجازة السائق (الوجه الخلفي)',
                          'drivingLicenseBack',
                          _drivingLicenseImageBack,
                          subtitle: 'صورة واضحة للوجه الخلفي للاجازة ',
                        ),
                        const SizedBox(height: 24),
                        const Text(
                          'بيانات المركبة',
                          style: TextStyle(
                              fontSize: 18, fontWeight: FontWeight.bold),
                        ),
                        Card(
                          child: Padding(
                            padding: const EdgeInsets.all(12.0),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const SizedBox(height: 8),
                                _buildImagePicker(
                                  'صورة لوحة السيارة',
                                  'vehicle',
                                  _vehicleImage,
                                  subtitle: 'صورة واضحة للسيارة من الخارج',
                                ),
                                const SizedBox(height: 16),
                                const Text(
                                  'ملكية المركبة',
                                  style: TextStyle(
                                      fontSize: 16,
                                      fontWeight: FontWeight.bold),
                                ),
                                RadioListTile<bool>(
                                  title: const Text('المركبة مملوكة لي'),
                                  value: true,
                                  groupValue: _isVehicleOwned,
                                  onChanged: (value) {
                                    setState(() {
                                      _isVehicleOwned = value ?? true;
                                    });
                                  },
                                ),
                                RadioListTile<bool>(
                                  title:
                                      const Text('المركبة مستأجرة/غير مملوكة'),
                                  subtitle: const Text('سيتطلب رفع المكاتبة'),
                                  value: false,
                                  groupValue: _isVehicleOwned,
                                  onChanged: (value) {
                                    setState(() {
                                      _isVehicleOwned = value ?? true;
                                    });
                                  },
                                ),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(height: 8),
                        _buildImagePicker(
                          'صورة سنوية السيارة (الوجه الأمامي)',
                          'vehicleRegFront',
                          _vehicleRegistrationImageFront,
                          subtitle: 'صورة واضحة للوجه الأمامي لسنوية السيارة',
                        ),
                        const SizedBox(height: 8),
                        _buildImagePicker(
                          'صورة سنوية السيارة (الوجه الخلفي)',
                          'vehicleRegBack',
                          _vehicleRegistrationImageBack,
                          subtitle: 'صورة واضحة للوجه الخلفي لسنوية السيارة',
                        ),
                        const SizedBox(height: 8),
                        if (!_isVehicleOwned) ...[
                          _buildImagePicker(
                            'صورة المكاتبة',
                            'ownershipDocument',
                            _ownershipDocumentImage,
                            subtitle:
                                'مكاتبة من مالك السيارة تسمح لك بالعمل عليها',
                          ),
                        ],
                        const SizedBox(height: 16),
                        const SizedBox(height: 8),
                        TextFormField(
                          controller: _vehicleModelController,
                          decoration: const InputDecoration(
                            labelText: 'نوع السيارة',
                            border: OutlineInputBorder(),
                            prefixIcon: Icon(Icons.car_rental),
                            hintText: 'مثال: تويوتا كورولا ',
                          ),
                          validator: (value) {
                            if (value?.isEmpty ?? true) {
                              return 'يرجى إدخال نوع السيارة';
                            }
                            return null;
                          },
                        ),
                        const SizedBox(height: 8),
                        TextFormField(
                          controller: _vehicleYearController,
                          decoration: const InputDecoration(
                            labelText: 'سنة الاصدار',
                            border: OutlineInputBorder(),
                            prefixIcon: Icon(Icons.car_rental),
                            hintText: 'مثال:2020',
                          ),
                          keyboardType: TextInputType.phone,
                          validator: (value) {
                            if (value?.isEmpty ?? true) {
                              return 'يرجى إدخال سنةأصدار السيارة';
                            }
                            return null;
                          },
                        ),
                        const SizedBox(height: 8),
                        TextFormField(
                          controller: _vehicleColorController,
                          decoration: const InputDecoration(
                            labelText: 'لون السيارة',
                            border: OutlineInputBorder(),
                            prefixIcon: Icon(Icons.color_lens),
                            hintText: 'مثال: أبيض، أسود، رمادي',
                          ),
                          validator: (value) {
                            if (value?.isEmpty ?? true) {
                              return 'يرجى إدخال لون السيارة';
                            }
                            return null;
                          },
                        ),
                        const SizedBox(height: 8),
                        Container(
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: context.isDarkTheme
                                ? context.palette.surfaceVariant
                                : context.palette.surfaceVariant,
                            border: Border.all(
                                color: context.isDarkTheme
                                    ? Colors.white54
                                    : context.palette.textPrimary,
                                width: 2),
                            borderRadius: BorderRadius.circular(12),
                            boxShadow: [
                              BoxShadow(
                                color: Colors.black.withOpacity(0.08),
                                blurRadius: 4,
                                offset: const Offset(1, 2),
                              ),
                            ],
                          ),
                          child: Row(
                            children: [
                              Expanded(
                                flex: 3,
                                child: TextFormField(
                                  controller: _vehicleNumberController,
                                  keyboardType: TextInputType.number,
                                  textAlign: TextAlign.center,
                                  style: const TextStyle(
                                      fontWeight: FontWeight.bold,
                                      fontSize: 16),
                                  decoration: InputDecoration(
                                    labelText: 'أرقام اللوحة',
                                    labelStyle: const TextStyle(fontSize: 13),
                                    filled: true,
                                    fillColor: context.isDarkTheme
                                        ? context.palette.surfaceVariant
                                        : context.palette.surfaceVariant,
                                    border: OutlineInputBorder(
                                      borderRadius: BorderRadius.circular(8),
                                      borderSide: BorderSide(
                                          color: context.isDarkTheme
                                              ? Colors.white38
                                              : context.palette.textSecondary),
                                    ),
                                    focusedBorder: OutlineInputBorder(
                                      borderRadius: BorderRadius.circular(8),
                                      borderSide: const BorderSide(
                                          color: Colors.blueAccent, width: 2),
                                    ),
                                    contentPadding: const EdgeInsets.symmetric(
                                        vertical: 10, horizontal: 8),
                                  ),
                                  validator: (value) =>
                                      value == null || value.isEmpty
                                          ? 'أدخل الأرقام'
                                          : null,
                                ),
                              ),
                              const SizedBox(width: 6),
                              Expanded(
                                flex: 2,
                                child: TextFormField(
                                  controller: _vehicleLetterController,
                                  maxLength: 1,
                                  textAlign: TextAlign.center,
                                  textCapitalization:
                                      TextCapitalization.characters,
                                  style: const TextStyle(
                                      fontWeight: FontWeight.bold,
                                      fontSize: 16),
                                  decoration: InputDecoration(
                                    labelText: 'حرف',
                                    counterText: '',
                                    filled: true,
                                    fillColor: context.isDarkTheme
                                        ? context.palette.surfaceVariant
                                        : context.palette.surfaceVariant,
                                    border: OutlineInputBorder(
                                      borderRadius: BorderRadius.circular(8),
                                      borderSide: BorderSide(
                                          color: context.isDarkTheme
                                              ? Colors.white38
                                              : context.palette.textSecondary),
                                    ),
                                    focusedBorder: OutlineInputBorder(
                                      borderRadius: BorderRadius.circular(8),
                                      borderSide: const BorderSide(
                                          color: Colors.blueAccent, width: 2),
                                    ),
                                    contentPadding: const EdgeInsets.symmetric(
                                        vertical: 10, horizontal: 8),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 6),
                              Expanded(
                                flex: 3,
                                child: TextFormField(
                                  controller: _vehicleGovernorateController,
                                  textAlign: TextAlign.center,
                                  style: const TextStyle(
                                      fontWeight: FontWeight.bold,
                                      fontSize: 16),
                                  decoration: InputDecoration(
                                    labelText: 'المحافظة',
                                    labelStyle: const TextStyle(fontSize: 13),
                                    filled: true,
                                    fillColor: context.isDarkTheme
                                        ? context.palette.surfaceVariant
                                        : context.palette.surfaceVariant,
                                    border: OutlineInputBorder(
                                      borderRadius: BorderRadius.circular(8),
                                      borderSide: BorderSide(
                                          color: context.isDarkTheme
                                              ? Colors.white38
                                              : context.palette.textSecondary),
                                    ),
                                    focusedBorder: OutlineInputBorder(
                                      borderRadius: BorderRadius.circular(8),
                                      borderSide: const BorderSide(
                                          color: Colors.blueAccent, width: 2),
                                    ),
                                    contentPadding: const EdgeInsets.symmetric(
                                        vertical: 10, horizontal: 8),
                                  ),
                                  validator: (value) =>
                                      value == null || value.isEmpty
                                          ? 'أدخل المحافظة'
                                          : null,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 32),
                        SizedBox(
                          width: double.infinity,
                          height: 50,
                          child: ElevatedButton(
                            style: ElevatedButton.styleFrom(
                              backgroundColor: Colors.green.shade700,
                              foregroundColor: Colors.white,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12),
                              ),
                            ),
                            onPressed: _isLoading ? null : _saveProfile,
                            child: _isLoading
                                ? const CircularProgressIndicator(
                                    color: Colors.white)
                                : const Text(
                                    'حفظ البيانات',
                                    style: TextStyle(
                                        fontSize: 16,
                                        fontWeight: FontWeight.bold),
                                  ),
                          ),
                        ),
                        const SizedBox(height: 16),
                        Container(
                          padding: const EdgeInsets.all(16),
                          decoration: BoxDecoration(
                            color: context.tintOf(Colors.green),
                            borderRadius: BorderRadius.circular(8),
                            border:
                                Border.all(color: context.edgeOf(Colors.green)),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Icon(Icons.info,
                                      color: context.accentOf(Colors.green)),
                                  const SizedBox(width: 8),
                                  const Text(
                                    'ملاحظة مهمة:',
                                    style: TextStyle(
                                        fontWeight: FontWeight.bold,
                                        color: Colors.green),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 8),
                              const Text(
                                '• يجب إكمال جميع البيانات المطلوبة\n'
                                '• سيتم مراجعة ملفك من قبل الإدارة خلال 24-48 ساعة\n'
                                '• لن تتمكن من استقبال الطلبات حتى تتم الموافقة\n'
                                '• يمكنك تحديث البيانات في أي وقت\n'
                                '• جميع الصور يجب أن تكون واضحة وحديثة\n'
                                '• المستندات يجب أن تكون صالحة وغير منتهية الصلاحية',
                                style: TextStyle(color: Colors.green),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              }),
      ),
    );
  }

  String _getVehicleTypeText(VehicleType type) {
    switch (type) {
      case VehicleType.car:
        return 'سيارة';
      case VehicleType.motorcycle:
        return 'دراجة نارية';
      case VehicleType.van:
        return 'فان';
      case VehicleType.truck:
        return 'شاحنة';
    }
  }
}
