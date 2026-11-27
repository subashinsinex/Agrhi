import 'package:sqflite/sqflite.dart';

/// Farm selection and relation reads. Keep the list path batched as it grows.
abstract final class FarmQueries {
  static Future<List<Map<String, dynamic>>> getAllWithRelations(
    DatabaseExecutor db,
  ) async {
    final farms = await db.query(
      'farms',
      where: 'isdeleted = 0',
      orderBy: 'createdat DESC',
    );

    if (farms.isEmpty) return [];

    const activeFarms = 'SELECT farmid FROM farms WHERE isdeleted = 0';
    final soilTypes = _groupFarmRelations(
      await db.rawQuery('''
      SELECT l.farm_id, m.soiltypeid, m.name
      FROM farm_soiltypes l JOIN soiltypes m ON l.soil_type_id = m.soiltypeid
      WHERE l.farm_id IN ($activeFarms)
      ORDER BY l.farm_id, l.soil_type_id
    '''),
    );
    final irrigations = _groupFarmRelations(
      await db.rawQuery('''
      SELECT l.farm_id, m.irrigationid, m.methodname
      FROM farm_irrigations l JOIN irrigationmethod m ON l.irrigation_id = m.irrigationid
      WHERE l.farm_id IN ($activeFarms)
      ORDER BY l.farm_id, l.irrigation_id
    '''),
    );
    final waterSources = _groupFarmRelations(
      await db.rawQuery('''
      SELECT l.farm_id, m.watersrcid, m.source
      FROM farm_watersources l JOIN watersrc m ON l.water_src_id = m.watersrcid
      WHERE l.farm_id IN ($activeFarms)
      ORDER BY l.farm_id, l.water_src_id
    '''),
    );

    return [
      for (final farm in farms)
        {
          ...farm,
          'soil_types': soilTypes[farm['farmid']] ?? <Map<String, dynamic>>[],
          'irrigations':
              irrigations[farm['farmid']] ?? <Map<String, dynamic>>[],
          'water_sources':
              waterSources[farm['farmid']] ?? <Map<String, dynamic>>[],
        },
    ];
  }

  static Map<Object?, List<Map<String, dynamic>>> _groupFarmRelations(
    List<Map<String, Object?>> rows,
  ) {
    final result = <Object?, List<Map<String, dynamic>>>{};
    for (final row in rows) {
      final relation = Map<String, dynamic>.of(row);
      final farmId = relation.remove('farm_id');
      result.putIfAbsent(farmId, () => []).add(relation);
    }
    return result;
  }

  static Future<Map<String, dynamic>?> getWithRelations(
    DatabaseExecutor db,
    String farmId,
  ) async {
    final farms = await db.query(
      'farms',
      where: 'farmid = ?',
      whereArgs: [farmId],
    );
    if (farms.isEmpty) return null;

    final farm = farms.first;

    final soilTypes = await db.rawQuery(
      '''
      SELECT st.soiltypeid, st.name
      FROM farm_soiltypes fst
      JOIN soiltypes st ON fst.soil_type_id = st.soiltypeid
      WHERE fst.farm_id = ?
    ''',
      [farmId],
    );

    final irrigations = await db.rawQuery(
      '''
      SELECT im.irrigationid, im.methodname
      FROM farm_irrigations fi
      JOIN irrigationmethod im ON fi.irrigation_id = im.irrigationid
      WHERE fi.farm_id = ?
    ''',
      [farmId],
    );

    final waterSources = await db.rawQuery(
      '''
      SELECT ws.watersrcid, ws.source
      FROM farm_watersources fws
      JOIN watersrc ws ON fws.water_src_id = ws.watersrcid
      WHERE fws.farm_id = ?
    ''',
      [farmId],
    );

    Map<String, dynamic> farmWithRelations = Map.from(farm);
    farmWithRelations['soil_types'] = soilTypes;
    farmWithRelations['irrigations'] = irrigations;
    farmWithRelations['water_sources'] = waterSources;
    farmWithRelations['soil_type_ids'] = soilTypes
        .map((s) => s['soiltypeid'].toString())
        .toList();
    farmWithRelations['irrigation_ids'] = irrigations
        .map((i) => i['irrigationid'].toString())
        .toList();
    farmWithRelations['water_source_ids'] = waterSources
        .map((w) => w['watersrcid'].toString())
        .toList();

    return farmWithRelations;
  }

  static Future<bool> hasFarms(DatabaseExecutor db) async {
    final rows = await db.query(
      'farms',
      columns: ['farmid'],
      where: 'isdeleted = 0',
      limit: 1,
    );
    return rows.isNotEmpty;
  }
}
