# 📚 دليل ترتيب GetX Bindings

## 🎯 القاعدة الذهبية
**أي Service/Controller يستخدم `.to` أو `Get.find()` في تعريفه (field initialization)**
**لازم اللي بيستخدمه يتكريت قبله في app_binding!**

---

## ❌ الخطأ الشائع

```dart
// في AuthController
final imageService = ImageUploadService.to; // يتنفذ فوراً!

// في app_binding.dart
Get.put(AuthController()); // ❌ ImageUploadService لسه مش موجود!
Get.put(ImageUploadService()); // متأخر!
```

---

## ✅ الحل الصحيح

### **الطريقة الأولى: ترتيب Dependencies**
```dart
// في app_binding.dart
Get.put(ImageUploadService(), permanent: true); // الأول
Get.put(AuthController(), permanent: true); // بعدين
```

### **الطريقة الثانية: Lazy Initialization**
```dart
// في AuthController
// ❌ بدل:
final imageService = ImageUploadService.to;

// ✅ استخدم:
ImageUploadService get imageService => Get.find<ImageUploadService>();
```

---

## 📊 الترتيب الصحيح للـ Bindings

```
Level 0: Core (API, Network, Storage)
  ↓
Level 1: Auth + Image Service
  ↓
Level 2: Map Controller
  ↓
Level 3: Location & Trip Services + UnifiedLocationTracker
  ↓
Level 4: App Services (Notifications, Settings, etc.)
  ↓
Level 5: Feature Controllers (Driver, Trip, etc.)
```

---

## 🔍 كيف تكتشف المشكلة؟

1. لو شفت Error: `"XYZ" not found. You need to call Get.put()`
2. دور على XYZ في الكلاس اللي فيه الخطأ
3. لو لقيته مستخدم `final xyz = XYZ.to;`
4. روح app_binding وحط `Get.put(XYZ())` **قبل** الكلاس اللي فيه الخطأ

---

## 💡 نصيحة نهائية

**استخدم lazy getters في Controllers:**
```dart
// ✅ أفضل طريقة - مفيش race conditions أبداً
SomeService get service => Get.find<SomeService>();
```

بدل من:
```dart
// ⚠️ ممكن تسبب مشاكل
final service = SomeService.to;
```
