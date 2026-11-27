import 'package:flutter/foundation.dart';
import 'package:sqflite/sqflite.dart';

/// Initial SQLite schema and reference-table seeds.
abstract final class DatabaseSchema {
  static Future<void> create(DatabaseExecutor db) async {
    await db.execute('''
      CREATE TABLE reference_table_versions (
        ref_table_name TEXT PRIMARY KEY,
        updated_at TEXT
      )
    ''');

    await db.execute('''
      CREATE TABLE croptypes (
        croptypeid TEXT PRIMARY KEY,
        name TEXT NOT NULL UNIQUE
      )
    ''');

    await db.execute('''
      CREATE TABLE plants (
        plantid TEXT PRIMARY KEY,
        plantname TEXT NOT NULL,
        croptypeid TEXT NOT NULL,
        waterrequirement TEXT NOT NULL,
        FOREIGN KEY (croptypeid) REFERENCES croptypes(croptypeid)
      )
    ''');

    await db.execute('''
      CREATE TABLE soiltypes (
        soiltypeid TEXT PRIMARY KEY,
        name TEXT NOT NULL UNIQUE
      )
    ''');

    await db.execute('''
      CREATE TABLE watersrc (
        watersrcid TEXT PRIMARY KEY,
        source TEXT NOT NULL UNIQUE
      )
    ''');

    await db.execute('''
      CREATE TABLE irrigationmethod (
        irrigationid TEXT PRIMARY KEY,
        methodname TEXT NOT NULL UNIQUE
      )
    ''');

    await db.execute('''
      CREATE TABLE farms (
        farmid TEXT PRIMARY KEY,
        farmsize REAL NOT NULL,
        surveynumber TEXT NOT NULL UNIQUE,
        createdat TEXT,
        isuploaded INTEGER DEFAULT 0,
        isdirty INTEGER DEFAULT 1,
        isdeleted INTEGER DEFAULT 0
      )
    ''');

    await db.execute('''
      CREATE TABLE farm_soiltypes (
        farm_id TEXT NOT NULL,
        soil_type_id TEXT NOT NULL,
        PRIMARY KEY (farm_id, soil_type_id),
        FOREIGN KEY (farm_id) REFERENCES farms(farmid) ON DELETE CASCADE,
        FOREIGN KEY (soil_type_id) REFERENCES soiltypes(soiltypeid) ON DELETE CASCADE
      )
    ''');

    await db.execute('''
      CREATE TABLE farm_irrigations (
        farm_id TEXT NOT NULL,
        irrigation_id TEXT NOT NULL,
        PRIMARY KEY (farm_id, irrigation_id),
        FOREIGN KEY (farm_id) REFERENCES farms(farmid) ON DELETE CASCADE,
        FOREIGN KEY (irrigation_id) REFERENCES irrigationmethod(irrigationid) ON DELETE CASCADE
      )
    ''');

    await db.execute('''
      CREATE TABLE farm_watersources (
        farm_id TEXT NOT NULL,
        water_src_id TEXT NOT NULL,
        PRIMARY KEY (farm_id, water_src_id),
        FOREIGN KEY (farm_id) REFERENCES farms(farmid) ON DELETE CASCADE,
        FOREIGN KEY (water_src_id) REFERENCES watersrc(watersrcid) ON DELETE CASCADE
      )
    ''');

    await db.execute('''
      CREATE TABLE usercrops (
        usercropid TEXT PRIMARY KEY,
        farmid TEXT NOT NULL,
        plantid TEXT NOT NULL,
        plantingdate TEXT NOT NULL,
        harvestdate TEXT,
        fieldsize REAL,
        soiltypeid TEXT NOT NULL,
        status TEXT CHECK (status IN ('Growing', 'Harvested', 'Planted')),
        isactive INTEGER DEFAULT 1,
        createdat TEXT,
        isuploaded INTEGER DEFAULT 0,
        isdirty INTEGER DEFAULT 1,
        isdeleted INTEGER DEFAULT 0,
        FOREIGN KEY (farmid) REFERENCES farms(farmid) ON DELETE CASCADE,
        FOREIGN KEY (plantid) REFERENCES plants(plantid) ON DELETE RESTRICT,
        FOREIGN KEY (soiltypeid) REFERENCES soiltypes(soiltypeid) ON DELETE RESTRICT
      )
    ''');

    await db.execute('''
      CREATE TABLE cropreminders (
        cropid TEXT PRIMARY KEY,
        plantname TEXT NOT NULL,
        harvestreminderdate TEXT,
        notificationids TEXT,
        createdat TEXT,
        FOREIGN KEY (cropid) REFERENCES usercrops(usercropid) ON DELETE CASCADE
      )
    ''');

    await db.execute('''
      CREATE TABLE diseases (
        diseaseid TEXT PRIMARY KEY,
        name TEXT NOT NULL UNIQUE,
        severity TEXT NOT NULL
      )
    ''');

    await db.execute('''
      CREATE TABLE diseasesplants (
        diseaseid TEXT NOT NULL,
        plantid TEXT NOT NULL,
        PRIMARY KEY (diseaseid, plantid),
        FOREIGN KEY (diseaseid) REFERENCES diseases(diseaseid),
        FOREIGN KEY (plantid) REFERENCES plants(plantid)
      )
    ''');

    await db.execute('''
      CREATE TABLE remedies (
        remedyid TEXT PRIMARY KEY,
        remedy TEXT NOT NULL,
        prevention TEXT NOT NULL
      )
    ''');

    await db.execute('''
      CREATE TABLE diseaseremedies (
        diseaseid TEXT NOT NULL,
        remedyid TEXT NOT NULL,
        PRIMARY KEY (diseaseid, remedyid),
        FOREIGN KEY (diseaseid) REFERENCES diseases(diseaseid),
        FOREIGN KEY (remedyid) REFERENCES remedies(remedyid)
      )
    ''');

    await db.execute('''
      CREATE TABLE images (
        image_id TEXT PRIMARY KEY,
        local_path TEXT NOT NULL,
        server_image_url TEXT,
        is_uploaded INTEGER DEFAULT 0,
        created_at TEXT
      )
    ''');

    await db.execute('''
      CREATE TABLE disease_analysis_results (
        id TEXT PRIMARY KEY,
        user_id TEXT NOT NULL,
        plant_id TEXT NOT NULL,
        image_id TEXT NOT NULL,
        disease_id TEXT NOT NULL,
        confidence REAL,
        created_at TEXT,
        is_uploaded INTEGER DEFAULT 0,
        is_dirty INTEGER DEFAULT 1,
        FOREIGN KEY (plant_id) REFERENCES plants(plantid),
        FOREIGN KEY (image_id) REFERENCES images(image_id),
        FOREIGN KEY (disease_id) REFERENCES diseases(diseaseid)
      )
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS subsidies_cache (
        id TEXT PRIMARY KEY,
        title TEXT,
        description TEXT,
        category TEXT,
        amount TEXT,
        link TEXT,
        cached_at TEXT
      )
    ''');

    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_farms_pending ON farms(isdirty, isuploaded)',
    );
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_farms_deleted ON farms(isdeleted)',
    );
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_farms_survey ON farms(surveynumber)',
    );
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_farms_date ON farms(createdat)',
    );

    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_crops_pending ON usercrops(isdirty, isuploaded)',
    );
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_crops_deleted ON usercrops(isdeleted)',
    );
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_crops_farm ON usercrops(farmid)',
    );
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_crops_active ON usercrops(isactive)',
    );
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_crops_date ON usercrops(createdat)',
    );

    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_cropreminders_harvest ON cropreminders(harvestreminderdate)',
    );

    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_dar_pending ON disease_analysis_results(is_dirty, is_uploaded)',
    );
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_dar_user ON disease_analysis_results(user_id)',
    );

    final tables = [
      'diseases',
      'remedies',
      'plants',
      'soil_types',
      'crop_types',
      'water_src',
      'irrigation_method',
      'diseases_plants',
      'disease_remedy',
    ];

    for (var table in tables) {
      await db.insert('reference_table_versions', {
        'ref_table_name': table,
        'updated_at': '2000-01-01T00:00:00Z',
      });
    }

    debugPrint('✅ DB created with final schema');
  }
}
