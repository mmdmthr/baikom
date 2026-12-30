import 'package:sqflite/sqflite.dart';

import 'activity.dart';

typedef StoredActivity = ({int id, ActivitySummary summary});

/// Stores activities in a local SQLite database.
class ActivityStore {
  ActivityStore._(this._db);

  final Database _db;

  static Future<ActivityStore> open(
    String path, {
    DatabaseFactory? factory,
  }) async {
    final db = await (factory ?? databaseFactory).openDatabase(
      path,
      options: OpenDatabaseOptions(version: 1, onCreate: _create),
    );
    return ActivityStore._(db);
  }

  static Future<void> _create(Database db, int version) async {
    // Times are UTC milliseconds. An activity without ended_at is unfinished.
    await db.execute('''
      CREATE TABLE activities (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        started_at INTEGER NOT NULL,
        ended_at INTEGER,
        distance REAL,
        moving_ms INTEGER,
        max_speed REAL
      )''');
    await db.execute('''
      CREATE TABLE points (
        activity_id INTEGER NOT NULL,
        seq INTEGER NOT NULL,
        time INTEGER NOT NULL,
        latitude REAL NOT NULL,
        longitude REAL NOT NULL,
        altitude REAL,
        speed REAL NOT NULL,
        distance REAL NOT NULL,
        accuracy REAL NOT NULL,
        heart_rate INTEGER,
        status TEXT NOT NULL,
        PRIMARY KEY (activity_id, seq)
      ) WITHOUT ROWID''');
    await db.execute('''
      CREATE TABLE pause_events (
        activity_id INTEGER NOT NULL,
        time INTEGER NOT NULL,
        paused INTEGER NOT NULL
      )''');
    await db.execute(
      'CREATE INDEX pause_events_activity ON pause_events (activity_id)',
    );
  }

  Future<int> create(DateTime startedAt) =>
      _db.insert('activities', {'started_at': _ms(startedAt)});

  /// Saves new points and events. A point with a known `seq` is replaced.
  Future<void> save(
    int id,
    List<ActivityPoint> points, [
    List<PauseEvent> events = const [],
  ]) => _db.transaction((txn) async {
    final batch = txn.batch();
    for (final p in points) {
      batch.insert('points', {
        'activity_id': id,
        'seq': p.seq,
        'time': _ms(p.time),
        'latitude': p.latitude,
        'longitude': p.longitude,
        'altitude': p.altitude,
        'speed': p.speed,
        'distance': p.distance,
        'accuracy': p.accuracy,
        'heart_rate': p.heartRate,
        'status': p.status.name,
      }, conflictAlgorithm: ConflictAlgorithm.replace);
    }
    for (final e in events) {
      batch.insert('pause_events', {
        'activity_id': id,
        'time': _ms(e.time),
        'paused': e.paused ? 1 : 0,
      });
    }
    await batch.commit(noResult: true);
  });

  Future<void> finish(int id, ActivitySummary summary) => _db.update(
    'activities',
    {
      'started_at': _ms(summary.start),
      'ended_at': _ms(summary.end),
      'distance': summary.distance,
      'moving_ms': summary.movingTime.inMilliseconds,
      'max_speed': summary.maxSpeed,
    },
    where: 'id = ?',
    whereArgs: [id],
  );

  Future<void> delete(int id) => _db.transaction((txn) async {
    for (final table in ['points', 'pause_events']) {
      await txn.delete(table, where: 'activity_id = ?', whereArgs: [id]);
    }
    await txn.delete('activities', where: 'id = ?', whereArgs: [id]);
  });

  /// Activities that were never finished, oldest first.
  Future<List<int>> unfinished() async => [
    for (final row in await _db.query(
      'activities',
      columns: ['id'],
      where: 'ended_at IS NULL',
      orderBy: 'id',
    ))
      row['id']! as int,
  ];

  /// Finished activities, newest first.
  Future<List<StoredActivity>> finished() async => [
    for (final row in await _db.query(
      'activities',
      where: 'ended_at IS NOT NULL',
      orderBy: 'started_at DESC',
    ))
      (
        id: row['id']! as int,
        summary: ActivitySummary(
          start: _time(row['started_at']),
          end: _time(row['ended_at']),
          distance: row['distance']! as double,
          movingTime: Duration(milliseconds: row['moving_ms']! as int),
          maxSpeed: row['max_speed']! as double,
        ),
      ),
  ];

  /// All points in the order they arrived, including rejected ones.
  Future<List<ActivityPoint>> points(int id) async => [
    for (final row in await _db.query(
      'points',
      where: 'activity_id = ?',
      whereArgs: [id],
      orderBy: 'seq',
    ))
      ActivityPoint(
        seq: row['seq']! as int,
        time: _time(row['time']),
        latitude: row['latitude']! as double,
        longitude: row['longitude']! as double,
        altitude: row['altitude'] as double?,
        speed: row['speed']! as double,
        distance: row['distance']! as double,
        accuracy: row['accuracy']! as double,
        heartRate: row['heart_rate'] as int?,
        status: PointStatus.values.byName(row['status']! as String),
      ),
  ];

  Future<List<PauseEvent>> events(int id) async => [
    for (final row in await _db.query(
      'pause_events',
      where: 'activity_id = ?',
      whereArgs: [id],
      orderBy: 'rowid',
    ))
      PauseEvent(_time(row['time']), paused: row['paused'] == 1),
  ];

  Future<void> close() => _db.close();

  static int _ms(DateTime time) => time.millisecondsSinceEpoch;

  static DateTime _time(Object? ms) =>
      DateTime.fromMillisecondsSinceEpoch(ms! as int, isUtc: true);
}
