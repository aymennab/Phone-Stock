import 'dart:convert';

import 'package:drift/drift.dart';

import '../../../core/database/app_database.dart';

class ActivityItem {
  const ActivityItem({
    required this.id,
    required this.storeId,
    required this.userId,
    required this.entityType,
    required this.entityId,
    required this.eventType,
    required this.metadata,
    required this.createdAt,
  });
  final String id;
  final String storeId;
  final String userId;
  final String entityType;
  final String entityId;
  final String eventType;
  final Map<String, Object?> metadata;
  final DateTime createdAt;
}

class ActivityRepository {
  ActivityRepository(this._db);
  final AppDatabase _db;

  Future<List<ActivityItem>> list(String storeId, {int limit = 100}) async {
    final rows =
        await (_db.select(_db.activityLogs)
              ..where((a) => a.storeId.equals(storeId))
              ..orderBy([(a) => OrderingTerm.desc(a.createdAt)])
              ..limit(limit))
            .get();
    return rows.map((row) {
      Object? decoded;
      try {
        decoded = jsonDecode(row.metadata);
      } catch (_) {
        decoded = <String, Object?>{};
      }
      return ActivityItem(
        id: row.id,
        storeId: row.storeId,
        userId: row.userId,
        entityType: row.entityType,
        entityId: row.entityId,
        eventType: row.eventType,
        metadata: decoded is Map
            ? Map<String, Object?>.from(decoded)
            : <String, Object?>{},
        createdAt: row.createdAt,
      );
    }).toList();
  }
}
