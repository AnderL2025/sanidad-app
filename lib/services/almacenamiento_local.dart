import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart';
import '../models/afectacion_enfermedad.dart';
import '../models/registro_pendiente.dart';
import '../models/tipo_afectacion.dart';

/// Almacenamiento local en SQLite (Sprint 3). Una sola base en el teléfono con:
///  - `registros_pendientes`: afectaciones guardadas sin conexión, a la espera de enviarse.
///    Cada pendiente lleva un uuid que se envía como id_cliente, así reintentar no duplica el registro.
///  - `registros_enfermedad`: copia local de los registros del servidor, para consultar el
///    historial de plantas y lotes sin internet.
///  - `cache_get`: última respuesta de las demás consultas (lotes, plantas, catálogo…).
class AlmacenamientoLocal {
  AlmacenamientoLocal._();
  static final AlmacenamientoLocal instance = AlmacenamientoLocal._();

  static const _kPendientesViejo = 'pendientes_afectaciones_v1'; // almacenamiento anterior
  static const _kPrefijoCacheViejo = 'cache_get_v1:';

  Database? _db;
  Future<Database>? _abriendo;

  Future<Database> get _base => _db != null ? Future.value(_db!) : (_abriendo ??= _abrir());

  Future<Database> _abrir() async {
    final ruta = '${await getDatabasesPath()}/sanidad_local.db';
    final db = await openDatabase(
      ruta,
      version: 3,
      onCreate: (db, _) async {
        await db.execute('''
          CREATE TABLE registros_pendientes (
            local_id TEXT PRIMARY KEY,
            usuario_id INTEGER NOT NULL,
            lote_id INTEGER NOT NULL,
            planta_id INTEGER NOT NULL,
            enfermedad_id TEXT NOT NULL,
            enfermedad_nombre TEXT NOT NULL,
            codigo_lote TEXT NOT NULL,
            codigo_planta TEXT NOT NULL,
            fecha_deteccion TEXT NOT NULL,
            observacion TEXT NOT NULL,
            creado_en TEXT NOT NULL,
            error TEXT,
            tipo TEXT NOT NULL DEFAULT 'ENFERMEDAD',
            severidad TEXT NOT NULL DEFAULT 'MODERADA',
            catalogo_id INTEGER NOT NULL DEFAULT 0
          )''');
        await db.execute('''
          CREATE TABLE registros_enfermedad (
            registro_id INTEGER PRIMARY KEY,
            lote_id INTEGER NOT NULL,
            planta_id INTEGER,
            fecha_deteccion TEXT,
            datos TEXT NOT NULL,
            tipo TEXT NOT NULL DEFAULT 'ENFERMEDAD'
          )''');
        await db.execute('CREATE INDEX ix_reg_planta ON registros_enfermedad (planta_id)');
        await db.execute('CREATE INDEX ix_reg_lote ON registros_enfermedad (lote_id)');
        await db.execute('CREATE TABLE cache_get (ruta TEXT PRIMARY KEY, cuerpo TEXT NOT NULL)');
      },
      // v1 → v2: se agrega el tipo (enfermedad/plaga). Lo ya guardado queda como ENFERMEDAD.
      onUpgrade: (db, anterior, _) async {
        if (anterior < 2) {
          await db.execute("ALTER TABLE registros_pendientes ADD COLUMN tipo TEXT NOT NULL DEFAULT 'ENFERMEDAD'");
          await db.execute("ALTER TABLE registros_enfermedad ADD COLUMN tipo TEXT NOT NULL DEFAULT 'ENFERMEDAD'");
          await db.execute('DROP INDEX IF EXISTS ux_pendiente_evento');
        }
        // v2 → v3 (contrato final con el ERP): los pendientes llevan severidad y el id de la ficha;
        // ya no hay índice único por fecha (una planta puede tener nuevas detecciones) porque cada
        // pendiente lleva su uuid. La copia local de registros usaba otro formato: se descarta y se vuelve a descargar.
        if (anterior < 3) {
          await db.execute("ALTER TABLE registros_pendientes ADD COLUMN severidad TEXT NOT NULL DEFAULT 'MODERADA'");
          await db.execute('ALTER TABLE registros_pendientes ADD COLUMN catalogo_id INTEGER NOT NULL DEFAULT 0');
          await db.execute('DROP INDEX IF EXISTS ux_pendiente_evento');
          await db.delete('registros_enfermedad');
          await db.delete('cache_get');
        }
      },
    );
    _db = db;
    await _migrarDesdePreferencias(db);
    return db;
  }

  /// Los pendientes de la versión anterior (SharedPreferences) pasan a SQLite sin perderse.
  Future<void> _migrarDesdePreferencias(Database db) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_kPendientesViejo);
      if (raw != null && raw.isNotEmpty) {
        for (final e in jsonDecode(raw) as List<dynamic>) {
          await _insertar(db, RegistroPendiente.fromJson(e as Map<String, dynamic>));
        }
      }
      await prefs.remove(_kPendientesViejo);
      for (final k in prefs.getKeys().where((k) => k.startsWith(_kPrefijoCacheViejo)).toList()) {
        await prefs.remove(k);
      }
    } catch (_) {
      // Si algo falla se conserva el almacenamiento viejo y se reintenta al abrir otra vez.
    }
  }

  // ---------- Registros pendientes de envío ----------

  Map<String, Object?> _aFila(RegistroPendiente r) => {
        'local_id': r.localId,
        'usuario_id': r.usuarioId,
        'lote_id': r.loteId,
        'planta_id': r.plantaId,
        'enfermedad_id': r.enfermedadId,
        'enfermedad_nombre': r.enfermedadNombre,
        'codigo_lote': r.codigoLote,
        'codigo_planta': r.codigoPlanta,
        'fecha_deteccion': r.fechaDeteccion,
        'observacion': r.observacion,
        'creado_en': r.creadoEn,
        'error': r.error,
        'tipo': r.tipo.clave,
        'severidad': r.severidad,
        'catalogo_id': r.catalogoId,
      };

  RegistroPendiente _dePila(Map<String, Object?> f) => RegistroPendiente(
        localId: f['local_id'] as String,
        usuarioId: f['usuario_id'] as int,
        loteId: f['lote_id'] as int,
        plantaId: f['planta_id'] as int,
        enfermedadId: f['enfermedad_id'] as String,
        enfermedadNombre: f['enfermedad_nombre'] as String,
        codigoLote: f['codigo_lote'] as String,
        codigoPlanta: f['codigo_planta'] as String,
        fechaDeteccion: f['fecha_deteccion'] as String,
        observacion: f['observacion'] as String,
        creadoEn: f['creado_en'] as String,
        error: f['error'] as String?,
        tipo: TipoAfectacion.deClave(f['tipo'] as String?),
        severidad: (f['severidad'] as String?) ?? 'MODERADA',
        catalogoId: (f['catalogo_id'] as int?) ?? 0,
      );

  Future<int> _insertar(DatabaseExecutor db, RegistroPendiente r) =>
      db.insert('registros_pendientes', _aFila(r), conflictAlgorithm: ConflictAlgorithm.ignore);

  /// Pendientes del usuario indicado, del más antiguo al más reciente.
  Future<List<RegistroPendiente>> pendientesDe(int usuarioId) async {
    final db = await _base;
    final filas = await db.query('registros_pendientes', where: 'usuario_id = ?', whereArgs: [usuarioId], orderBy: 'creado_en ASC');
    return filas.map(_dePila).toList();
  }

  Future<int> contarPendientes(int usuarioId) async {
    final db = await _base;
    return Sqflite.firstIntValue(await db.rawQuery('SELECT COUNT(*) FROM registros_pendientes WHERE usuario_id = ?', [usuarioId])) ?? 0;
  }

  /// Guarda el pendiente. Devuelve false si ya existía (mismo uuid).
  Future<bool> agregarPendiente(RegistroPendiente r) async => await _insertar(await _base, r) > 0;

  Future<void> actualizarPendiente(RegistroPendiente r) async {
    final db = await _base;
    await db.update('registros_pendientes', {'error': r.error}, where: 'local_id = ?', whereArgs: [r.localId]);
  }

  Future<void> eliminarPendiente(String localId) async {
    final db = await _base;
    await db.delete('registros_pendientes', where: 'local_id = ?', whereArgs: [localId]);
  }

  // ---------- Copia local de los registros del servidor ----------

  /// Reemplaza la copia local de [plantaId] o de [loteId] por lo que acaba de devolver el servidor.
  Future<void> guardarRegistros(List<AfectacionEnfermedad> lista,
      {int? plantaId, int? loteId, TipoAfectacion tipo = TipoAfectacion.enfermedad}) async {
    assert((plantaId == null) != (loteId == null));
    final db = await _base;
    await db.transaction((tx) async {
      await tx.delete('registros_enfermedad',
          where: '${plantaId != null ? 'planta_id' : 'lote_id'} = ? AND tipo = ?', whereArgs: [plantaId ?? loteId, tipo.clave]);
      final b = tx.batch();
      for (final a in lista) {
        b.insert(
          'registros_enfermedad',
          {
            'registro_id': a.registroId,
            'lote_id': a.loteId,
            'planta_id': a.plantaId,
            'fecha_deteccion': a.fechaDeteccion,
            'datos': jsonEncode(a.toJson()),
            'tipo': tipo.clave,
          },
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      }
      await b.commit(noResult: true);
    });
  }

  /// Registros guardados de una planta o de un lote, del más reciente al más antiguo.
  /// Null si nunca se descargaron (distinto de "sin registros").
  Future<List<AfectacionEnfermedad>?> leerRegistros({int? plantaId, int? loteId, TipoAfectacion tipo = TipoAfectacion.enfermedad}) async {
    final db = await _base;
    final filas = await db.query('registros_enfermedad',
        where: '${plantaId != null ? 'planta_id' : 'lote_id'} = ? AND tipo = ?',
        whereArgs: [plantaId ?? loteId, tipo.clave],
        orderBy: 'fecha_deteccion DESC, registro_id DESC');
    if (filas.isEmpty) {
      final marca = await db.query('cache_get', where: 'ruta = ?', whereArgs: [_claveDescarga(tipo, plantaId, loteId)]);
      return marca.isEmpty ? null : [];
    }
    return filas.map((f) => AfectacionEnfermedad.fromJson(jsonDecode(f['datos'] as String) as Map<String, dynamic>)).toList();
  }

  /// Anota que el alcance ya se descargó una vez (aunque estuviera vacío).
  Future<void> marcarDescargado({int? plantaId, int? loteId, TipoAfectacion tipo = TipoAfectacion.enfermedad}) =>
      guardarCache(_claveDescarga(tipo, plantaId, loteId), '1');

  // Para enfermedades se conserva la clave de siempre; las plagas llevan su propio prefijo.
  String _claveDescarga(TipoAfectacion tipo, int? plantaId, int? loteId) {
    final base = plantaId != null ? 'registros:planta:$plantaId' : 'registros:lote:$loteId';
    return tipo == TipoAfectacion.enfermedad ? base : '${tipo.ruta}:$base';
  }

  // ---------- Caché de las demás consultas GET ----------

  Future<void> guardarCache(String path, String cuerpoJson) async {
    final db = await _base;
    await db.insert('cache_get', {'ruta': path, 'cuerpo': cuerpoJson}, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<String?> leerCache(String path) async {
    final db = await _base;
    final f = await db.query('cache_get', where: 'ruta = ?', whereArgs: [path]);
    return f.isEmpty ? null : f.first['cuerpo'] as String;
  }

  /// Al cerrar sesión se borra lo consultado (incluida la copia de registros), pero NO los
  /// pendientes de envío, para no perder registros hechos en campo.
  Future<void> limpiarCache() async {
    final db = await _base;
    await db.delete('cache_get');
    await db.delete('registros_enfermedad');
  }
}
