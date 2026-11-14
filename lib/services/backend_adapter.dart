import 'dart:async';

import 'package:basra_taksi/main.dart';
import 'package:basra_taksi/services/backend_service.dart';
import 'package:basra_taksi/services/socket_location_service.dart';

class BackendAdapter {
  static final BackendAdapter instance = BackendAdapter._();
  BackendAdapter._();

  CollectionReference collection(String path) => CollectionReference._(path);

  WriteBatch batch() => WriteBatch();

  Future<T> runTransaction<T>(
      Future<T> Function(Transaction) updateFunction) async {
    final transaction = Transaction();
    return await updateFunction(transaction);
  }
}

class Query {
  final String _path;
  final Map<String, dynamic> _filters = {};
  int? _limitValue;

  Query._(this._path);

  Query where(
    String field, {
    dynamic isEqualTo,
    dynamic isNotEqualTo,
    dynamic isGreaterThan,
    dynamic isLessThan,
    dynamic isGreaterThanOrEqualTo,
    dynamic isLessThanOrEqualTo,
    List<dynamic>? whereIn,
    bool? isNull,
  }) {
    if (isEqualTo != null) _filters[field] = isEqualTo;
    if (isNotEqualTo != null) _filters['$field.\$ne'] = isNotEqualTo;
    if (isGreaterThan != null) _filters['$field.\$gt'] = isGreaterThan;
    if (isLessThan != null) _filters['$field.\$lt'] = isLessThan;
    if (isGreaterThanOrEqualTo != null) {
      _filters['$field.\$gte'] = isGreaterThanOrEqualTo;
    }
    if (isLessThanOrEqualTo != null) {
      _filters['$field.\$lte'] = isLessThanOrEqualTo;
    }
    if (whereIn != null) _filters['$field.\$in'] = whereIn;
    if (isNull != null) _filters[field] = null;
    return this;
  }

  Query orderBy(String field, {bool descending = false}) {
    return this;
  }

  Query limit(int value) {
    _limitValue = value;
    return this;
  }

  Query startAfterDocument(QueryDocumentSnapshot doc) {
    return this;
  }

  Future<QuerySnapshot> get() async {
    final response = await BackendService().queryCollection(_path,
        filters: _filters.isEmpty ? null : _filters, limit: _limitValue);
    return QuerySnapshot._(response);
  }

  Stream<QuerySnapshot> snapshots() {
    final controller = StreamController<QuerySnapshot>.broadcast();

    get().then((s) => controller.add(s)).catchError((e) => logger.e(e));

    final event = 'collection:$_path';
    SocketLocationService.to.socket?.on(event, (data) {
      if (!controller.isClosed) {
        final docs =
            (data as List?)?.map((e) => e as Map<String, dynamic>).toList() ??
                [];
        controller.add(QuerySnapshot._(docs));
      }
    });

    controller.onCancel = () => SocketLocationService.to.socket?.off(event);
    return controller.stream;
  }
}

class CollectionReference extends Query {
  CollectionReference._(super.path) : super._();

  DocumentReference doc([String? id]) {
    final docId = id ?? DateTime.now().microsecondsSinceEpoch.toString();
    return DocumentReference._(_path, docId);
  }

  Future<void> add(Map<String, dynamic> data) => doc().set(data);
}

class DocumentReference {
  final String _collection;
  final String _docId;

  DocumentReference._(this._collection, this._docId);

  String get id => _docId;
  String get path => '$_collection/$_docId';

  CollectionReference collection(String subPath) =>
      CollectionReference._('$_collection/$_docId/$subPath');

  Future<DocumentSnapshot> get() async {
    final data = await BackendService().getDocument(_collection, _docId);
    return DocumentSnapshot._(data, _docId, data != null);
  }

  Future<void> set(Map<String, dynamic> data, [SetOptions? options]) async {
    try {
      if (options?.shouldMerge == true) {
        await BackendService().updateDocument(_collection, _docId, data);
      } else {
        await BackendService()
            .saveToCollection(_collection, {...data, 'id': _docId});
      }
    } catch (e) {
      logger.e('❌ Error in set(): $e');
      rethrow;
    }
  }

  Future<void> update(Map<String, dynamic> data) async =>
      BackendService().updateDocument(_collection, _docId, data);

  Future<void> delete() async =>
      BackendService().deleteDocument(_collection, _docId);

  Stream<DocumentSnapshot> snapshots() {
    final controller = StreamController<DocumentSnapshot>.broadcast();

    get().then((s) => controller.add(s)).catchError((e) => logger.e(e));

    final event = 'document:$path';
    SocketLocationService.to.socket?.on(event, (data) {
      if (!controller.isClosed) {
        controller.add(DocumentSnapshot._(data, _docId, true));
      }
    });

    controller.onCancel = () => SocketLocationService.to.socket?.off(event);
    return controller.stream;
  }
}

class SetOptions {
  final bool shouldMerge;
  SetOptions._({required this.shouldMerge});
  static SetOptions merge() => SetOptions._(shouldMerge: true);
}

class FieldValue {
  final dynamic _val;
  FieldValue._(this._val);

  static FieldValue increment(num n) => FieldValue._({'\$inc': n});
  static FieldValue serverTimestamp() =>
      FieldValue._(DateTime.now().toIso8601String());
  static FieldValue delete() => FieldValue._('DELETE_FIELD');
  static FieldValue arrayUnion(List values) => FieldValue._({
        '\$push': {'\$each': values}
      });
  static FieldValue arrayRemove(List values) => FieldValue._({
        '\$pull': {'\$in': values}
      });

  dynamic get value => _val;
}

class Timestamp {
  final int seconds;
  Timestamp(this.seconds);

  factory Timestamp.fromDate(DateTime d) =>
      Timestamp(d.millisecondsSinceEpoch ~/ 1000);
  factory Timestamp.now() => Timestamp.fromDate(DateTime.now());

  static Timestamp? tryParse(dynamic v) {
    if (v is Timestamp) return v;
    if (v is String) {
      final d = DateTime.tryParse(v);
      return d != null ? Timestamp.fromDate(d) : null;
    }
    if (v is int) return Timestamp(v);
    return null;
  }

  DateTime toDate() => DateTime.fromMillisecondsSinceEpoch(seconds * 1000);
  int compareTo(Timestamp other) => seconds.compareTo(other.seconds);

  @override
  bool operator ==(Object other) =>
      other is Timestamp && seconds == other.seconds;
  @override
  int get hashCode => seconds.hashCode;
}

class DocumentSnapshot {
  final Map<String, dynamic>? _data;
  final String id;
  final bool exists;

  DocumentSnapshot._(this._data, this.id, this.exists);

  Map<String, dynamic>? data() => _data;
  dynamic operator [](String key) => _data?[key];
  dynamic get(String key) => _data?[key];
}

class QuerySnapshot {
  final List<QueryDocumentSnapshot> docs;

  QuerySnapshot._(dynamic data) : docs = _parseDocs(data);

  static List<QueryDocumentSnapshot> _parseDocs(dynamic data) {
    List list = [];
    if (data is List) {
      list = data;
    } else if (data is Map && data['data'] is List) {
      list = data['data'];
    }
    return list
        .map((e) => QueryDocumentSnapshot._(Map<String, dynamic>.from(e)))
        .toList();
  }

  bool get isEmpty => docs.isEmpty;
  int get size => docs.length;
}

class QueryDocumentSnapshot extends DocumentSnapshot {
  QueryDocumentSnapshot._(Map<String, dynamic> data)
      : super._(
          _processData(data),
          data['id']?.toString() ?? data['_id']?.toString() ?? '',
          true,
        );

  static Map<String, dynamic> _processData(Map<String, dynamic> data) {
    final Map<String, dynamic> processed = Map<String, dynamic>.from(data);

    if (processed['id'] == null && processed['_id'] != null) {
      processed['id'] = processed['_id'].toString();
    }

    try {
      if (processed['createdAt'] != null) {
        if (processed['createdAt'] is String) {
          final dt = DateTime.parse(processed['createdAt']);
          processed['createdAt'] = Timestamp(dt.millisecondsSinceEpoch ~/ 1000);
        }
      }
    } catch (e) {
      processed['createdAt'] = Timestamp.now();
    }

    return processed;
  }

  DocumentReference get reference =>
      DocumentReference._('adminnotifications', id);

  @override
  Map<String, dynamic> data() => _data ?? {};
}

class WriteBatch {
  final List<Future<void>> _operations = [];

  void delete(DocumentReference ref) {
    _operations.add(ref.delete());
  }

  void set(DocumentReference ref, Map<String, dynamic> data,
      [SetOptions? options]) {
    _operations.add(ref.set(data, options));
  }

  void update(DocumentReference ref, Map<String, dynamic> data) {
    _operations.add(ref.update(data));
  }

  Future<void> commit() async {
    await Future.wait(_operations);
    _operations.clear();
  }
}

class Transaction {
  Future<DocumentSnapshot> get(DocumentReference ref) => ref.get();
  void update(DocumentReference ref, Map<String, dynamic> data) =>
      ref.update(data);
  void set(DocumentReference ref, Map<String, dynamic> data,
          [SetOptions? options]) =>
      ref.set(data, options);
  void delete(DocumentReference ref) => ref.delete();
}

class GeoPoint {
  final double latitude;
  final double longitude;
  GeoPoint(this.latitude, this.longitude);

  @override
  bool operator ==(Object other) =>
      other is GeoPoint &&
      latitude == other.latitude &&
      longitude == other.longitude;
  @override
  int get hashCode => latitude.hashCode ^ longitude.hashCode;
}
