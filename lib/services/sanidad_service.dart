import 'dart:math';
import '../models/lote.dart';
import '../utils/fecha.dart';
import '../utils/orden.dart';
import '../models/planta.dart';
import '../models/plazos_reinspeccion.dart';
import '../models/enfermedad.dart';
import '../models/afectacion_enfermedad.dart';
import '../models/registro_pendiente.dart';
import '../models/severidad.dart';
import '../models/tarea.dart';
import '../models/tipo_afectacion.dart';
import 'almacenamiento_local.dart';
import '../config/api_config.dart';
import 'api_client.dart';
import 'auth_service.dart';
import 'cambios.dart';
import 'carga_local_primero.dart';
import 'fotos_evidencia.dart';

/// Resultado de intentar registrar una afectación.
enum ResultadoRegistro { enviado, guardadoLocal }

/// Fichas del catálogo tal como las entrega `/catalogo/<ruta>`.
List<Enfermedad> fichasDeCatalogo(dynamic data) => [
      for (final e in (data as List<dynamic>))
        Enfermedad(
          id: e['codigo'].toString(),
          catalogoId: (e['id'] as num).toInt(),
          nombreComun: e['nombreComun']?.toString() ?? '',
          nombreCientifico: e['nombreCientifico']?.toString() ?? '',
          nivelImportancia: e['nivelImportancia']?.toString() ?? '',
        ),
    ];

/// DEF-24: sin red y el catálogo nunca se descargó en este teléfono.
class CatalogoSinDescargar extends ApiException {
  CatalogoSinDescargar(TipoAfectacion tipo)
      : super('Para registrar sin señal necesitas conectarte a internet una primera vez y abrir la app, así se guarda '
            'en el teléfono la lista de ${tipo.plural}. Después funciona sin conexión.');
}

/// Acceso a los datos de Sanidad. Lotes y plantas son del ERP (solo lectura); la bitácora
/// fitosanitaria (detecciones, tratamientos, seguimientos) es del backend de Sanidad.
class SanidadService {
  SanidadService({ApiClient? cliente}) : _client = cliente ?? ApiClient();

  final ApiClient _client; // backend de Sanidad (3010)
  // ERP agronómico (3006); con ApiConfig.lotesDeSanidad (temporal) lotes y plantas salen del backend de Sanidad.
  late final ApiClient _erp = ApiConfig.lotesDeSanidad ? _client : ApiClient.erp();
  String get _rutaLotes => ApiConfig.lotesDeSanidad ? '/modo-prueba/lotes' : '/lotes';

  static final _uuid = RegExp(r'^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$');

  /// uuid v4 para identificar un registro hecho en el teléfono (evita duplicados al reintentar).
  static String nuevoUuid() {
    final r = Random.secure();
    final b = List<int>.generate(16, (_) => r.nextInt(256));
    b[6] = (b[6] & 0x0f) | 0x40;
    b[8] = (b[8] & 0x3f) | 0x80;
    String h(int i) => b[i].toRadixString(16).padLeft(2, '0');
    return '${h(0)}${h(1)}${h(2)}${h(3)}-${h(4)}${h(5)}-${h(6)}${h(7)}-${h(8)}${h(9)}-${h(10)}${h(11)}${h(12)}${h(13)}${h(14)}${h(15)}';
  }

  /// El ERP puede entregar la lista directa o envuelta en {data: [...]}.
  List<dynamic> _lista(dynamic r) {
    if (r is List) return r;
    if (r is Map && r['data'] is List) return r['data'] as List<dynamic>;
    return const [];
  }

  Future<Map<String, dynamic>> _resumen({int? loteId}) async {
    try {
      final r = await _client.get('/fitosanitario/resumen${loteId != null ? '?lote_id=$loteId' : ''}');
      return (r as Map<String, dynamic>);
    } catch (e) {
      // LENT-01: en el paso local, sin conteos guardados se espera al servidor (no se pintan plantas «sanas» de más).
      if (e is SinCopiaLocal) rethrow;
      return const {}; // los conteos son un complemento: sin ellos igual se listan los lotes/plantas
    }
  }

  Map<String, dynamic> _conteos(Map<String, dynamic>? f) => {
        'totalRegistros': f?['enfermedades'] ?? 0,
        'totalPlagas': f?['plagas'] ?? 0,
        'afectacionesActivas': f?['activas'] ?? 0,
        'abiertas': f?['abiertas'] ?? 0,
        'enSeguimiento': f?['en_seguimiento'] ?? 0,
        'ultimoRegistro': fechaCortaIso(f?['ultima_enfermedad']),
        'ultimaPlaga': fechaCortaIso(f?['ultima_plaga']),
      };

  Future<List<Lote>> obtenerLotes() async {
    final res = await Future.wait([_erp.get(_rutaLotes), _resumen()]);
    final resumen = _porId(res[1]['lotes'], 'lote_id');
    final l = _lista(res[0]).map((e) {
      final m = Map<String, dynamic>.from(e as Map);
      return Lote.fromJson({
        ...m,
        'totalPlantas': m['total_plantas'] ?? m['cantidad_arboles'] ?? 0,
        ..._conteos(resumen[(m['id'] as num).toInt()]),
      });
    }).toList();
    l.sort((a, b) => compararNatural(a.codigoLote, b.codigoLote));
    return l;
  }

  Future<List<Planta>> obtenerPlantasPorLote(int loteId) async {
    final res = await Future.wait([_erp.get('$_rutaLotes/$loteId/plantas'), _resumen(loteId: loteId)]);
    final resumen = _porId(res[1]['plantas'], 'planta_id');
    final l = _lista(res[0]).map((e) {
      final m = Map<String, dynamic>.from(e as Map);
      // DEF-26: el ERP no incluye `lote_id` en la lista de plantas (lo usa como filtro, no lo devuelve) y
      // `Planta.fromJson` lo exige: sin él reventaba con «Null is not a subtype of num», con y sin conexión.
      // Lo pone quien pregunta, que es el único que lo sabe con certeza. Va delante de `...m` para que, si
      // algún día el servidor sí lo manda, gane el valor del servidor.
      return Planta.fromJson({'lote_id': loteId, ...m, ..._conteos(resumen[(m['id'] as num).toInt()])});
    }).toList();
    l.sort((a, b) => compararNatural(a.codigoPlanta, b.codigoPlanta));
    return l;
  }

  Map<int, Map<String, dynamic>> _porId(dynamic filas, String clave) => {
        for (final f in (filas as List<dynamic>? ?? const [])) (f[clave] as num).toInt(): Map<String, dynamic>.from(f as Map),
      };

  Future<List<Enfermedad>> obtenerCatalogoEnfermedades() => obtenerCatalogo(TipoAfectacion.enfermedad);

  /// Fichas ACTIVAS del catálogo para registrar ([tipo]: enfermedades o plagas).
  /// DEF-24: con red se descargan y se guardan en `catalogo_local`; sin red (o si se agota el tiempo) se leen de ahí.
  Future<List<Enfermedad>> obtenerCatalogo(TipoAfectacion tipo) async {
    if (sanidadSinConexion.value) {
      final local = await _catalogoLocal(tipo);
      if (local != null) return local;
    }
    try {
      // Fuente única: la tabla del catálogo (la misma contra la que el backend valida).
      final data = await _client.get('/catalogo/${tipo.ruta}', usarCache: false) as List<dynamic>;
      final fichas = fichasDeCatalogo(data);
      try {
        await AlmacenamientoLocal.instance.guardarCatalogo(tipo, fichas);
      } catch (_) {} // la copia es un complemento: la lista recién descargada sigue siendo válida
      return _ordenarCatalogo(fichas);
    } catch (e) {
      if (!ApiClient.esReintentable(e)) rethrow;
      final local = await _catalogoLocal(tipo);
      if (local != null) return local;
      throw CatalogoSinDescargar(tipo);
    }
  }

  Future<List<Enfermedad>?> _catalogoLocal(TipoAfectacion tipo) async {
    final g = await AlmacenamientoLocal.instance.leerCatalogo(tipo);
    if (g == null) return null;
    datosLocalesDesde.value = g.fecha ?? DateTime.fromMillisecondsSinceEpoch(0); // «Datos del …»
    return _ordenarCatalogo(g.fichas);
  }

  /// Las más graves primero (Muy alto → Bajo) y, a igual nivel, por nombre.
  static List<Enfermedad> _ordenarCatalogo(List<Enfermedad> l) => l
    ..sort((a, b) {
      final c = rangoNivel(a.nivelImportancia).compareTo(rangoNivel(b.nivelImportancia));
      return c != 0 ? c : a.nombreComun.toLowerCase().compareTo(b.nombreComun.toLowerCase());
    });

  /// Registra una detección. Si hay conexión se envía al servidor; si no la hay
  /// (sin red / tiempo agotado) se guarda en el dispositivo y se reenvía después.
  /// Los errores de validación del servidor (4xx) NO se guardan: se muestran.
  /// [fechaDeteccion] es el instante ISO-8601 (ver `instanteParaServidor`).
  Future<ResultadoRegistro> registrarAfectacion({
    required int loteId,
    required int plantaId,
    required int catalogoId,
    required String enfermedadId,
    required Severidad severidad,
    required String fechaDeteccion,
    required String observacion,
    required String enfermedadNombre,
    required String codigoLote,
    required String codigoPlanta,
    TipoAfectacion tipo = TipoAfectacion.enfermedad,
    int? tareaId,
    String? localId, // uuid del evento: el formulario ya dejó sus fotos en la cola con este valor
  }) async {
    final usuario = await AuthService.instance.obtenerUsuarioActual();
    if (usuario == null) {
      throw Exception('No hay una sesión activa. Vuelve a iniciar sesión.');
    }
    final ahora = DateTime.now();
    final registro = RegistroPendiente(
      localId: localId ?? nuevoUuid(),
      usuarioId: usuario.id,
      loteId: loteId,
      plantaId: plantaId,
      enfermedadId: enfermedadId,
      enfermedadNombre: enfermedadNombre,
      codigoLote: codigoLote,
      codigoPlanta: codigoPlanta,
      fechaDeteccion: fechaDeteccion,
      observacion: observacion,
      creadoEn: ahora.toIso8601String(),
      severidad: severidad.clave,
      catalogoId: catalogoId,
      tipo: tipo,
      tareaId: tareaId,
    );

    if (sanidadSinConexion.value) {
      await AlmacenamientoLocal.instance.agregarPendiente(registro); // sin esperar al servidor
      return ResultadoRegistro.guardadoLocal;
    }
    try {
      final eventoId = await enviarDeteccion(registro);
      await FotosEvidencia.instance.eventoGuardado(registro.localId, eventoId); // sus fotos, en segundo plano
      return ResultadoRegistro.enviado;
    } catch (e) {
      if (!ApiClient.esReintentable(e)) rethrow;
      await AlmacenamientoLocal.instance.agregarPendiente(registro);
      return ResultadoRegistro.guardadoLocal;
    }
  }

  /// Envía una detección y devuelve el id de la afectación creada (en la DETECCIÓN es también el id del evento).
  Future<int?> enviarDeteccion(RegistroPendiente r) async {
    var catalogoId = r.catalogoId;
    if (catalogoId == 0) {
      // Pendiente guardado por una versión anterior de la app: se busca la ficha por su código.
      final fichas = await obtenerCatalogo(r.tipo);
      final f = fichas.where((x) => x.id == r.enfermedadId).firstOrNull;
      if (f == null) throw ApiException('La ficha "${r.enfermedadNombre}" ya no existe en el catálogo.', statusCode: 400);
      catalogoId = f.catalogoId;
    }
    final res = await _client.post('/fitosanitario/afectaciones', {
      'planta_id': r.plantaId,
      'catalogo_id': catalogoId,
      if (r.tareaId != null) 'tarea_id': r.tareaId,
      'severidad': r.severidad,
      'fecha': _instante(r.fechaDeteccion),
      if (r.observacion.trim().isNotEmpty) 'observacion': r.observacion.trim(),
      if (_uuid.hasMatch(r.localId)) 'id_cliente': r.localId,
      if (_uuid.hasMatch(r.localId)) 'uuid': r.localId, // v13: uuid del evento (el mismo valor)
    });
    return idDelEvento(res, uuid: r.localId, esDeteccion: true);
  }

  /// Los pendientes de versiones anteriores guardaban solo el día (YYYY-MM-DD): se envía a mediodía de Ecuador.
  String _instante(String f) => f.contains('T') ? f : DateTime.utc(int.parse(f.substring(0, 4)), int.parse(f.substring(5, 7)), int.parse(f.substring(8, 10)), 17).toIso8601String();

  /// Días de reinspección por severidad (solo lectura). Se guarda en el teléfono como el catálogo, para usarse sin
  /// conexión. null si nunca se pudo descargar: entonces la reinspección queda «sin plazo definido».
  Future<PlazosReinspeccion?> plazosReinspeccion() async {
    try {
      return PlazosReinspeccion.deRespuesta(await _client.get('/fitosanitario/reinspeccion-dias'));
    } catch (e) {
      if (e is SinCopiaLocal) rethrow;
      return null;
    }
  }

  /// Afectaciones por tratar o en seguimiento de todos los lotes, con su línea de tiempo.
  Future<List<AfectacionEnfermedad>> afectacionesActivas() async {
    final data = await _client.get('/fitosanitario/afectaciones-abiertas') as List<dynamic>;
    return data.map((e) => AfectacionEnfermedad.fromJson(e as Map<String, dynamic>)).toList();
  }

  /// Afectaciones del lote con su línea de tiempo; sin red, las de la copia local.
  /// Incluye las detecciones aún sin enviar.
  Future<List<AfectacionEnfermedad>> afectacionesDelLote(int loteId) async => [
        ...await obtenerHistorialPorLote(loteId),
        ...await _deteccionesEnCola(loteId),
      ];

  /// Fila TRATAMIENTO de la bitácora. El gasto de stock va aparte, al ERP. [idCliente] evita duplicados al reintentar.
  /// Devuelve el id del evento (para sus fotos).
  Future<int?> registrarTratamiento({
    required int afectacionId,
    required int tareaId,
    required int insumoId,
    required double dosis,
    required String dosisUnidad,
    required String fecha,
    required String idCliente,
    String observacion = '',
  }) =>
      _client.post('/fitosanitario/afectaciones/$afectacionId/tratamientos', {
        'tarea_id': tareaId,
        'insumo_id': insumoId,
        'dosis': dosis,
        'dosis_unidad': dosisUnidad,
        'fecha': fecha,
        if (observacion.isNotEmpty) 'observacion': observacion,
        'id_cliente': idCliente,
        'uuid': idCliente,
      }).then((res) => idDelEvento(res, uuid: idCliente, esDeteccion: false));

  /// Fila SEGUIMIENTO de la bitácora: resultado y, si cambió, la nueva severidad. Devuelve el id del evento.
  Future<int?> registrarSeguimiento({
    required int afectacionId,
    required int tareaId,
    required ResultadoSeguimiento resultado,
    required String fecha,
    required String idCliente,
    Severidad? severidad,
    String observacion = '',
  }) =>
      _client.post('/fitosanitario/afectaciones/$afectacionId/seguimientos', {
        'tarea_id': tareaId,
        'resultado': resultado.clave,
        if (severidad != null) 'severidad': severidad.clave,
        'fecha': fecha,
        if (observacion.isNotEmpty) 'observacion': observacion,
        'id_cliente': idCliente,
        'uuid': idCliente,
      }).then((res) => idDelEvento(res, uuid: idCliente, esDeteccion: false));

  /// Eventos por enviar más las fotos que siguen en el teléfono (por subir o rechazadas, que hay que revisar).
  Future<int> contarPendientes() async {
    final u = await AuthService.instance.obtenerUsuarioActual();
    if (u == null) return 0;
    final eventos = await AlmacenamientoLocal.instance.contarPendientes(u.id);
    var fotos = 0;
    try {
      fotos = await AlmacenamientoLocal.instance.contarFotos(u.id, soloPorSubir: false);
    } catch (_) {}
    return eventos + fotos;
  }

  /// Pendientes del usuario; con [tipo] solo los de enfermedades o los de plagas.
  Future<List<RegistroPendiente>> obtenerPendientes({TipoAfectacion? tipo}) async {
    final u = await AuthService.instance.obtenerUsuarioActual();
    if (u == null) return [];
    final todos = await AlmacenamientoLocal.instance.pendientesDe(u.id);
    return tipo == null ? todos : todos.where((r) => r.tipo == tipo).toList();
  }

  RegistroPendiente _paso({
    required int usuarioId,
    required OperacionCola operacion,
    required String localId,
    required AfectacionEnfermedad? a,
    required TareaSanidad? tarea,
    required String nombre,
    required String fecha,
    String observacion = '',
    Map<String, dynamic>? carga,
    String? dependeDe,
    int? tareaId,
  }) =>
      RegistroPendiente(
        localId: localId,
        usuarioId: usuarioId,
        loteId: a?.loteId ?? tarea?.loteId ?? 0,
        plantaId: a?.plantaId ?? 0,
        enfermedadId: a?.enfermedadId ?? '',
        enfermedadNombre: nombre,
        codigoLote: a?.codigoLote ?? '',
        codigoPlanta: a?.codigoPlanta ?? '',
        fechaDeteccion: fecha,
        observacion: observacion,
        creadoEn: DateTime.now().toIso8601String(),
        tipo: a?.tipo ?? TipoAfectacion.enfermedad,
        tareaId: tareaId ?? tarea?.id,
        operacion: operacion,
        carga: carga,
        dependeDe: dependeDe,
      );

  Future<int> _usuarioId() async {
    final u = await AuthService.instance.obtenerUsuarioActual();
    if (u == null) throw Exception('No hay una sesión activa. Vuelve a iniciar sesión.');
    return u.id;
  }

  /// Guarda los pasos que falten de un tratamiento. Si la afectación aún no está en el servidor,
  /// el tratamiento espera a su detección; el gasto y finalizar van en cadena.
  Future<void> encolarTratamiento({
    required AfectacionEnfermedad afectacion,
    required int tareaId,
    required int insumoId,
    required String nombreInsumo,
    required double dosis,
    required String dosisUnidad,
    required double cantidadUsada,
    required String fecha,
    required String idCliente,
    String observacion = '',
    bool incluirTratamiento = true,
    bool incluirGasto = true,
  }) async {
    final u = await _usuarioId();
    final a = afectacion;
    final pasos = <RegistroPendiente>[];
    String? anterior;
    if (incluirTratamiento) {
      pasos.add(_paso(
        usuarioId: u,
        operacion: OperacionCola.tratamiento,
        localId: idCliente,
        a: a,
        tarea: null,
        tareaId: tareaId,
        nombre: nombreInsumo,
        fecha: fecha,
        observacion: observacion,
        dependeDe: a.idLocal,
        carga: {if (a.idLocal == null) 'afectacion_id': a.registroId, 'insumo_id': insumoId, 'dosis': dosis, 'dosis_unidad': dosisUnidad},
      ));
      anterior = idCliente;
    }
    if (incluirGasto) {
      final id = nuevoUuid();
      pasos.add(_paso(usuarioId: u, operacion: OperacionCola.gastoInsumo, localId: id, a: a, tarea: null, tareaId: tareaId, nombre: nombreInsumo, fecha: fecha, dependeDe: anterior, carga: {'insumo_id': insumoId, 'cantidad_usada': cantidadUsada}));
      anterior = id;
    }
    pasos.add(_paso(usuarioId: u, operacion: OperacionCola.finalizarTarea, localId: nuevoUuid(), a: a, tarea: null, tareaId: tareaId, nombre: 'Tratamiento', fecha: fecha, dependeDe: anterior, carga: {'fecha': DateTime.now().toUtc().toIso8601String()}));
    await AlmacenamientoLocal.instance.agregarPendientes(pasos);
  }

  /// Guarda una reinspección; si la afectación aún no está en el servidor, espera a su detección.
  Future<void> encolarSeguimiento({
    required AfectacionEnfermedad afectacion,
    required int tareaId,
    required ResultadoSeguimiento resultado,
    required String fecha,
    required String idCliente,
    Severidad? severidad,
    String observacion = '',
  }) async {
    final a = afectacion;
    await AlmacenamientoLocal.instance.agregarPendiente(_paso(
      usuarioId: await _usuarioId(),
      operacion: OperacionCola.seguimiento,
      localId: idCliente,
      a: a,
      tarea: null,
      tareaId: tareaId,
      nombre: a.enfermedad ?? a.tipo.titulo,
      fecha: fecha,
      observacion: observacion,
      dependeDe: a.idLocal,
      carga: {if (a.idLocal == null) 'afectacion_id': a.registroId, 'resultado': resultado.clave, if (severidad != null) 'severidad': severidad.clave},
    ));
  }

  /// Envía una reinspección guardada en la cola. Devuelve el id del evento.
  Future<int?> enviarSeguimiento(RegistroPendiente r) {
    final c = r.carga!;
    return registrarSeguimiento(
      afectacionId: (c['afectacion_id'] as num).toInt(),
      tareaId: r.tareaId!,
      resultado: ResultadoSeguimiento.deClave(c['resultado'] as String?)!,
      severidad: Severidad.deClave(c['severidad'] as String?),
      fecha: r.fechaDeteccion,
      observacion: r.observacion,
      idCliente: r.localId,
    );
  }

  /// Guarda finalizar una labor: se envía cuando llegue todo lo que esa labor tiene en la cola.
  Future<void> encolarFinalizar(TareaSanidad tarea) async {
    final ahora = DateTime.now().toUtc().toIso8601String();
    await AlmacenamientoLocal.instance.agregarPendiente(_paso(
      usuarioId: await _usuarioId(),
      operacion: OperacionCola.finalizarTarea,
      localId: nuevoUuid(),
      a: null,
      tarea: tarea,
      nombre: tarea.tipo,
      fecha: ahora,
      carga: {'fecha': ahora},
    ));
  }

  /// Labores con finalizar en la cola: para el usuario ya están hechas. DEF-18: si el ERP rechazó el finalizar (p. ej.
  /// 422 sin las fotos mínimas) la labor sigue abierta en el ERP y vuelve a la lista para completarla.
  Future<Set<int>> laboresEnCola() async => (await obtenerPendientes())
      .where((r) => r.operacion == OperacionCola.finalizarTarea && r.tareaId != null && !r.conError)
      .map((r) => r.tareaId!)
      .toSet();

  /// Detecciones aún sin enviar de un lote, como afectaciones sobre las que se puede trabajar.
  Future<List<AfectacionEnfermedad>> _deteccionesEnCola(int loteId) async {
    final lista = (await obtenerPendientes()).where((r) => r.esDeteccion && r.loteId == loteId).toList();
    return [
      for (var i = 0; i < lista.length; i++)
        AfectacionEnfermedad(
          tipo: lista[i].tipo,
          registroId: -(i + 1),
          idLocal: lista[i].localId,
          tareaId: lista[i].tareaId,
          loteId: loteId,
          plantaId: lista[i].plantaId,
          codigoPlanta: lista[i].codigoPlanta,
          codigoLote: lista[i].codigoLote,
          enfermedadId: lista[i].enfermedadId,
          enfermedad: lista[i].enfermedadNombre,
          fechaDeteccion: fechaEcuador(lista[i].fechaDeteccion),
          observacion: lista[i].observacion,
          estadoRegistro: 'REGISTRADO',
          severidad: lista[i].severidad,
          severidadInicial: lista[i].severidad,
        ),
    ];
  }

  /// Historial completo de una planta: enfermedades y plagas juntas, del más reciente al más antiguo
  /// (sin las anuladas). Con conexión se descargan y se guardan en SQLite; sin ella se leen de la copia local.
  Future<List<AfectacionEnfermedad>> obtenerHistorialPorPlanta(int plantaId, {int? loteId}) =>
      _historial(plantaId: plantaId, loteDePlanta: loteId);

  Future<List<AfectacionEnfermedad>> obtenerHistorialPorLote(int loteId) =>
      _historial(loteId: loteId);

  Future<List<AfectacionEnfermedad>> _historial({int? plantaId, int? loteId, int? loteDePlanta}) async {
    assert((plantaId == null) != (loteId == null));
    final filtro = plantaId != null ? 'planta_id=$plantaId' : 'lote_id=$loteId';
    // LENT-01: paso local de CargaLocalPrimero: la copia del teléfono, sin red.
    if (enLecturaSoloLocal) {
      final todo = <AfectacionEnfermedad>[];
      for (final t in TipoAfectacion.values) {
        final local = await AlmacenamientoLocal.instance.leerRegistros(plantaId: plantaId, loteId: loteId, loteDePlanta: loteDePlanta, tipo: t);
        if (local == null) throw const SinCopiaLocal();
        todo.addAll(local);
      }
      final copia = await AlmacenamientoLocal.instance.leerCacheConFecha(AlmacenamientoLocal.claveDescarga(plantaId: plantaId, loteId: loteId)) ??
          await AlmacenamientoLocal.instance.leerCacheConFecha(AlmacenamientoLocal.claveDescarga(loteId: loteDePlanta));
      anotarLecturaLocal(copia?.fecha);
      return _ordenar(todo);
    }
    try {
      final data = await _client.get('/fitosanitario/afectaciones?$filtro&estado=ABIERTA,EN_SEGUIMIENTO,RESUELTA', usarCache: false) as List<dynamic>;
      final lista = data.map((e) => AfectacionEnfermedad.fromJson(e as Map<String, dynamic>)).toList();
      for (final t in TipoAfectacion.values) {
        final deTipo = lista.where((a) => a.tipo == t).toList();
        await AlmacenamientoLocal.instance.guardarRegistros(deTipo, plantaId: plantaId, loteId: loteId, tipo: t);
        await AlmacenamientoLocal.instance.marcarDescargado(plantaId: plantaId, loteId: loteId, tipo: t);
      }
      return _ordenar(lista);
    } catch (e) {
      if (!ApiClient.esReintentable(e)) rethrow;
      final todo = <AfectacionEnfermedad>[];
      for (final t in TipoAfectacion.values) {
        final local = await AlmacenamientoLocal.instance.leerRegistros(plantaId: plantaId, loteId: loteId, loteDePlanta: loteDePlanta, tipo: t);
        if (local == null) rethrow;
        todo.addAll(local);
      }
      final copia = await AlmacenamientoLocal.instance.leerCacheConFecha(AlmacenamientoLocal.claveDescarga(plantaId: plantaId, loteId: loteId)) ??
          await AlmacenamientoLocal.instance.leerCacheConFecha(AlmacenamientoLocal.claveDescarga(loteId: loteDePlanta));
      datosLocalesDesde.value = copia?.fecha ?? DateTime.fromMillisecondsSinceEpoch(0);
      return _ordenar(todo);
    }
  }

  List<AfectacionEnfermedad> _ordenar(List<AfectacionEnfermedad> l) {
    l.sort((x, y) {
      final c = (y.fechaDeteccion ?? '').compareTo(x.fechaDeteccion ?? '');
      return c != 0 ? c : y.registroId.compareTo(x.registroId);
    });
    return l;
  }
}
