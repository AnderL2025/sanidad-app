import 'dart:convert';
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart';
import '../models/afectacion_enfermedad.dart';
import '../models/enfermedad.dart';
import '../models/foto_evidencia.dart';
import '../models/registro_pendiente.dart';
import '../models/tipo_afectacion.dart';

/// Almacenamiento local en SQLite (Sprint 3). Una sola base en el teléfono con:
///  - `registros_pendientes`: afectaciones guardadas sin conexión, a la espera de enviarse.
///    Cada pendiente lleva un uuid que se envía como id_cliente, así reintentar no duplica el registro.
///  - `registros_enfermedad`: copia local de los registros del servidor, para consultar el
///    historial de plantas y lotes sin internet.
///  - `cache_get`: última respuesta de las demás consultas (lotes, plantas, catálogo…).
///  - `fotos_pendientes` (v7): fotos de evidencia por subir al ERP, con el uuid del evento al que pertenecen.
///  - `catalogo_local` (v8, DEF-24): enfermedades y plagas activas para el formulario de registro sin conexión.
class AlmacenamientoLocal {
  AlmacenamientoLocal._();
  static final AlmacenamientoLocal instance = AlmacenamientoLocal._();

  static const int versionBase = 8;

  // DEF-24 (v8): copia del catálogo para el formulario de registro. Antes dependía de `cache_get`, y la precarga
  // guardaba el catálogo con otra clave que la que leía el formulario: sin red no aparecía ninguna enfermedad.
  static const _sqlCatalogo = '''
    CREATE TABLE IF NOT EXISTS catalogo_local (
      id INTEGER PRIMARY KEY,
      tipo TEXT NOT NULL,
      codigo TEXT NOT NULL,
      nombre_comun TEXT NOT NULL,
      nombre_cientifico TEXT NOT NULL DEFAULT '',
      nivel_importancia TEXT NOT NULL DEFAULT '',
      guardado_en TEXT NOT NULL
    )''';

  static const _sqlFotos = '''
    CREATE TABLE IF NOT EXISTS fotos_pendientes (
      uuid TEXT PRIMARY KEY,
      usuario_id INTEGER NOT NULL,
      ruta TEXT NOT NULL,
      evento_local_id TEXT NOT NULL,
      evento_id INTEGER,
      tarea_id INTEGER,
      tomada_en TEXT NOT NULL,
      estado TEXT NOT NULL DEFAULT 'pendiente',
      intentos INTEGER NOT NULL DEFAULT 0,
      proximo_intento TEXT,
      error TEXT,
      descripcion TEXT NOT NULL DEFAULT '',
      creado_en TEXT NOT NULL DEFAULT ''
    )''';

  static const _kPendientesViejo = 'pendientes_afectaciones_v1'; // almacenamiento anterior
  static const _kPrefijoCacheViejo = 'cache_get_v1:';

  Database? _db;
  Future<Database>? _abriendo;
  String? _rutaPruebas;

  /// Cierra la base y usa otra: las pruebas trabajan sobre un archivo temporal.
  @visibleForTesting
  Future<void> reiniciarParaPruebas(String ruta) async {
    await _db?.close();
    _db = null;
    _abriendo = null;
    _rutaPruebas = ruta;
  }

  Future<Database> get _base => _db != null ? Future.value(_db!) : (_abriendo ??= _abrir());

  Future<Database> _abrir() async {
    final ruta = _rutaPruebas ?? '${await getDatabasesPath()}/sanidad_local.db';
    final db = await openDatabase(
      ruta,
      version: versionBase,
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
            catalogo_id INTEGER NOT NULL DEFAULT 0,
            tarea_id INTEGER,
            operacion TEXT NOT NULL DEFAULT 'DETECCION',
            carga TEXT,
            estado TEXT NOT NULL DEFAULT 'pendiente',
            intentos INTEGER NOT NULL DEFAULT 0,
            depende_de TEXT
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
        await db.execute('CREATE TABLE cache_get (ruta TEXT PRIMARY KEY, cuerpo TEXT NOT NULL, guardado_en TEXT)');
        await db.execute(_sqlFotos);
        await db.execute(_sqlCatalogo);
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
        // v3 → v4: una detección puede hacerse dentro de una tarea de inspección del ERP.
        if (anterior < 4) {
          await db.execute('ALTER TABLE registros_pendientes ADD COLUMN tarea_id INTEGER');
        }
        // v4 → v5: se anota cuándo se guardó cada respuesta, para mostrar "Datos del...".
        if (anterior < 5) {
          await db.execute('ALTER TABLE cache_get ADD COLUMN guardado_en TEXT');
        }
        // v5 → v6: la cola admite todos los eventos. Lo ya guardado son detecciones pendientes.
        if (anterior < 6) {
          await db.execute("ALTER TABLE registros_pendientes ADD COLUMN operacion TEXT NOT NULL DEFAULT 'DETECCION'");
          await db.execute('ALTER TABLE registros_pendientes ADD COLUMN carga TEXT');
          await db.execute("ALTER TABLE registros_pendientes ADD COLUMN estado TEXT NOT NULL DEFAULT 'pendiente'");
          await db.execute('ALTER TABLE registros_pendientes ADD COLUMN intentos INTEGER NOT NULL DEFAULT 0');
          await db.execute('ALTER TABLE registros_pendientes ADD COLUMN depende_de TEXT');
          await db.execute("UPDATE registros_pendientes SET estado = 'error' WHERE error IS NOT NULL");
        }
        // v6 → v7: fotos de evidencia (v13 del ERP).
        if (anterior < 7) await db.execute(_sqlFotos);
        // v7 → v8: DEF-24, catálogo para registrar sin conexión.
        if (anterior < 8) await db.execute(_sqlCatalogo);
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
        'tarea_id': r.tareaId,
        'operacion': r.operacion.clave,
        'carga': r.carga == null ? null : jsonEncode(r.carga),
        'estado': r.estado,
        'intentos': r.intentos,
        'depende_de': r.dependeDe,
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
        tareaId: f['tarea_id'] as int?,
        operacion: OperacionCola.deClave(f['operacion'] as String?),
        carga: f['carga'] == null ? null : jsonDecode(f['carga'] as String) as Map<String, dynamic>,
        estado: (f['estado'] as String?) ?? EstadoCola.pendiente,
        intentos: (f['intentos'] as int?) ?? 0,
        dependeDe: f['depende_de'] as String?,
      );

  Future<int> _insertar(DatabaseExecutor db, RegistroPendiente r) =>
      db.insert('registros_pendientes', _aFila(r), conflictAlgorithm: ConflictAlgorithm.ignore);

  /// Pendientes del usuario indicado, del más antiguo al más reciente.
  Future<List<RegistroPendiente>> pendientesDe(int usuarioId) async {
    final db = await _base;
    final filas = await db.query('registros_pendientes', where: 'usuario_id = ?', whereArgs: [usuarioId], orderBy: 'creado_en ASC, rowid ASC');
    return filas.map(_dePila).toList();
  }

  Future<int> contarPendientes(int usuarioId) async {
    final db = await _base;
    return Sqflite.firstIntValue(await db.rawQuery('SELECT COUNT(*) FROM registros_pendientes WHERE usuario_id = ?', [usuarioId])) ?? 0;
  }

  /// Guarda el pendiente. Devuelve false si ya existía (mismo uuid).
  Future<bool> agregarPendiente(RegistroPendiente r) async => await _insertar(await _base, r) > 0;

  Future<RegistroPendiente?> pendiente(String localId) async {
    final db = await _base;
    final f = await db.query('registros_pendientes', where: 'local_id = ?', whereArgs: [localId]);
    return f.isEmpty ? null : _dePila(f.first);
  }

  /// Guarda varios pasos de una vez: o quedan todos o ninguno.
  Future<void> agregarPendientes(List<RegistroPendiente> lista) async {
    final db = await _base;
    await db.transaction((tx) async {
      for (final r in lista) {
        await _insertar(tx, r);
      }
    });
  }

  Future<void> marcarEstado(String localId, String estado, {String? error, bool sumarIntento = false}) async {
    final db = await _base;
    await db.rawUpdate(
      'UPDATE registros_pendientes SET estado = ?, error = ?, intentos = intentos + ? WHERE local_id = ?',
      [estado, error, sumarIntento ? 1 : 0, localId],
    );
  }

  /// Lo que quedó "enviando" por un corte vuelve a la cola: reenviarlo no duplica.
  Future<void> reiniciarEnviando(int usuarioId) async {
    final db = await _base;
    await db.update('registros_pendientes', {'estado': EstadoCola.pendiente}, where: 'usuario_id = ? AND estado = ?', whereArgs: [usuarioId, EstadoCola.enviando]);
  }

  /// Quita lo ya enviado y libera a quienes esperaban. Si era una detección, sus eventos reciben
  /// el id real de la afectación.
  Future<void> completar(String localId, {int? afectacionId}) async {
    final db = await _base;
    await db.transaction((tx) async {
      final hijos = await tx.query('registros_pendientes', where: 'depende_de = ?', whereArgs: [localId]);
      for (final h in hijos.map(_dePila)) {
        await tx.update(
          'registros_pendientes',
          {
            'depende_de': null,
            if (afectacionId != null && h.carga != null) 'carga': jsonEncode({...h.carga!, 'afectacion_id': afectacionId}),
          },
          where: 'local_id = ?',
          whereArgs: [h.localId],
        );
      }
      await tx.delete('registros_pendientes', where: 'local_id = ?', whereArgs: [localId]);
    });
  }

  /// Todos los eventos que dependen, directa o indirectamente, de [localId].
  Future<List<RegistroPendiente>> dependientesDe(String localId) async {
    final db = await _base;
    final todos = <RegistroPendiente>[];
    final porVisitar = [localId];
    while (porVisitar.isNotEmpty) {
      final hijos = await db.query('registros_pendientes', where: 'depende_de = ?', whereArgs: [porVisitar.removeLast()]);
      for (final h in hijos.map(_dePila)) {
        todos.add(h);
        porVisitar.add(h.localId);
      }
    }
    return todos;
  }

  Future<void> eliminarConDependientes(String localId) async {
    final ids = [localId, ...(await dependientesDe(localId)).map((d) => d.localId)];
    final db = await _base;
    await db.delete('registros_pendientes', where: 'local_id IN (${ids.map((_) => '?').join(',')})', whereArgs: ids);
  }

  // ---------- Fotos de evidencia por subir ----------

  Future<void> agregarFotos(List<FotoPendiente> fotos) async {
    final db = await _base;
    final ahora = DateTime.now().toIso8601String();
    await db.transaction((tx) async {
      for (final f in fotos) {
        await tx.insert('fotos_pendientes', {...f.aFila(), 'creado_en': ahora}, conflictAlgorithm: ConflictAlgorithm.ignore);
      }
    });
  }

  /// Fotos del usuario, en el orden en que se tomaron. Con [eventoLocalId], solo las de ese evento.
  Future<List<FotoPendiente>> fotosDe(int usuarioId, {String? eventoLocalId, int? eventoId}) async {
    final db = await _base;
    final filtros = ['usuario_id = ?', if (eventoLocalId != null) 'evento_local_id = ?', if (eventoId != null) 'evento_id = ?'];
    final filas = await db.query('fotos_pendientes',
        where: filtros.join(' AND '), whereArgs: [usuarioId, ?eventoLocalId, ?eventoId], orderBy: 'creado_en ASC, rowid ASC');
    return filas.map(FotoPendiente.deFila).toList();
  }

  Future<FotoPendiente?> foto(String uuid) async {
    final db = await _base;
    final f = await db.query('fotos_pendientes', where: 'uuid = ?', whereArgs: [uuid]);
    return f.isEmpty ? null : FotoPendiente.deFila(f.first);
  }

  /// El evento ya llegó al servidor: sus fotos pueden subirse con su id.
  Future<void> asignarEventoAFotos(String eventoLocalId, int eventoId) async {
    final db = await _base;
    await db.update('fotos_pendientes', {'evento_id': eventoId, 'proximo_intento': null},
        where: 'evento_local_id = ? AND estado <> ?', whereArgs: [eventoLocalId, EstadoFoto.rechazada]);
  }

  Future<void> actualizarFoto(String uuid, {required String estado, String? error, DateTime? proximoIntento, bool sumarIntento = false}) async {
    final db = await _base;
    await db.rawUpdate(
      'UPDATE fotos_pendientes SET estado = ?, error = ?, proximo_intento = ?, intentos = intentos + ? WHERE uuid = ?',
      [estado, error, proximoIntento?.toIso8601String(), sumarIntento ? 1 : 0, uuid],
    );
  }

  Future<void> quitarFoto(String uuid) async {
    final db = await _base;
    await db.delete('fotos_pendientes', where: 'uuid = ?', whereArgs: [uuid]);
  }

  /// Lo que quedó "enviando" por un corte vuelve a la cola: reenviar el mismo uuid no duplica.
  Future<void> reiniciarFotosEnviando(int usuarioId) async {
    final db = await _base;
    await db.update('fotos_pendientes', {'estado': EstadoFoto.pendiente},
        where: 'usuario_id = ? AND estado = ?', whereArgs: [usuarioId, EstadoFoto.enviando]);
  }

  Future<int> contarFotos(int usuarioId, {bool soloPorSubir = true}) async {
    final db = await _base;
    return Sqflite.firstIntValue(await db.rawQuery(
          'SELECT COUNT(*) FROM fotos_pendientes WHERE usuario_id = ?${soloPorSubir ? " AND estado <> 'rechazada'" : ''}',
          [usuarioId],
        )) ??
        0;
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
  /// Null si nunca se descargaron (distinto de "sin registros"). Descargar un lote cubre sus plantas:
  /// [loteDePlanta] permite reconocerlo.
  Future<List<AfectacionEnfermedad>?> leerRegistros({int? plantaId, int? loteId, int? loteDePlanta, TipoAfectacion tipo = TipoAfectacion.enfermedad}) async {
    final db = await _base;
    final filas = await db.query('registros_enfermedad',
        where: '${plantaId != null ? 'planta_id' : 'lote_id'} = ? AND tipo = ?',
        whereArgs: [plantaId ?? loteId, tipo.clave],
        orderBy: 'fecha_deteccion DESC, registro_id DESC');
    if (filas.isEmpty) {
      final claves = [_claveDescarga(tipo, plantaId, loteId), if (loteDePlanta != null) _claveDescarga(tipo, null, loteDePlanta)];
      final marca = await db.query('cache_get', where: 'ruta IN (${claves.map((_) => '?').join(',')})', whereArgs: claves);
      return marca.isEmpty ? null : [];
    }
    return filas.map((f) => AfectacionEnfermedad.fromJson(jsonDecode(f['datos'] as String) as Map<String, dynamic>)).toList();
  }

  /// Anota que el alcance ya se descargó una vez (aunque estuviera vacío).
  Future<void> marcarDescargado({int? plantaId, int? loteId, TipoAfectacion tipo = TipoAfectacion.enfermedad}) =>
      guardarCache(_claveDescarga(tipo, plantaId, loteId), '1');

  /// Marca de descarga de un alcance: sirve para saber de cuándo es la copia local.
  static String claveDescarga({int? plantaId, int? loteId}) => plantaId != null ? 'registros:planta:$plantaId' : 'registros:lote:$loteId';

  // Para enfermedades se conserva la clave de siempre; las plagas llevan su propio prefijo.
  String _claveDescarga(TipoAfectacion tipo, int? plantaId, int? loteId) {
    final base = plantaId != null ? 'registros:planta:$plantaId' : 'registros:lote:$loteId';
    return tipo == TipoAfectacion.enfermedad ? base : '${tipo.ruta}:$base';
  }

  // ---------- Catálogo para registrar (DEF-24) ----------

  /// Reemplaza la copia local de las fichas activas de [tipo] por las que acaba de entregar el servidor.
  Future<void> guardarCatalogo(TipoAfectacion tipo, List<Enfermedad> fichas) async {
    final db = await _base;
    final ahora = DateTime.now().toIso8601String();
    await db.transaction((tx) async {
      await tx.delete('catalogo_local', where: 'tipo = ?', whereArgs: [tipo.clave]);
      final b = tx.batch();
      for (final f in fichas) {
        b.insert(
          'catalogo_local',
          {
            'id': f.catalogoId,
            'tipo': tipo.clave,
            'codigo': f.id,
            'nombre_comun': f.nombreComun,
            'nombre_cientifico': f.nombreCientifico,
            'nivel_importancia': f.nivelImportancia,
            'guardado_en': ahora,
          },
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      }
      await b.commit(noResult: true);
    });
  }

  /// Fichas guardadas de [tipo] y cuándo se descargaron. Null si nunca se descargó ese catálogo.
  Future<({List<Enfermedad> fichas, DateTime? fecha})?> leerCatalogo(TipoAfectacion tipo) async {
    final db = await _base;
    final filas = await db.query('catalogo_local', where: 'tipo = ?', whereArgs: [tipo.clave], orderBy: 'nombre_comun');
    if (filas.isEmpty) return null;
    return (
      fichas: [
        for (final f in filas)
          Enfermedad(
            id: f['codigo'] as String,
            catalogoId: f['id'] as int,
            nombreComun: f['nombre_comun'] as String,
            nombreCientifico: f['nombre_cientifico'] as String,
            nivelImportancia: f['nivel_importancia'] as String,
          ),
      ],
      fecha: DateTime.tryParse(filas.first['guardado_en'] as String),
    );
  }

  // ---------- Caché de las demás consultas GET ----------

  Future<void> guardarCache(String path, String cuerpoJson) async {
    final db = await _base;
    await db.insert('cache_get', {'ruta': path, 'cuerpo': cuerpoJson, 'guardado_en': DateTime.now().toIso8601String()}, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<String?> leerCache(String path) async {
    final db = await _base;
    final f = await db.query('cache_get', where: 'ruta = ?', whereArgs: [path]);
    return f.isEmpty ? null : f.first['cuerpo'] as String;
  }

  /// Respuesta guardada y cuándo se guardó (null en lo guardado antes de la versión 5).
  Future<({String cuerpo, DateTime? fecha})?> leerCacheConFecha(String path) async {
    final db = await _base;
    final f = await db.query('cache_get', where: 'ruta = ?', whereArgs: [path]);
    if (f.isEmpty) return null;
    return (cuerpo: f.first['cuerpo'] as String, fecha: DateTime.tryParse((f.first['guardado_en'] as String?) ?? ''));
  }

  /// Al cerrar sesión se borra lo consultado (incluida la copia de registros), pero NO los
  /// pendientes de envío, para no perder registros hechos en campo. Tampoco el catálogo (DEF-24):
  /// es igual para todos y sin él no se puede registrar nada sin conexión.
  Future<void> limpiarCache() async {
    final db = await _base;
    await db.delete('cache_get');
    await db.delete('registros_enfermedad');
  }
}
