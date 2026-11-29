/// Estados de una foto en la cola del teléfono.
class EstadoFoto {
  EstadoFoto._();
  static const pendiente = 'pendiente'; // espera a su evento o a su próximo intento
  static const enviando = 'enviando';
  static const rechazada = 'rechazada'; // el ERP la rechazó (400, 403, 409, 413, 415, 422): no se reintenta
}

/// DEF-22: `evento_local_id` de la foto del lote de una labor (no hay evento). Así no hace falta otra columna.
const prefijoFotoDeLabor = 'labor:';
String eventoLocalDeLabor(int tareaId) => '$prefijoFotoDeLabor$tareaId';

/// Foto de evidencia tomada en el teléfono y aún no subida al ERP. Se guarda en SQLite y el archivo en la
/// carpeta privada de la app, así sobrevive a que se cierre la app. Se borra solo al recibir 200 o 201.
class FotoPendiente {
  FotoPendiente({
    required this.uuid,
    required this.usuarioId,
    required this.ruta,
    required this.eventoLocalId,
    required this.tomadaEn,
    this.eventoId,
    this.tareaId,
    this.estado = EstadoFoto.pendiente,
    this.intentos = 0,
    this.proximoIntento,
    this.error,
    this.descripcion = '',
  });

  final String uuid; // v4, generado al tomarla: reenviarla no la duplica en el ERP
  final int usuarioId;
  final String ruta; // archivo JPEG ya comprimido
  final String eventoLocalId; // uuid del evento (id_cliente) al que pertenece
  final int? eventoId; // id del evento en fito_afectaciones; null mientras el evento no llegue al servidor
  final int? tareaId; // labor del evento: sus fotos se suben antes de finalizarla
  final String tomadaEn; // ISO 8601 con la zona del teléfono, p. ej. 2026-11-23T08:14:05-05:00
  final String estado;
  final int intentos;
  final DateTime? proximoIntento;
  final String? error; // motivo en español si el ERP la rechazó
  final String descripcion; // «Detección · F3 · C4»: para mostrarla en Pendientes

  bool get rechazada => estado == EstadoFoto.rechazada;

  /// DEF-22: foto del lote de una inspección sin hallazgos. No pertenece a ningún evento: se sube con `tarea_id`.
  bool get esDeLabor => eventoLocalId.startsWith(prefijoFotoDeLabor);

  Map<String, Object?> aFila() => {
        'uuid': uuid,
        'usuario_id': usuarioId,
        'ruta': ruta,
        'evento_local_id': eventoLocalId,
        'evento_id': eventoId,
        'tarea_id': tareaId,
        'tomada_en': tomadaEn,
        'estado': estado,
        'intentos': intentos,
        'proximo_intento': proximoIntento?.toIso8601String(),
        'error': error,
        'descripcion': descripcion,
      };

  factory FotoPendiente.deFila(Map<String, Object?> f) => FotoPendiente(
        uuid: f['uuid'] as String,
        usuarioId: f['usuario_id'] as int,
        ruta: f['ruta'] as String,
        eventoLocalId: f['evento_local_id'] as String,
        eventoId: f['evento_id'] as int?,
        tareaId: f['tarea_id'] as int?,
        tomadaEn: f['tomada_en'] as String,
        estado: (f['estado'] as String?) ?? EstadoFoto.pendiente,
        intentos: (f['intentos'] as int?) ?? 0,
        proximoIntento: DateTime.tryParse((f['proximo_intento'] as String?) ?? ''),
        error: f['error'] as String?,
        descripcion: (f['descripcion'] as String?) ?? '',
      );
}

/// Ficha de una foto ya guardada en el ERP (respuesta de POST y GET /agronomia/evidencias).
class FotoEvidencia {
  FotoEvidencia({
    required this.id,
    required this.uuid,
    required this.url,
    required this.urlMiniatura,
    this.afectacionEventoId,
    this.usuarioId,
    this.ancho,
    this.alto,
    this.tamanoBytes,
    this.tomadaEn,
    this.oculta = false,
    this.motivoOcultar,
  });

  final int id;
  final String uuid;
  final String url; // /agronomia/evidencias/15/archivo
  final String urlMiniatura;
  final int? afectacionEventoId;
  final int? usuarioId;
  final int? ancho;
  final int? alto;
  final int? tamanoBytes;
  final String? tomadaEn;
  final bool oculta; // el docente la ocultó
  final String? motivoOcultar;

  static int? _entero(dynamic v) => v is num ? v.toInt() : int.tryParse(v?.toString() ?? '');

  factory FotoEvidencia.fromJson(Map<String, dynamic> j) {
    final id = _entero(j['id'])!;
    return FotoEvidencia(
      id: id,
      uuid: j['uuid']?.toString() ?? '',
      url: j['url']?.toString() ?? '/agronomia/evidencias/$id/archivo',
      urlMiniatura: j['url_miniatura']?.toString() ?? '/agronomia/evidencias/$id/archivo?tam=miniatura',
      afectacionEventoId: _entero(j['afectacion_evento_id']),
      usuarioId: _entero(j['usuario_id']),
      ancho: _entero(j['ancho']),
      alto: _entero(j['alto']),
      tamanoBytes: _entero(j['tamano_bytes']),
      tomadaEn: j['tomada_en']?.toString(),
      oculta: j['oculta'] == true,
      motivoOcultar: j['motivo_ocultar']?.toString(),
    );
  }
}
