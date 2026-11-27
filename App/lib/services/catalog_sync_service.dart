import 'dart:convert';

import 'package:agrhi/core/utils/constants.dart';
import 'package:agrhi/data/database/database_helper.dart';
import 'package:agrhi/services/session_coordinator.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

/// Fetches catalog snapshots and applies them through the local database API.
class CatalogSyncService {
  CatalogSyncService(this._database);

  static final instance = CatalogSyncService(DatabaseHelper.instance);
  final DatabaseHelper _database;

  static String get _baseUrl => AppConstants.baseUrl;

  static final Map<String, String> _tableEndpointMap = Map.unmodifiable({
    'diseases': '$_baseUrl/diseaseRemedies/diseases',
    'remedies': '$_baseUrl/diseaseRemedies/remedies',
    'plants': '$_baseUrl/farmcrop/masters/plants',
    'soil_types': '$_baseUrl/farmcrop/masters/soiltypes',
    'crop_types': '$_baseUrl/farmcrop/masters/croptypes',
    'water_src': '$_baseUrl/farmcrop/masters/watersources',
    'irrigation_method': '$_baseUrl/farmcrop/masters/irrigations',
    'diseases_plants': '$_baseUrl/diseaseRemedies/disease-plants',
    'disease_remedy': '$_baseUrl/diseaseRemedies/disease-remedies',
  });

  final _versionRequests = <String, Future<Map<String, String>>>{};

  Future<Map<String, String>> fetchServerTableVersions(String accessToken) {
    return _versionRequests[accessToken] ??=
        _fetchServerTableVersions(accessToken).whenComplete(() {
          _versionRequests.remove(accessToken);
        });
  }

  Future<Map<String, String>> _fetchServerTableVersions(
    String accessToken,
  ) async {
    try {
      final response = await http
          .get(
            Uri.parse('$_baseUrl/users/rtv'),
            headers: {'Authorization': 'Bearer $accessToken'},
          )
          .timeout(const Duration(seconds: 10));

      debugPrint('📡 rtv: ${response.statusCode}');

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        if (data is! List) return {};
        final serverVersions = <String, String>{};
        for (final row in data) {
          if (row case {
            'ref_table_name': final String tableName,
            'updated_at': final String updatedAt,
          }) {
            serverVersions[tableName] = updatedAt;
          } else {
            return {};
          }
        }

        debugPrint('🧾 rtv tables: ${serverVersions.length}');
        return serverVersions;
      }

      return {};
    } catch (e) {
      debugPrint('❌ rtv error: $e');
      return {};
    }
  }

  Future<Map<String, bool>> _compareVersions(
    Map<String, String> serverVersions,
  ) async {
    try {
      final localVersions = await _database.getReferenceTableVersions();
      final needsUpdate = <String, bool>{};

      for (var local in localVersions) {
        final tableName = local['ref_table_name'] as String;
        final localTime = DateTime.parse(local['updated_at'] as String);
        final serverTimeStr =
            serverVersions[tableName] ?? '2000-01-01T00:00:00Z';
        final serverTime = DateTime.parse(serverTimeStr);
        final need = serverTime.isAfter(localTime);

        needsUpdate[tableName] = need;
        debugPrint(
          '${need ? '⬇️' : '✅'} $tableName (local: $localTime, server: $serverTime)',
        );
      }

      return needsUpdate;
    } catch (e) {
      debugPrint('❌ version compare error: $e');
      return {};
    }
  }

  List<dynamic> _extractRecords(dynamic data) {
    try {
      if (data is List) return data;

      if (data is Map<String, dynamic>) {
        if (data.containsKey('data') && data['data'] is List) {
          return data['data'];
        }
        if (data.containsKey('records') && data['records'] is List) {
          return data['records'];
        }
        return data.values.toList();
      }

      return [];
    } catch (_) {
      return [];
    }
  }

  Future<bool> _fetchAndUpdateTable(
    String tableName,
    String accessToken,
  ) async {
    try {
      final endpoint = _tableEndpointMap[tableName];
      if (endpoint == null) {
        debugPrint('❌ No endpoint for $tableName');
        return false;
      }

      debugPrint('🔗 [$tableName] GET $endpoint');
      final t0 = DateTime.now();

      final response = await http
          .get(
            Uri.parse(endpoint),
            headers: {'Authorization': 'Bearer $accessToken'},
          )
          .timeout(const Duration(seconds: 15));

      final ms = DateTime.now().difference(t0).inMilliseconds;
      debugPrint(
        '📡 [$tableName] ${response.statusCode} in ${ms}ms, ${response.bodyBytes.length} bytes',
      );

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        final List<dynamic> records = _extractRecords(data);
        final preview = records.isNotEmpty && records.first is Map
            ? (records.first as Map).keys.take(6).join(', ')
            : 'n/a';

        debugPrint(
          '🧾 [$tableName] records=${records.length}, firstKeys=[$preview]',
        );

        String updatedAt = DateTime.now().toIso8601String();
        if (data is Map) {
          updatedAt = (data['updated_at'] ?? data['lastUpdated'] ?? updatedAt)
              .toString();
        }

        switch (tableName) {
          case 'diseases':
            await _database.syncDiseases(records);
            break;
          case 'remedies':
            await _database.syncRemedies(records);
            break;
          case 'plants':
            await _database.syncPlants(records);
            break;
          case 'soil_types':
            await _database.syncSoilTypes(records);
            break;
          case 'crop_types':
            await _database.syncCropTypes(records);
            break;
          case 'water_src':
            await _database.syncWaterSources(records);
            break;
          case 'irrigation_method':
            await _database.syncIrrigationMethods(records);
            break;
          case 'diseases_plants':
            await _database.syncDiseasesPlants(records);
            break;
          case 'disease_remedy':
            await _database.syncDiseaseRemedy(records);
            break;
        }

        await _database.updateTableVersion(tableName, updatedAt);
        debugPrint('✅ [$tableName] applied, version=$updatedAt');
        return true;
      } else if (response.statusCode == 404) {
        debugPrint('ℹ️ [$tableName] 404 not found; skipping');
        return true;
      }

      debugPrint('⚠️ [$tableName] HTTP ${response.statusCode}');
      return false;
    } catch (e) {
      debugPrint('❌ [$tableName] fetch/apply error: $e');
      return false;
    }
  }

  Future<void> ensureFarmCatalogsLoaded(String? accessToken) {
    return _ensureCatalogsLoaded(
      accessToken: accessToken,
      catalogName: 'farm',
      loaders: [
        _database.getAllSoilTypes,
        _database.getAllIrrigationTypes,
        _database.getAllWaterSources,
      ],
      referenceTables: const {'soil_types', 'irrigation_method', 'water_src'},
    );
  }

  Future<void> ensureCropCatalogsLoaded(String? accessToken) {
    return _ensureCatalogsLoaded(
      accessToken: accessToken,
      catalogName: 'crop',
      loaders: [_database.getAllPlants, _database.getAllSoilTypes],
      referenceTables: const {'plants', 'soil_types'},
    );
  }

  Future<void> _ensureCatalogsLoaded({
    required String? accessToken,
    required String catalogName,
    required List<Future<List<Map<String, dynamic>>> Function()> loaders,
    required Set<String> referenceTables,
  }) => SessionCoordinator.instance.run(() async {
    Future<bool> catalogsAreLoaded() async {
      final catalogs = await Future.wait(loaders.map((loader) => loader()));
      return catalogs.every((catalog) => catalog.isNotEmpty);
    }

    final catalogsLoaded = await catalogsAreLoaded();

    if (accessToken == null || accessToken.isEmpty) {
      if (catalogsLoaded) return;
      throw StateError(
        'Unable to load $catalogName options without an access token',
      );
    }

    final serverVersions = await fetchServerTableVersions(accessToken);
    if (serverVersions.isEmpty) {
      if (catalogsLoaded) {
        debugPrint('📦 Using cached $catalogName catalogs while offline');
        return;
      }
      throw StateError('Unable to verify $catalogName options');
    }

    final versionsCurrent = await _referenceTablesAreCurrent(
      serverVersions,
      referenceTables,
    );
    if (catalogsLoaded && versionsCurrent) return;

    debugPrint('📦 Syncing $catalogName catalogs...');
    final result = await _syncCatalogsOnce(
      accessToken,
      versions: serverVersions,
    );
    final refreshedVersions = await fetchServerTableVersions(accessToken);
    final refreshedVersionsCurrent =
        refreshedVersions.isNotEmpty &&
        await _referenceTablesAreCurrent(refreshedVersions, referenceTables);

    if (result['success'] != true ||
        !await catalogsAreLoaded() ||
        !refreshedVersionsCurrent) {
      throw StateError(
        result['message'] ?? 'Unable to load $catalogName options',
      );
    }

    debugPrint('✅ $catalogName catalogs are loaded and current');
  });

  Future<bool> _referenceTablesAreCurrent(
    Map<String, String> serverVersions,
    Set<String> referenceTables,
  ) async {
    final localVersions = await _database.getReferenceTableVersions();
    final localByTable = {
      for (final version in localVersions)
        version['ref_table_name']?.toString(): version['updated_at']
            ?.toString(),
    };

    for (final tableName in referenceTables) {
      final serverUpdatedAt = DateTime.tryParse(
        serverVersions[tableName] ?? '',
      );
      final localUpdatedAt = DateTime.tryParse(localByTable[tableName] ?? '');
      if (serverUpdatedAt == null ||
          localUpdatedAt == null ||
          serverUpdatedAt.isAfter(localUpdatedAt)) {
        return false;
      }
    }

    return true;
  }

  Future<Map<String, dynamic>>? _catalogSync;

  Future<Map<String, dynamic>> smartSyncCatalogs(String accessToken) =>
      _syncCatalogsOnce(accessToken);

  Future<Map<String, dynamic>> _syncCatalogsOnce(
    String accessToken, {
    Map<String, String>? versions,
  }) => SessionCoordinator.instance.run(() async {
    return _catalogSync ??= _syncCatalogs(accessToken, versions).whenComplete(
      () {
        _catalogSync = null;
      },
    );
  });

  Future<Map<String, dynamic>> _syncCatalogs(
    String accessToken,
    Map<String, String>? versions,
  ) async {
    try {
      debugPrint('🔄 smartSyncCatalogs starting...');
      final serverVersions =
          versions ?? await fetchServerTableVersions(accessToken);

      if (serverVersions.isEmpty) {
        debugPrint('⚠️ table versions empty');
        return {'success': false, 'message': 'Failed to get server versions'};
      }

      final needsUpdate = await _compareVersions(serverVersions);
      if (needsUpdate.isEmpty) {
        debugPrint('✅ no table needs update');
        return {
          'success': true,
          'message': 'All catalogs up-to-date',
          'updated': 0,
        };
      }

      int updatedCount = 0;
      final failedTables = <String>[];

      final order = [
        'crop_types',
        'soil_types',
        'remedies',
        'diseases',
        'plants',
        'diseases_plants',
        'disease_remedy',
        'water_src',
        'irrigation_method',
      ];

      for (final table in order) {
        if (needsUpdate[table] == true) {
          final ok = await _fetchAndUpdateTable(table, accessToken);
          if (ok) {
            updatedCount++;
          } else {
            failedTables.add(table);
          }
        }
      }

      debugPrint(
        '✅ smartSync done: updated=$updatedCount, failed=${failedTables.length}',
      );
      if (failedTables.isNotEmpty) debugPrint('❌ failed: $failedTables');

      return {
        'success': failedTables.isEmpty,
        'message': 'Updated $updatedCount tables',
        'updated': updatedCount,
        'failed': failedTables,
      };
    } catch (e) {
      debugPrint('❌ smartSync error: $e');
      return {'success': false, 'message': 'Sync failed: $e'};
    }
  }
}
