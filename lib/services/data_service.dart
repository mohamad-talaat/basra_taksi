import 'dart:async';
import 'dart:convert';
import 'package:http/http.dart' as http;
import '../config/backend_config.dart';
import '../main.dart';

class DataService {
  static final DataService _instance = DataService._();
  factory DataService() => _instance;
  DataService._();

  String get _base => BackendConfig.backendUrl;
  String get _key => BackendConfig.apiSecret.toString().trim();

  Map<String, dynamic> _clean(Map<String, dynamic> data) {
    final result = <String, dynamic>{};
    data.forEach((k, v) {
      if (v == null) return;
      if (v is DateTime) {
        result[k] = v.toIso8601String();
      } else if (v is Map) {
        result[k] = _clean(Map<String, dynamic>.from(v));
      } else if (v is List) {
        result[k] = v
            .map((i) => i is Map ? _clean(Map<String, dynamic>.from(i)) : i)
            .toList();
      } else {
        result[k] = v;
      }
    });
    return result;
  }

  CollectionReference collection(String name) =>
      CollectionReference._(name, this);
}

class CollectionReference {
  final String _collection;
  final DataService _service;
  final Map<String, dynamic> _filters = {};
  int? _limit;
  List<Map<String, String>>? _orderBy;

  CollectionReference._(this._collection, this._service);

  CollectionReference where(String field,
      {dynamic isEqualTo,
      List<dynamic>? whereIn,
      dynamic isGreaterThan,
      dynamic isLessThan}) {
    if (isEqualTo != null) _filters[field] = isEqualTo;
    if (whereIn != null) _filters['${field}__in'] = whereIn;
    if (isGreaterThan != null) _filters['${field}__gt'] = isGreaterThan;
    if (isLessThan != null) _filters['${field}__lt'] = isLessThan;
    return this;
  }

  CollectionReference orderBy(String field, {bool descending = false}) {
    _orderBy ??= [];
    _orderBy!.add({'field': field, 'dir': descending ? 'desc' : 'asc'});
    return this;
  }

  CollectionReference limit(int count) {
    _limit = count;
    return this;
  }

  Future<QuerySnapshot> get() async {
    try {
      final query = <String, dynamic>{
        ..._filters,
        if (_limit != null) 'limit': _limit,
        if (_orderBy != null) 'orderBy': jsonEncode(_orderBy),
      };

      final uri =
          Uri.parse('${_service._base}/api/collections/$_collection/query')
              .replace(
                  queryParameters:
                      query.map((k, v) => MapEntry(k, v.toString())));

      final response = await http.get(
        uri,
        headers: {'x-api-key': _service._key},
      ).timeout(const Duration(seconds: 10));

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        final docs = (data['docs'] as List)
            .map((d) => DocumentSnapshot._(d, _collection))
            .toList();
        return QuerySnapshot._(docs);
      }
      return QuerySnapshot._([]);
    } catch (e) {
      logger.e('❌ Query failed: $e');
      return QuerySnapshot._([]);
    }
  }

  DocumentReference doc(String id) =>
      DocumentReference._(id, _collection, _service);

  Future<DocumentReference> add(Map<String, dynamic> data) async {
    try {
      final clean = _service._clean(data);
      final response = await http
          .post(
            Uri.parse('${_service._base}/api/collections/$_collection'),
            headers: {
              'Content-Type': 'application/json',
              'x-api-key': _service._key
            },
            body: jsonEncode(clean),
          )
          .timeout(const Duration(seconds: 10));

      if (response.statusCode >= 200 && response.statusCode < 300) {
        final result = jsonDecode(response.body);
        return DocumentReference._(result['id'], _collection, _service);
      }
      throw Exception('Failed to add document');
    } catch (e) {
      logger.e('❌ Add failed: $e');
      rethrow;
    }
  }

  Stream<QuerySnapshot> snapshots() {
    return Stream.periodic(const Duration(seconds: 2), (_) => get())
        .asyncMap((future) => future);
  }
}

class DocumentReference {
  final String _id;
  final String _collection;
  final DataService _service;

  DocumentReference._(this._id, this._collection, this._service);

  String get id => _id;

  Future<DocumentSnapshot> get() async {
    try {
      final response = await http.get(
        Uri.parse('${_service._base}/api/collections/$_collection/$_id'),
        headers: {'x-api-key': _service._key},
      ).timeout(const Duration(seconds: 8));

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);

        final docData = data['doc'];
        if (docData != null && docData is Map) {
          return DocumentSnapshot._(
              Map<String, dynamic>.from(docData), _collection,
              exists: true);
        }
      }

      return DocumentSnapshot._({}, _collection, exists: false);
    } catch (e) {
      logger.e('❌ Get doc failed: $e');
      return DocumentSnapshot._({}, _collection, exists: false);
    }
  }

  Future<void> set(Map<String, dynamic> data, {bool merge = false}) async {
    try {
      data['id'] = _id;
      final clean = _service._clean(data);
      final response = await http
          .post(
            Uri.parse('${_service._base}/api/collections/$_collection'),
            headers: {
              'Content-Type': 'application/json',
              'x-api-key': _service._key
            },
            body: jsonEncode(clean),
          )
          .timeout(const Duration(seconds: 10));

      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw Exception('Set failed: ${response.statusCode}');
      }
    } catch (e) {
      logger.e('❌ Set failed: $e');
      rethrow;
    }
  }

  Future<void> update(Map<String, dynamic> data) async {
    try {
      final clean = _service._clean(data);
      final response = await http
          .patch(
            Uri.parse('${_service._base}/api/collections/$_collection/$_id'),
            headers: {
              'Content-Type': 'application/json',
              'x-api-key': _service._key
            },
            body: jsonEncode(clean),
          )
          .timeout(const Duration(seconds: 8));

      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw Exception('Update failed: ${response.statusCode}');
      }
    } catch (e) {
      logger.e('❌ Update failed: $e');
      rethrow;
    }
  }

  Future<void> delete() async {
    try {
      await http.delete(
        Uri.parse('${_service._base}/api/collections/$_collection/$_id'),
        headers: {'x-api-key': _service._key},
      ).timeout(const Duration(seconds: 5));
    } catch (e) {
      logger.e('❌ Delete failed: $e');
    }
  }

  Stream<DocumentSnapshot> snapshots() {
    return Stream.periodic(const Duration(seconds: 2), (_) => get())
        .asyncMap((future) => future);
  }
}

class QuerySnapshot {
  final List<DocumentSnapshot> docs;
  QuerySnapshot._(this.docs);

  bool get isEmpty => docs.isEmpty;
  bool get isNotEmpty => docs.isNotEmpty;
  int get size => docs.length;
}

class DocumentSnapshot {
  final Map<String, dynamic> _data;
  final String _collection;
  final bool exists;

  DocumentSnapshot._(this._data, this._collection, {this.exists = true});

  String get id => _data['id'] ?? _data['_id'] ?? '';
  Map<String, dynamic> data() => Map<String, dynamic>.from(_data);

  dynamic operator [](String key) => _data[key];
  dynamic get(String key) => _data[key];
}
