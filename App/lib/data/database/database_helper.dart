import 'package:agrhi/data/database/database_schema.dart';
import 'package:agrhi/data/database/queries/farm_queries.dart';
import 'package:agrhi/services/session_coordinator.dart';
import 'package:flutter/foundation.dart';
// lib/data/database/database_helper.dart
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart';
import 'package:path/path.dart';
import 'package:uuid/uuid.dart';
import 'dart:io';
import 'dart:async';
import 'dart:convert';
import 'package:agrhi/data/database/database_migrations.dart';

class DatabaseHelper {
  static final DatabaseHelper instance = DatabaseHelper._init();
  static Database? _database;
  static Future<Database>? _opening;

  DatabaseHelper._init() : _providedDatabase = null;
  DatabaseHelper.forDatabase(Database database) : _providedDatabase = database;
  final Database? _providedDatabase;

  Future<Database> get database async {
    if (_providedDatabase != null) return _providedDatabase;
    if (_database?.isOpen ?? false) return _database!;
    // Share one open/migration among callers; a failure can be retried.
    return _opening ??= _openOnce();
  }

  Future<Database> _openOnce() async {
    try {
      return _database = await _initDB('agrhi_offline.db');
    } finally {
      _opening = null;
    }
  }

  Future<Database> _initDB(String filePath) async {
    final dbPath = await getDatabasesPath();
    final path = join(dbPath, filePath);
    debugPrint('DB path: $path');

    final db = await openDatabase(
      path,
      version: DatabaseMigrations.version,
      onConfigure: (db) async {
        await db.execute('PRAGMA foreign_keys = ON');
        final res = await db.rawQuery('PRAGMA foreign_keys');
        debugPrint('FK enforcement: ${res.first.values.first}');
      },
      onCreate: (db, version) async {
        await DatabaseSchema.create(db);
        await DatabaseMigrations.upgrade(db, 1, version);
      },
      onUpgrade: DatabaseMigrations.upgrade,
    );

    return db;
  }

  Future<void> resetDatabase() async {
    if (_database != null) {
      await _database!.close();
      _database = null;
    }

    final dbPath = await getDatabasesPath();
    final path = join(dbPath, 'agrhi_offline.db');

    if (await databaseExists(path)) {
      await deleteDatabase(path);
    }

    // Recreate database immediately
    _database = await _initDB('agrhi_offline.db');
  }

  // ==================== REMINDER METHODS ====================

  Future<void> upsertCropReminder({
    required String cropId,
    required String plantName,
    DateTime? harvestReminderDate,
    required String notificationIds,
  }) async {
    final db = await database;

    await db.insert('cropreminders', {
      'cropid': cropId,
      'plantname': plantName,
      'harvestreminderdate': harvestReminderDate?.toIso8601String(),
      'notificationids': notificationIds,
      'createdat': DateTime.now().toIso8601String(),
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<void> deleteCropReminder(String cropId) async {
    final db = await database;
    await db.delete('cropreminders', where: 'cropid = ?', whereArgs: [cropId]);
  }

  Future<Map<String, dynamic>?> getCropReminder(String cropId) async {
    final db = await database;
    final rows = await db.query(
      'cropreminders',
      where: 'cropid = ?',
      whereArgs: [cropId],
      limit: 1,
    );

    if (rows.isEmpty) return null;
    return rows.first;
  }

  Future<List<Map<String, dynamic>>> getAllActiveCropReminders() async {
    final db = await database;

    return await db.rawQuery('''
      SELECT
        cr.cropid,
        cr.plantname,
        cr.harvestreminderdate,
        cr.notificationids,
        uc.isactive,
        uc.isdeleted
      FROM cropreminders cr
      INNER JOIN usercrops uc
        ON uc.usercropid = cr.cropid
      WHERE uc.isactive = 1
        AND uc.isdeleted = 0
      ORDER BY cr.createdat DESC
    ''');
  }

  Future<List<Map<String, dynamic>>> getAllCropReminders() async {
    final db = await database;
    return await db.query('cropreminders', orderBy: 'createdat DESC');
  }

  Future<int> getActiveCropRemindersCount() async {
    final db = await database;

    final result = await db.rawQuery('''
      SELECT COUNT(*) AS count
      FROM cropreminders cr
      INNER JOIN usercrops uc
        ON uc.usercropid = cr.cropid
      WHERE uc.isactive = 1
        AND uc.isdeleted = 0
    ''');

    return Sqflite.firstIntValue(result) ?? 0;
  }

  Future<List<Map<String, dynamic>>> getUpcomingReminders({
    int daysAhead = 7,
  }) async {
    final db = await database;

    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final end = today.add(Duration(days: daysAhead));

    return await db.rawQuery(
      '''
    SELECT
      uc.usercropid AS cropid,
      p.plantname AS plantname,
      uc.harvestdate AS harvestdate,
      'harvest_day' AS remindertype,
      CAST(
        julianday(date(uc.harvestdate)) - julianday(date(?))
        AS INTEGER
      ) AS daysuntilharvest,
      uc.harvestdate AS sortdate
    FROM usercrops uc
    LEFT JOIN plants p
      ON p.plantid = uc.plantid
    WHERE uc.isactive = 1
      AND uc.isdeleted = 0
      AND uc.harvestdate IS NOT NULL
      AND date(uc.harvestdate) >= date(?)
      AND date(uc.harvestdate) <= date(?)
    ORDER BY date(uc.harvestdate) ASC, LOWER(COALESCE(p.plantname, '')) ASC
  ''',
      [today.toIso8601String(), today.toIso8601String(), end.toIso8601String()],
    );
  }

  // ==================== SOFT DELETE METHODS ====================

  Future<Map<String, dynamic>> markFarmAsDeleted(
    String farmId,
  ) => SessionCoordinator.instance.run(() async {
    final db = await database;

    return await db.transaction((txn) async {
      final farmRows = await txn.query(
        'farms',
        where: 'farmid = ? AND isdeleted = 0',
        whereArgs: [farmId],
        limit: 1,
      );

      if (farmRows.isEmpty) {
        return {
          'success': false,
          'message': 'Farm not found or already deleted',
        };
      }

      final farm = farmRows.first;
      final wasUploaded = farm['isuploaded'] == 1;

      final activeCrops = await txn.query(
        'usercrops',
        where: 'farmid = ? AND isdeleted = 0',
        whereArgs: [farmId],
      );

      if (activeCrops.isNotEmpty) {
        return {
          'success': false,
          'message':
              'Cannot delete farm with ${activeCrops.length} active crop(s)',
          'cropCount': activeCrops.length,
        };
      }

      if (wasUploaded) {
        await txn.update(
          'farms',
          {'isdeleted': 1, 'isdirty': 1},
          where: 'farmid = ?',
          whereArgs: [farmId],
        );

        debugPrint('✅ Farm marked as deleted (will sync): $farmId');

        return {
          'success': true,
          'message': 'Farm marked for deletion',
          'type': 'soft_delete',
          'farmId': farmId,
        };
      } else {
        await txn.delete(
          'farm_soiltypes',
          where: 'farm_id = ?',
          whereArgs: [farmId],
        );
        await txn.delete(
          'farm_irrigations',
          where: 'farm_id = ?',
          whereArgs: [farmId],
        );
        await txn.delete(
          'farm_watersources',
          where: 'farm_id = ?',
          whereArgs: [farmId],
        );

        await txn.delete('farms', where: 'farmid = ?', whereArgs: [farmId]);

        debugPrint('✅ Farm hard deleted (local only): $farmId');

        return {
          'success': true,
          'message': 'Farm deleted',
          'type': 'hard_delete',
          'farmId': farmId,
        };
      }
    });
  });

  Future<Map<String, dynamic>> markCropAsDeleted(String cropId) =>
      SessionCoordinator.instance.run(() async {
        final db = await database;

        return await db.transaction((txn) async {
          final cropRows = await txn.query(
            'usercrops',
            where: 'usercropid = ? AND isdeleted = 0',
            whereArgs: [cropId],
            limit: 1,
          );

          if (cropRows.isEmpty) {
            return {
              'success': false,
              'message': 'Crop not found or already deleted',
            };
          }

          final crop = cropRows.first;
          final wasUploaded = crop['isuploaded'] == 1;

          if (wasUploaded) {
            await txn.update(
              'usercrops',
              {'isdeleted': 1, 'isdirty': 1},
              where: 'usercropid = ?',
              whereArgs: [cropId],
            );

            debugPrint('✅ Crop marked as deleted (will sync): $cropId');

            return {
              'success': true,
              'message': 'Crop marked for deletion',
              'type': 'soft_delete',
              'cropId': cropId,
            };
          } else {
            await txn.delete(
              'usercrops',
              where: 'usercropid = ?',
              whereArgs: [cropId],
            );

            debugPrint('✅ Crop hard deleted (local only): $cropId');

            return {
              'success': true,
              'message': 'Crop deleted',
              'type': 'hard_delete',
              'cropId': cropId,
            };
          }
        });
      });

  Future<List<Map<String, dynamic>>> getPendingFarmDeletions() async {
    final db = await database;
    return await db.query('farms', where: 'isdeleted = 1 AND isdirty = 1');
  }

  Future<List<Map<String, dynamic>>> getPendingCropDeletions() async {
    final db = await database;
    return await db.query('usercrops', where: 'isdeleted = 1 AND isdirty = 1');
  }

  Future<void> cleanupDeletedFarm(String farmId) async {
    final db = await database;

    await db.transaction((txn) async {
      await txn.delete(
        'farm_soiltypes',
        where: 'farm_id = ?',
        whereArgs: [farmId],
      );
      await txn.delete(
        'farm_irrigations',
        where: 'farm_id = ?',
        whereArgs: [farmId],
      );
      await txn.delete(
        'farm_watersources',
        where: 'farm_id = ?',
        whereArgs: [farmId],
      );
      await txn.delete('farms', where: 'farmid = ?', whereArgs: [farmId]);
    });

    debugPrint('✅ Cleaned up deleted farm: $farmId');
  }

  Future<void> cleanupDeletedCrop(String cropId) async {
    final db = await database;
    await db.delete('usercrops', where: 'usercropid = ?', whereArgs: [cropId]);
    debugPrint('✅ Cleaned up deleted crop: $cropId');
  }

  // ==================== JUNCTION TABLE METHODS ====================

  Future<String> upsertFarmWithRelations({
    required double farmSize,
    required String surveyNumber,
    required List<String> soilTypeIds,
    required List<String> irrigationIds,
    required List<String> waterSrcIds,
    String? farmId,
  }) => SessionCoordinator.instance.run(() async {
    final db = await database;

    final id = farmId ?? const Uuid().v4();
    final now = DateTime.now().toIso8601String();

    return await db.transaction((txn) async {
      final existingFarm = await txn.query(
        'farms',
        where: 'farmid = ?',
        whereArgs: [id],
        limit: 1,
      );

      final isUpdate = existingFarm.isNotEmpty;
      final wasUploaded = isUpdate
          ? (existingFarm.first['isuploaded'] == 1)
          : false;

      final farmData = {
        'farmid': id,
        'farmsize': farmSize,
        'surveynumber': surveyNumber,
        'createdat': isUpdate ? existingFarm.first['createdat'] : now,
        'isuploaded': wasUploaded ? 1 : 0,
        'isdirty': 1,
        'isdeleted': 0,
      };

      if (isUpdate) {
        await txn.update(
          'farms',
          farmData,
          where: 'farmid = ?',
          whereArgs: [id],
        );
      } else {
        await txn.insert('farms', farmData);
      }

      await txn.delete('farm_soiltypes', where: 'farm_id = ?', whereArgs: [id]);
      await txn.delete(
        'farm_irrigations',
        where: 'farm_id = ?',
        whereArgs: [id],
      );
      await txn.delete(
        'farm_watersources',
        where: 'farm_id = ?',
        whereArgs: [id],
      );

      for (final soilTypeId in soilTypeIds) {
        await txn.insert('farm_soiltypes', {
          'farm_id': id,
          'soil_type_id': soilTypeId,
        });
      }

      for (final irrigationId in irrigationIds) {
        await txn.insert('farm_irrigations', {
          'farm_id': id,
          'irrigation_id': irrigationId,
        });
      }

      for (final waterSrcId in waterSrcIds) {
        await txn.insert('farm_watersources', {
          'farm_id': id,
          'water_src_id': waterSrcId,
        });
      }

      return id;
    });
  });

  Future<List<Map<String, dynamic>>> getAllFarmsWithRelations() async =>
      FarmQueries.getAllWithRelations(await database);

  Future<Map<String, dynamic>?> getFarmWithRelations(String farmId) async =>
      (await database).transaction(
        (txn) => FarmQueries.getWithRelations(txn, farmId),
      );

  // ==================== FARMS DATABASE OPERATIONS ====================

  Future<String> upsertCrop({
    required String farmId,
    required String plantId,
    required String plantingDate,
    String? harvestDate,
    double? duration,
    required double fieldSize,
    required String soilTypeId,
    required String status,
    int isActive = 1,
    String? cropId,
  }) => SessionCoordinator.instance.run(() async {
    final db = await database;
    final id = cropId ?? const Uuid().v4();
    await db.transaction((txn) async {
      Map<String, Object?>? existing;
      if (cropId != null) {
        final rows = await txn.query(
          'usercrops',
          columns: ['createdat', 'isuploaded'],
          where: 'usercropid = ?',
          whereArgs: [id],
          limit: 1,
        );
        if (rows.isNotEmpty) existing = rows.first;
      }

      await txn.insert('usercrops', {
        'usercropid': id,
        'farmid': farmId,
        'plantid': plantId,
        'plantingdate': plantingDate,
        'harvestdate': harvestDate,
        'fieldsize': fieldSize,
        'soiltypeid': soilTypeId,
        'status': status,
        'isactive': isActive,
        'createdat': existing?['createdat'] ?? DateTime.now().toIso8601String(),
        'isuploaded': existing?['isuploaded'] ?? 0,
        'isdirty': 1,
        'isdeleted': 0,
      }, conflictAlgorithm: ConflictAlgorithm.replace);
    });

    return id;
  });

  Future<bool> hasFarms() async => FarmQueries.hasFarms(await database);

  Future<List<Map<String, dynamic>>> getAllFarms() async {
    final db = await database;
    return await db.rawQuery('''
      SELECT f.*
      FROM farms f
      WHERE f.isdeleted = 0
      ORDER BY f.createdat DESC
    ''');
  }

  Future<List<Map<String, dynamic>>> getAllCrops() async {
    final db = await database;
    return await db.rawQuery('''
      SELECT
        uc.*,
        p.plantname as plant_name,
        ct.name as crop_type,
        f.surveynumber as survey_number,
        st.name as soil_type
      FROM usercrops uc
      LEFT JOIN plants p ON uc.plantid = p.plantid
      LEFT JOIN croptypes ct ON p.croptypeid = ct.croptypeid
      LEFT JOIN farms f ON uc.farmid = f.farmid
      LEFT JOIN soiltypes st ON uc.soiltypeid = st.soiltypeid
      WHERE uc.isdeleted = 0
      ORDER BY uc.createdat DESC
    ''');
  }

  Future<List<Map<String, dynamic>>> getPendingFarms() async {
    final db = await database;
    return await db.query(
      'farms',
      where: '(isdirty = 1 OR isuploaded = 0) AND isdeleted = 0',
      orderBy: 'createdat DESC',
    );
  }

  Future<List<Map<String, dynamic>>> getPendingCrops() async {
    final db = await database;
    return await db.query(
      'usercrops',
      where: '(isdirty = 1 OR isuploaded = 0) AND isdeleted = 0',
      orderBy: 'createdat DESC',
    );
  }

  Future<bool> acknowledgeFarmUpload(Map<String, dynamic> submitted) async {
    final db = await database;
    return db.transaction((txn) async {
      final id = submitted['farmid'] as String;
      final current = await FarmQueries.getWithRelations(txn, id);
      final unchanged =
          current != null && jsonEncode(current) == jsonEncode(submitted);
      await txn.update(
        'farms',
        {'isuploaded': 1, if (unchanged) 'isdirty': 0},
        where: 'farmid = ?',
        whereArgs: [id],
      );
      return unchanged;
    });
  }

  Future<bool> acknowledgeCropUpload(Map<String, dynamic> submitted) async {
    final db = await database;
    return db.transaction((txn) async {
      final id = submitted['usercropid'];
      final rows = await txn.query(
        'usercrops',
        where: 'usercropid = ?',
        whereArgs: [id],
      );
      final unchanged = rows.isNotEmpty && mapEquals(rows.single, submitted);
      await txn.update(
        'usercrops',
        {'isuploaded': 1, if (unchanged) 'isdirty': 0},
        where: 'usercropid = ?',
        whereArgs: [id],
      );
      return unchanged;
    });
  }

  // ==================== HELPER METHODS ====================

  String _s(dynamic v) => (v ?? '').toString().trim();

  String _firstNonEmpty(Map rec, List<String> keys) {
    for (final k in keys) {
      final val = rec[k];
      if (val != null && _s(val).isNotEmpty) return _s(val);
    }
    return '';
  }

  Future<void> _upsert(
    DatabaseExecutor db,
    String table,
    Map<String, Object?> row,
    String pk,
  ) async {
    final cols = row.keys.toList();
    final placeholders = List.filled(cols.length, '?').join(', ');
    final assignments = cols
        .where((c) => c != pk)
        .map((c) => '$c = excluded.$c')
        .join(', ');

    final sql =
        '''
      INSERT INTO $table (${cols.join(', ')})
      VALUES ($placeholders)
      ON CONFLICT($pk) DO UPDATE SET $assignments
    ''';

    await db.rawInsert(sql, cols.map((c) => row[c]).toList());
  }

  Future<void> _reconcileSnapshot({
    required String table,
    required String pk,
    required List<Map<String, Object?>> rows,
  }) async {
    final db = await database;
    await db.transaction((txn) async {
      final serverIds = <String>{};

      for (final row in rows) {
        final id = (row[pk] ?? '').toString();
        if (id.isEmpty) continue;
        await _upsert(txn, table, row, pk);
        serverIds.add(id);
      }

      if (serverIds.isEmpty) {
        final n = await txn.delete(table);
        debugPrint('🗑️ snapshot cleared $table: $n rows');
      } else {
        final qs = List.filled(serverIds.length, '?').join(', ');
        final n = await txn.delete(
          table,
          where: '$pk NOT IN ($qs)',
          whereArgs: serverIds.toList(),
        );
        if (n > 0) debugPrint('🧹 snapshot pruned $table: $n stale rows');
      }
    });
  }

  // ==================== IMAGE & ANALYSIS OPS ====================

  String _normalizeLabel(String label) => label.replaceAll('_', ' ').trim();

  Future<String?> findDiseaseIdByLabel(String label) async {
    final db = await database;
    final norm = _normalizeLabel(label);
    final rows = await db.query(
      'diseases',
      columns: ['diseaseid'],
      where: 'LOWER(name) = LOWER(?)',
      whereArgs: [norm],
      limit: 1,
    );
    return rows.isNotEmpty ? rows.first['diseaseid'] as String : null;
  }

  Future<String> saveDetectionUsingCatalog({
    required String userId,
    required String plantId,
    required String detectedLabel,
    required double confidence,
    required String localImagePath,
  }) => SessionCoordinator.instance.run(() async {
    final db = await database;
    final diseaseId = await findDiseaseIdByLabel(detectedLabel);

    if (diseaseId == null) {
      throw StateError('Unknown disease label: $detectedLabel');
    }

    final imageId = const Uuid().v4();

    String finalImagePath = localImagePath;
    try {
      final plantRows = await db.query(
        'plants',
        columns: ['plantname'],
        where: 'plantid = ?',
        whereArgs: [plantId],
        limit: 1,
      );
      final plantName = plantRows.isNotEmpty
          ? (plantRows.first['plantname'] as String)
          : 'plant';

      String sanitize(String s) =>
          s.replaceAll(RegExp(r'[^\w]'), '_').toLowerCase();

      final appDir = await getApplicationDocumentsDirectory();
      final imagesDir = Directory('${appDir.path}/disease_images');
      if (!await imagesDir.exists()) {
        await imagesDir.create(recursive: true);
      }

      final newFileName =
          '${sanitize(plantName)}_${sanitize(detectedLabel)}_$imageId.jpg';
      final newPath = '${imagesDir.path}/$newFileName';

      await File(localImagePath).copy(newPath);
      await File(localImagePath).delete();
      finalImagePath = newPath;
    } catch (e) {
      debugPrint('⚠️ Image rename failed (using original): $e');
    }

    return await db.transaction((txn) async {
      await txn.insert('images', {
        'image_id': imageId,
        'local_path': finalImagePath,
        'server_image_url': null,
        'is_uploaded': 0,
        'created_at': DateTime.now().toIso8601String(),
      });

      final analysisId = const Uuid().v4();
      await txn.insert('disease_analysis_results', {
        'id': analysisId,
        'user_id': userId,
        'plant_id': plantId,
        'image_id': imageId,
        'disease_id': diseaseId,
        'confidence': confidence,
        'created_at': DateTime.now().toIso8601String(),
        'is_uploaded': 0,
        'is_dirty': 1,
      });

      return analysisId;
    });
  });

  // ==================== QUERIES ====================

  Future<List<Map<String, dynamic>>> getPendingAnalysisImages({
    int? limit,
  }) async {
    final db = await database;
    return db.query(
      'images',
      where: """
        local_path IS NOT NULL AND local_path != ''
        AND (is_uploaded = 0 OR server_image_url IS NULL
             OR server_image_url = '/uploads/images/pending')
      """,
      limit: limit,
    );
  }

  Future<List<Map<String, dynamic>>> getPendingAnalyses() async {
    final db = await database;
    return await db.rawQuery('''
      SELECT
        dar.*,
        d.name as disease_name,
        d.severity,
        i.local_path,
        p.plantname as plant_name,
        GROUP_CONCAT(r.remedy, '|||') as remedies,
        GROUP_CONCAT(r.prevention, '|||') as preventions
      FROM disease_analysis_results dar
      LEFT JOIN diseases d ON dar.disease_id = d.diseaseid
      LEFT JOIN images i ON dar.image_id = i.image_id
      LEFT JOIN plants p ON dar.plant_id = p.plantid
      LEFT JOIN diseaseremedies dr ON d.diseaseid = dr.diseaseid
      LEFT JOIN remedies r ON dr.remedyid = r.remedyid
      WHERE dar.is_dirty = 1 OR dar.is_uploaded = 0
      GROUP BY dar.id
      ORDER BY dar.created_at DESC
    ''');
  }

  Future<List<Map<String, dynamic>>> getUserAnalysesPaginated(
    String userId, {
    int limit = 10,
    int offset = 0,
    String search = '',
  }) async {
    final db = await database;

    return await db.rawQuery(
      '''
    SELECT
      dar.id,
      dar.user_id,
      dar.plant_id,
      dar.image_id,
      dar.disease_id,
      dar.confidence,
      dar.created_at,
      d.name as disease_name,
      d.severity,
      i.local_path,
      i.server_image_url,
      p.plantname as plant_name,
      GROUP_CONCAT(r.remedy, '|||') as remedies,
      GROUP_CONCAT(r.prevention, '|||') as preventions
    FROM disease_analysis_results dar
    LEFT JOIN diseases d ON dar.disease_id = d.diseaseid
    LEFT JOIN images i ON dar.image_id = i.image_id
    LEFT JOIN plants p ON dar.plant_id = p.plantid
    LEFT JOIN diseaseremedies dr ON d.diseaseid = dr.diseaseid
    LEFT JOIN remedies r ON dr.remedyid = r.remedyid
    WHERE dar.user_id = ?
      AND (? = ''
        OR instr(lower(COALESCE(p.plantname, 'Unknown Plant')), ?) > 0
        OR instr(lower(replace(COALESCE(d.name, 'Unknown Disease'), '_', ' ')), ?) > 0
        OR instr(lower(COALESCE(d.severity, 'Unknown')), ?) > 0)
    GROUP BY dar.id
    ORDER BY dar.created_at DESC, dar.id DESC
    LIMIT ? OFFSET ?
    ''',
      [userId, search, search, search, search, limit, offset],
    );
  }

  Future<void> markAsUploaded(String analysisId, String? serverImageUrl) async {
    final db = await database;
    await db.update(
      'disease_analysis_results',
      {'is_uploaded': 1, 'is_dirty': 0},
      where: 'id = ?',
      whereArgs: [analysisId],
    );

    if (serverImageUrl != null) {
      await db.update(
        'images',
        {'server_image_url': serverImageUrl, 'is_uploaded': 1},
        where:
            'image_id = (SELECT image_id FROM disease_analysis_results WHERE id = ?)',
        whereArgs: [analysisId],
      );
    }
  }

  // ==================== CATALOG SYNC ====================

  Future<List<Map<String, dynamic>>> getReferenceTableVersions() async {
    final db = await database;
    return await db.query('reference_table_versions');
  }

  Future<void> updateTableVersion(String tableName, String updatedAt) async {
    final db = await database;
    await db.update(
      'reference_table_versions',
      {'updated_at': updatedAt},
      where: 'ref_table_name = ?',
      whereArgs: [tableName],
    );
  }

  // ==================== CATALOG SYNC METHODS ====================

  Future<void> syncDiseases(List<dynamic> rows) async {
    final mapped = <Map<String, Object?>>[];
    int skip = 0;

    for (final item in rows) {
      if (item is! Map) {
        skip++;
        continue;
      }

      final rec = item;
      final id = _s(rec['diseaseid'] ?? rec['disease_id']);
      final name = _s(rec['name']);

      if (id.isEmpty || name.isEmpty) {
        skip++;
        continue;
      }

      mapped.add({
        'diseaseid': id,
        'name': name,
        'severity': _s(rec['severity']).isEmpty
            ? 'Unknown'
            : _s(rec['severity']),
      });
    }

    await _reconcileSnapshot(table: 'diseases', pk: 'diseaseid', rows: mapped);
    debugPrint('✅ diseases reconcile: kept=${mapped.length}, skipped=$skip');
  }

  Future<void> syncRemedies(List<dynamic> rows) async {
    final mapped = <Map<String, Object?>>[];
    int skip = 0;

    for (final item in rows) {
      if (item is! Map) {
        skip++;
        continue;
      }

      final rec = item;
      final id = _s(rec['remedyid'] ?? rec['remedy_id']);
      final remedy = _s(rec['remedy']);

      if (id.isEmpty || remedy.isEmpty) {
        skip++;
        continue;
      }

      mapped.add({
        'remedyid': id,
        'remedy': remedy,
        'prevention': _s(rec['prevention']),
      });
    }

    await _reconcileSnapshot(table: 'remedies', pk: 'remedyid', rows: mapped);
    debugPrint('✅ remedies reconcile: kept=${mapped.length}, skipped=$skip');
  }

  Future<void> syncPlants(List<dynamic> rows) async {
    final mapped = <Map<String, Object?>>[];
    int skip = 0;

    for (final item in rows) {
      if (item is! Map) {
        skip++;
        continue;
      }

      final rec = item;
      final plantId = _firstNonEmpty(rec, [
        'plantid',
        'plant_id',
        'id',
        'uuid',
        'plantId',
      ]);
      final plantName = _firstNonEmpty(rec, [
        'plantname',
        'plant_name',
        'name',
        'title',
        'label',
      ]);
      final cropType = _firstNonEmpty(rec, [
        'croptypeid',
        'crop_type_id',
        'cropTypeId',
        'crop_type',
        'cropType',
      ]);
      final waterReq = _firstNonEmpty(rec, [
        'waterrequirement',
        'water_requirement',
        'waterRequirement',
        'water',
        'water_req',
      ]);

      if (plantId.isEmpty || plantName.isEmpty || cropType.isEmpty) {
        skip++;
        continue;
      }

      mapped.add({
        'plantid': plantId,
        'plantname': plantName,
        'croptypeid': cropType,
        'waterrequirement': waterReq.isEmpty ? 'Medium' : waterReq,
      });
    }

    await _reconcileSnapshot(table: 'plants', pk: 'plantid', rows: mapped);
    debugPrint('✅ plants reconcile: kept=${mapped.length}, skipped=$skip');
  }

  Future<void> syncSoilTypes(List<dynamic> rows) async {
    final mapped = <Map<String, Object?>>[];
    int skip = 0;

    for (final item in rows) {
      if (item is! Map) {
        skip++;
        continue;
      }

      final rec = item;
      final id = _s(rec['soiltypeid'] ?? rec['soil_type_id']);
      final name = _s(rec['name']);

      if (id.isEmpty || name.isEmpty) {
        skip++;
        continue;
      }

      mapped.add({'soiltypeid': id, 'name': name});
    }

    await _reconcileSnapshot(
      table: 'soiltypes',
      pk: 'soiltypeid',
      rows: mapped,
    );
    debugPrint('✅ soil_types reconcile: kept=${mapped.length}, skipped=$skip');
  }

  Future<void> syncCropTypes(List<dynamic> rows) async {
    final mapped = <Map<String, Object?>>[];
    int skip = 0;

    for (final item in rows) {
      if (item is! Map) {
        skip++;
        continue;
      }

      final rec = item;
      final id = _s(rec['croptypeid'] ?? rec['crop_type_id']);
      final name = _s(rec['name']);

      if (id.isEmpty || name.isEmpty) {
        skip++;
        continue;
      }

      mapped.add({'croptypeid': id, 'name': name});
    }

    await _reconcileSnapshot(
      table: 'croptypes',
      pk: 'croptypeid',
      rows: mapped,
    );
    debugPrint('✅ crop_types reconcile: kept=${mapped.length}, skipped=$skip');
  }

  Future<void> syncWaterSources(List<dynamic> rows) async {
    final mapped = <Map<String, Object?>>[];
    int skip = 0;

    for (final item in rows) {
      if (item is! Map) {
        skip++;
        continue;
      }

      final rec = item;
      final id = _s(rec['watersrcid'] ?? rec['water_src_id']);
      final src = _s(rec['source']);

      if (id.isEmpty || src.isEmpty) {
        skip++;
        continue;
      }

      mapped.add({'watersrcid': id, 'source': src});
    }

    await _reconcileSnapshot(table: 'watersrc', pk: 'watersrcid', rows: mapped);
    debugPrint('✅ water_src reconcile: kept=${mapped.length}, skipped=$skip');
  }

  Future<void> syncIrrigationMethods(List<dynamic> rows) async {
    final mapped = <Map<String, Object?>>[];
    int skip = 0;

    for (final item in rows) {
      if (item is! Map) {
        skip++;
        continue;
      }

      final rec = item;
      final id = _s(rec['irrigationid'] ?? rec['irrigation_id']);
      final name = _s(rec['methodname'] ?? rec['method_name']);

      if (id.isEmpty || name.isEmpty) {
        skip++;
        continue;
      }

      mapped.add({'irrigationid': id, 'methodname': name});
    }

    await _reconcileSnapshot(
      table: 'irrigationmethod',
      pk: 'irrigationid',
      rows: mapped,
    );

    debugPrint(
      '✅ irrigation_method reconcile: kept=${mapped.length}, skipped=$skip',
    );
  }

  Future<void> syncDiseasesPlants(List<dynamic> rows) async {
    final db = await database;

    final diseases = await db.query('diseases', columns: ['diseaseid']);
    final plants = await db.query('plants', columns: ['plantid']);

    final validDiseases = diseases.map((d) => d['diseaseid'] as String).toSet();
    final validPlants = plants.map((p) => p['plantid'] as String).toSet();

    int ok = 0, skip = 0, fkMiss = 0;

    await db.transaction((txn) async {
      await txn.delete('diseasesplants');

      final batch = txn.batch();

      for (final item in rows) {
        if (item is! Map) {
          skip++;
          continue;
        }

        final rec = item;
        final diseaseId = _firstNonEmpty(rec, [
          'diseaseid',
          'disease_id',
          'diseaseId',
          'disease_uuid',
          'disease',
        ]);
        final plantId = _firstNonEmpty(rec, [
          'plantid',
          'plant_id',
          'plantId',
          'plant_uuid',
          'plant',
        ]);

        if (diseaseId.isEmpty || plantId.isEmpty) {
          skip++;
          continue;
        }

        if (!validDiseases.contains(diseaseId) ||
            !validPlants.contains(plantId)) {
          fkMiss++;
          continue;
        }

        batch.insert('diseasesplants', {
          'diseaseid': diseaseId,
          'plantid': plantId,
        });
        ok++;
      }

      await batch.commit(noResult: true);
    });

    debugPrint(
      '✅ diseases_plants inserted=$ok, skipped=$skip, fkMissing=$fkMiss',
    );
  }

  Future<void> syncDiseaseRemedy(List<dynamic> rows) async {
    final db = await database;

    final diseases = await db.query('diseases', columns: ['diseaseid']);
    final remedies = await db.query('remedies', columns: ['remedyid']);

    final validDiseases = diseases.map((d) => d['diseaseid'] as String).toSet();
    final validRemedies = remedies.map((r) => r['remedyid'] as String).toSet();

    int ok = 0, skip = 0, fkMiss = 0;

    await db.transaction((txn) async {
      await txn.delete('diseaseremedies');

      final batch = txn.batch();

      for (final item in rows) {
        if (item is! Map) {
          skip++;
          continue;
        }

        final rec = item;
        final diseaseId = _firstNonEmpty(rec, [
          'diseaseid',
          'disease_id',
          'diseaseId',
          'disease_uuid',
          'disease',
        ]);
        final remedyId = _firstNonEmpty(rec, [
          'remedyid',
          'remedy_id',
          'remedyId',
          'remedy_uuid',
          'remedy',
        ]);

        if (diseaseId.isEmpty || remedyId.isEmpty) {
          skip++;
          continue;
        }

        if (!validDiseases.contains(diseaseId) ||
            !validRemedies.contains(remedyId)) {
          fkMiss++;
          continue;
        }

        batch.insert('diseaseremedies', {
          'diseaseid': diseaseId,
          'remedyid': remedyId,
        });
        ok++;
      }

      await batch.commit(noResult: true);
    });

    debugPrint(
      '✅ disease_remedy inserted=$ok, skipped=$skip, fkMissing=$fkMiss',
    );
  }

  // ==================== UTILITIES ====================

  Future<Map<String, dynamic>> getSyncStatus() async {
    final pending = await getPendingAnalyses();
    final pendingFarms = await getPendingFarms();
    final pendingCrops = await getPendingCrops();
    final stats = await getDatabaseStats();

    return {
      'pendingCount': pending.length,
      'pendingFarms': pendingFarms.length,
      'pendingCrops': pendingCrops.length,
      'totalAnalyses': stats['analyses'],
      'totalImages': stats['images'],
      'totalFarms': stats['farms'],
      'totalCrops': stats['crops'],
    };
  }

  Future<Map<String, int>> getDatabaseStats() async {
    final db = await database;

    final analysisCount =
        Sqflite.firstIntValue(
          await db.rawQuery('SELECT COUNT(*) FROM disease_analysis_results'),
        ) ??
        0;

    final imagesCount =
        Sqflite.firstIntValue(
          await db.rawQuery('SELECT COUNT(*) FROM images'),
        ) ??
        0;

    final cropsCount =
        Sqflite.firstIntValue(
          await db.rawQuery(
            'SELECT COUNT(*) FROM usercrops WHERE isactive = 1 AND isdeleted = 0',
          ),
        ) ??
        0;

    final farmsCount =
        Sqflite.firstIntValue(
          await db.rawQuery('SELECT COUNT(*) FROM farms WHERE isdeleted = 0'),
        ) ??
        0;

    final diseasesCount =
        Sqflite.firstIntValue(
          await db.rawQuery('SELECT COUNT(*) FROM diseases'),
        ) ??
        0;

    return {
      'analyses': analysisCount,
      'images': imagesCount,
      'crops': cropsCount,
      'farms': farmsCount,
      'diseases': diseasesCount,
    };
  }

  Future<void> close() async {
    final db = await database;
    await db.close();
  }

  Future<String?> findPlantIdByName(String plantName) async {
    final db = await database;
    final rows = await db.query(
      'plants',
      columns: ['plantid'],
      where: 'LOWER(plantname) = LOWER(?)',
      whereArgs: [plantName.trim()],
      limit: 1,
    );
    return rows.isNotEmpty ? rows.first['plantid'] as String : null;
  }

  Future<String> saveDetectionUsingCatalogByPlantName({
    required String userId,
    required String plantName,
    required String detectedLabel,
    required double confidence,
    required String localImagePath,
  }) async {
    final plantId = await findPlantIdByName(plantName);
    if (plantId == null) throw StateError('Unknown plant name: $plantName');

    return await saveDetectionUsingCatalog(
      userId: userId,
      plantId: plantId,
      detectedLabel: detectedLabel,
      confidence: confidence,
      localImagePath: localImagePath,
    );
  }

  Future<List<Map<String, dynamic>>> getAllSoilTypes() async {
    final db = await database;
    return await db.query('soiltypes');
  }

  Future<List<Map<String, dynamic>>> getAllIrrigationTypes() async {
    final db = await database;
    return await db.query('irrigationmethod');
  }

  Future<List<Map<String, dynamic>>> getAllWaterSources() async {
    final db = await database;
    return await db.query('watersrc');
  }

  Future<List<Map<String, dynamic>>> getAllPlants() async {
    final db = await database;
    return await db.query('plants');
  }

  Future<List<Map<String, dynamic>>> getCropsByFarmId(String farmId) async {
    final db = await database;
    return await db.rawQuery(
      '''
      SELECT
        uc.*,
        p.plantname as plantname,
        ct.name as croptype,
        st.name as soiltype
      FROM usercrops uc
      LEFT JOIN plants p ON uc.plantid = p.plantid
      LEFT JOIN croptypes ct ON p.croptypeid = ct.croptypeid
      LEFT JOIN soiltypes st ON uc.soiltypeid = st.soiltypeid
      WHERE uc.farmid = ? AND uc.isdeleted = 0
      ORDER BY uc.createdat DESC
      ''',
      [farmId],
    );
  }

  Future<void> updateCropActiveStatus({
    required String cropId,
    required int isActive,
    String? status,
  }) => SessionCoordinator.instance.run(() async {
    final db = await database;

    final data = <String, dynamic>{
      'isactive': isActive,
      'isdirty': 1,
      'isuploaded': 0,
    };

    if (status != null) {
      data['status'] = status;
    }

    await db.update(
      'usercrops',
      data,
      where: 'usercropid = ?',
      whereArgs: [cropId],
    );
  });

  Future<int> autoDeactivateExpiredCrops() async {
    final db = await database;

    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);

    final activeCrops = await db.query(
      'usercrops',
      where:
          'isactive = 1 AND isdeleted = 0 AND harvestdate IS NOT NULL AND TRIM(harvestdate) != ?',
      whereArgs: [''],
    );

    int updatedCount = 0;

    for (final crop in activeCrops) {
      final harvestRaw = crop['harvestdate']?.toString();
      if (harvestRaw == null || harvestRaw.trim().isEmpty) continue;

      final parsed = DateTime.tryParse(harvestRaw);
      if (parsed == null) continue;

      final harvestDate = DateTime(parsed.year, parsed.month, parsed.day);

      if (harvestDate.isBefore(today)) {
        await db.update(
          'usercrops',
          {'isactive': 0, 'status': 'Harvested', 'isdirty': 1, 'isuploaded': 0},
          where: 'usercropid = ?',
          whereArgs: [crop['usercropid']],
        );
        updatedCount++;
      }
    }

    return updatedCount;
  }

  Future<Map<String, dynamic>?> getCropById(String cropId) async {
    final db = await database;

    final rows = await db.query(
      'usercrops',
      where: 'usercropid = ? AND isdeleted = 0',
      whereArgs: [cropId],
      limit: 1,
    );

    if (rows.isEmpty) return null;
    return rows.first;
  }

  Future<bool> canActivateCrop(String cropId) async {
    final crop = await getCropById(cropId);
    if (crop == null) return false;

    final harvestRaw = crop['harvestdate']?.toString();
    if (harvestRaw == null || harvestRaw.trim().isEmpty) return false;

    final parsed = DateTime.tryParse(harvestRaw);
    if (parsed == null) return false;

    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final harvestDate = DateTime(parsed.year, parsed.month, parsed.day);

    return !harvestDate.isBefore(today);
  }

  Future<void> cacheSubsidies(List<Map<String, dynamic>> subsidies) async {
    final db = await database;
    await db.transaction((txn) async {
      await txn.delete('subsidies_cache');
      final cachedAt = DateTime.now().toIso8601String();
      final batch = txn.batch();
      for (final subsidy in subsidies) {
        batch.insert('subsidies_cache', {
          'id': subsidy['id'],
          'title': subsidy['title'],
          'description': subsidy['description'],
          'link': subsidy['link'],
          'state_name': subsidy['state_name'],
          'application_closes_on': subsidy['application_closes_on'],
          'cached_at': cachedAt,
        }, conflictAlgorithm: ConflictAlgorithm.replace);
      }
      await batch.commit(noResult: true);
    });
  }

  Future<List<Map<String, dynamic>>> getCachedSubsidies() async {
    final db = await database;
    return await db.query('subsidies_cache', orderBy: 'title ASC');
  }
}
