import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';
import 'package:flutter/foundation.dart' show ValueNotifier, debugPrint, visibleForTesting;
import 'package:flutter_image_compress/flutter_image_compress.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';
import '../models/foto_evidencia.dart';
import 'almacenamiento_local.dart';
import 'api_client.dart';
import 'auth_service.dart';
import 'sanidad_service.dart';

/// Fotos de evidencia de los eventos de Sanidad (contrato «Fotos de evidencia» de García, v13).
///
/// Orden obligatorio: primero el backend de Sanidad guarda el evento y devuelve su id; después la app sube cada foto
/// DIRECTO al ERP (`POST /agronomia/evidencias`, con el token del usuario) con `afectacion_evento_id`. El backend de
/// Sanidad no reenvía archivos. Registrar un evento nunca falla porque falle una foto: la foto queda en la cola.

// ───────────────────────── reglas puras (se prueban sin teléfono) ─────────────────────────

/// Lado mayor de la foto que se sube y calidad JPEG (contrato: 1600 px, calidad 80 → 200–500 KB).
const int ladoMaximoFoto = 1600;
const int calidadFoto = 80;

/// Si aun así pesa más que esto se vuelve a comprimir con menos calidad (la prueba de aceptación pide < 600 KB).
const int bytesMaximoFoto = 600 * 1024;

/// Máximo de fotos visibles por evento (lo controla el ERP; aquí solo se avisa antes).
const int maximoFotosPorEvento = 5;

/// Medidas de un JPEG leyendo su cabecera (marcador SOF), sin decodificar la imagen. Null si no es un JPEG.
({int ancho, int alto})? medidasJpeg(Uint8List b) {
  if (b.length < 4 || b[0] != 0xFF || b[1] != 0xD8) return null;
  var i = 2;
  while (i + 9 < b.length) {
    if (b[i] != 0xFF) {
      i++;
      continue;
    }
    final m = b[i + 1];
    if (m == 0xD8 || m == 0x01 || (m >= 0xD0 && m <= 0xD7) || m == 0xFF) {
      i += m == 0xFF ? 1 : 2;
      continue;
    }
    final largo = (b[i + 2] << 8) | b[i + 3];
    final esSof = m >= 0xC0 && m <= 0xCF && m != 0xC4 && m != 0xC8 && m != 0xCC;
    if (esSof) return (alto: (b[i + 5] << 8) | b[i + 6], ancho: (b[i + 7] << 8) | b[i + 8]);
    i += 2 + largo;
  }
  return null;
}

/// Lo que se le pasa a flutter_image_compress como minWidth y minHeight para que el lado MAYOR quede en [maximo].
/// El plugin escala por min(ancho / minWidth, alto / minHeight) (nunca agranda). Con los dos iguales al lado menor
/// × maximo / lado mayor, la escala es exactamente lado mayor / maximo, esté la foto vertical u horizontal.
int ladoParaComprimir(int ancho, int alto, {int maximo = ladoMaximoFoto}) {
  final mayor = max(ancho, alto);
  final menor = min(ancho, alto);
  if (mayor <= maximo) return menor; // ya cabe: escala 1
  return max(1, (menor * maximo / mayor).floor());
}

/// Instante ISO 8601 con la zona del teléfono, p. ej. 2026-11-23T08:14:05-05:00 (lo pide el contrato en tomada_en).
String isoConZona(DateTime t) {
  String dos(int n) => n.toString().padLeft(2, '0');
  final o = t.timeZoneOffset;
  final signo = o.isNegative ? '-' : '+';
  final h = o.inMinutes.abs() ~/ 60;
  final m = o.inMinutes.abs() % 60;
  return '${t.year.toString().padLeft(4, '0')}-${dos(t.month)}-${dos(t.day)}T${dos(t.hour)}:${dos(t.minute)}:${dos(t.second)}$signo${dos(h)}:${dos(m)}';
}

/// Qué hacer con una foto según lo que respondió el ERP.
enum AccionFoto { subida, reintentar, rechazada }

/// Contrato: 200/201 subida (se borra del teléfono); 404 (el evento aún no llega), 429, 401 (ya se renovó la sesión una
/// vez) y 5xx (ERP caído o base sin la v13: 503) se reintentan; 400, 403, 409, 413, 415 y 422 no se reintentan.
AccionFoto accionPara(int codigo) {
  if (codigo == 200 || codigo == 201) return AccionFoto.subida;
  if (const {400, 403, 409, 413, 415, 422}.contains(codigo)) return AccionFoto.rechazada;
  return AccionFoto.reintentar; // 401, 404, 408, 429, 5xx y cualquier otro: mejor esperar que perder la foto
}

/// Mensaje en español de un rechazo, para el estudiante. [deLabor]: foto del lote de una labor (DEF-22).
String mensajeRechazoFoto(int codigo, {bool deLabor = false}) => switch (codigo) {
      400 => 'El servidor no aceptó los datos de la foto. Avisa al docente.',
      403 when deLabor => 'Solo el estudiante asignado a esta labor puede subir la foto del lote.',
      403 => 'No puedes subir fotos a un registro de otra persona.',
      409 => 'Ese registro ya no acepta fotos: fue anulado (las fotos anteriores quedan en el historial).',
      413 => 'La foto pesa más de 5 MB y el servidor no la acepta.',
      415 => 'El archivo no es una imagen válida.',
      422 when deLabor => 'Esta labor ya tiene $maximoFotosPorEvento fotos, que es el máximo por labor.',
      422 => 'Ese registro ya tiene $maximoFotosPorEvento fotos visibles, que es el máximo.',
      _ => 'El servidor no aceptó la foto. Avisa al docente.', // MSG-01: sin el código
    };

/// Campos de `POST /agronomia/evidencias` para una foto de la cola. Contrato: `afectacion_evento_id` para la foto de
/// un evento; DEF-22: `tarea_id` (y nunca los dos, da 400) para la foto del lote de una inspección sin hallazgos.
Map<String, String> camposDeSubida(FotoPendiente f) => {
      'uuid': f.uuid,
      if (f.esDeLabor) 'tarea_id': '${f.tareaId}' else 'afectacion_evento_id': '${f.eventoId}',
      'tomada_en': f.tomadaEn,
    };

/// DEF-22: ¿hay que pedir la foto del lote antes de finalizar? Solo si la labor no tiene ningún evento (si tiene, el
/// mínimo se cumple con sus fotos) y al ERP aún le falta alguna que no esté ya en el teléfono. Sin el dato del ERP
/// (sin conexión) se pide si no hay ninguna foto del lote en camino.
bool necesitaFotoDelLote({required int eventos, required int? faltantesErp, required int fotosLoteEnCola}) {
  if (eventos > 0) return false;
  if (faltantesErp == null) return fotosLoteEnCola == 0;
  return faltantesErp - fotosLoteEnCola > 0;
}

/// DEF-14: aviso para una foto que se reintentará, cuando el motivo no es del estudiante (contrato: 503 = «avisar»).
/// Null si no hay nada que decir (404 sin señal, 429, cortes de red).
String? avisoReintentoFoto(int codigo) => switch (codigo) {
      // MSG-01: sin «ERP», versiones ni códigos; lo que tranquiliza es saber que la foto no se perdió.
      503 => 'El sistema de labores todavía no recibe fotos. La foto espera guardada en el teléfono; avisa al docente.',
      >= 500 => 'El servidor tuvo un problema. La foto espera guardada en el teléfono y se enviará sola más tarde.',
      _ => null,
    };

/// Espera antes del siguiente intento: 30 s, 2 min y luego cada 10 min (y al volver la conexión).
Duration esperaTras(int intentos) => switch (intentos) {
      <= 1 => const Duration(seconds: 30),
      2 => const Duration(minutes: 2),
      _ => const Duration(minutes: 10),
    };

/// Fotos que pide el evento. Con labor: `fotos_minimas` de su tipo. Sin labor: opcionales. En toda DETECCIÓN se pide
/// al menos una (recomendación del contrato).
int fotosMinimasDelEvento({required bool esDeteccion, int? fotosMinimasDeLaLabor}) {
  final deLabor = fotosMinimasDeLaLabor ?? 0;
  return esDeteccion ? max(1, deLabor) : deLabor;
}

/// Id del evento recién guardado en la respuesta del backend de Sanidad: `evento.id` (desde la v13); si el backend es
/// anterior, en la DETECCIÓN el id del evento es el de la afectación, y en los demás se busca por su uuid.
int? idDelEvento(dynamic respuesta, {required String uuid, required bool esDeteccion}) {
  if (respuesta is! Map) return null;
  final ev = respuesta['evento'];
  if (ev is Map && ev['id'] is num) return (ev['id'] as num).toInt();
  final eventos = respuesta['eventos'];
  if (eventos is List) {
    for (final e in eventos) {
      if (e is Map && e['uuid']?.toString() == uuid && e['id'] is num) return (e['id'] as num).toInt();
    }
  }
  return esDeteccion && respuesta['id'] is num ? (respuesta['id'] as num).toInt() : null;
}

// ───────────────────────── foto recién tomada ─────────────────────────

/// Foto tomada en un formulario, ya comprimida, que aún no está en la cola (el usuario puede quitarla).
class FotoTomada {
  FotoTomada({required this.uuid, required this.ruta, required this.tomadaEn, this.bytes = 0, this.ancho, this.alto});
  final String uuid;
  final String ruta;
  final String tomadaEn;
  final int bytes;
  final int? ancho;
  final int? alto;
}

/// Comprime: devuelve los bytes JPEG del archivo con el lado menor [lado] y la [calidad] dada, sin EXIF.
typedef Compresor = Future<Uint8List?> Function(String origen, int lado, int calidad);

Future<Uint8List?> _comprimirConPlugin(String origen, int lado, int calidad) => FlutterImageCompress.compressWithFile(
      origen,
      minWidth: lado,
      minHeight: lado,
      quality: calidad,
      format: CompressFormat.jpeg,
      keepExif: false, // sin ubicación ni datos de la cámara (el ERP también los borra)
      autoCorrectionAngle: true,
    );

// ───────────────────────── servicio ─────────────────────────

/// Resumen de una subida de fotos.
class ResumenFotos {
  const ResumenFotos({this.subidas = 0, this.rechazadas = 0, this.enEspera = 0});
  final int subidas;
  final int rechazadas;
  final int enEspera;
}

class FotosEvidencia {
  FotosEvidencia({ApiClient? erp, ImagePicker? camara, Compresor? compresor, Future<Directory> Function()? carpeta})
      : _erp = erp ?? ApiClient.erp(),
        _camara = camara ?? ImagePicker(),
        _comprimir = compresor ?? _comprimirConPlugin,
        _carpetaBase = carpeta ?? getApplicationDocumentsDirectory;

  static FotosEvidencia instance = FotosEvidencia();

  /// Las pruebas cambian el servicio por uno con el cliente y la carpeta falsos.
  @visibleForTesting
  static set instanciaDePrueba(FotosEvidencia f) => instance = f;

  final ApiClient _erp;
  final ImagePicker _camara;
  final Compresor _comprimir;
  final Future<Directory> Function() _carpetaBase;
  AlmacenamientoLocal get _local => AlmacenamientoLocal.instance;

  /// Último rechazo del ERP, para avisarlo en la pantalla que esté abierta.
  final ValueNotifier<String?> ultimoRechazo = ValueNotifier<String?>(null);

  bool _subiendo = false;

  /// Última subida lanzada en segundo plano (las pruebas la esperan).
  @visibleForTesting
  Future<ResumenFotos>? enSegundoPlano;

  Future<Directory> _carpeta() async {
    final d = Directory('${(await _carpetaBase()).path}/evidencias');
    if (!await d.exists()) await d.create(recursive: true);
    return d;
  }

  /// Abre la cámara (no la galería: la evidencia se toma en el momento), comprime a 1600 px y JPEG 80, y la deja en la
  /// carpeta privada de la app con su uuid. Null si el usuario canceló.
  Future<FotoTomada?> tomarFoto() async {
    final x = await _camara.pickImage(source: ImageSource.camera, requestFullMetadata: false);
    if (x == null) return null;
    final tomada = DateTime.now();
    try {
      return await prepararFoto(x.path, tomadaEn: tomada);
    } finally {
      try {
        await File(x.path).delete(); // el original de la cámara (3–5 MB) no se guarda
      } catch (_) {}
    }
  }

  /// Comprime [origen] y lo guarda como `<uuid>.jpg`. Lado mayor ≤ 1600 px; si pasa de 600 KB, se baja la calidad.
  Future<FotoTomada> prepararFoto(String origen, {DateTime? tomadaEn}) async {
    final uuid = SanidadService.nuevoUuid();
    final carpeta = await _carpeta();
    Uint8List? salida;
    for (final calidad in [calidadFoto, 70, 60]) {
      salida = await _aJpeg(origen, calidad, '${carpeta.path}/$uuid.tmp.jpg');
      if (salida.length <= bytesMaximoFoto) break;
    }
    final destino = File('${carpeta.path}/$uuid.jpg');
    await destino.writeAsBytes(salida!, flush: true);
    final ms = medidasJpeg(salida);
    return FotoTomada(uuid: uuid, ruta: destino.path, tomadaEn: isoConZona(tomadaEn ?? DateTime.now()), bytes: salida.length, ancho: ms?.ancho, alto: ms?.alto);
  }

  /// JPEG con el lado mayor ≤ 1600 px. Si el original no es JPEG (no se pueden leer sus medidas) o el resultado aún
  /// es más grande, se repite sobre el JPEG obtenido, que ya tiene medidas conocidas.
  Future<Uint8List> _aJpeg(String origen, int calidad, String temporal) async {
    var ruta = origen;
    try {
      for (var paso = 0; paso < 3; paso++) {
        final m = medidasJpeg(await File(ruta).readAsBytes());
        final lado = m == null ? ladoMaximoFoto : ladoParaComprimir(m.ancho, m.alto);
        final salida = await _comprimir(ruta, lado, calidad);
        if (salida == null) break;
        final ms = medidasJpeg(salida);
        if (ms == null || max(ms.ancho, ms.alto) <= ladoMaximoFoto) return salida;
        await File(temporal).writeAsBytes(salida, flush: true);
        ruta = temporal;
      }
    } finally {
      try {
        if (await File(temporal).exists()) await File(temporal).delete();
      } catch (_) {}
    }
    throw Exception('No se pudo procesar la foto. Inténtalo de nuevo.');
  }

  /// Quita una foto del formulario antes de guardarlo.
  Future<void> descartarTomada(FotoTomada f) async {
    try {
      await File(f.ruta).delete();
    } catch (_) {}
  }

  /// Deja las fotos en la cola persistente ANTES de enviar su evento: si la app se cierra, no se pierden.
  Future<void> encolar(List<FotoTomada> fotos, {required String eventoLocalId, int? tareaId, String descripcion = ''}) async {
    if (fotos.isEmpty) return;
    final u = await AuthService.instance.obtenerUsuarioActual();
    if (u == null) return;
    await _local.agregarFotos([
      for (final f in fotos)
        FotoPendiente(uuid: f.uuid, usuarioId: u.id, ruta: f.ruta, eventoLocalId: eventoLocalId, tomadaEn: f.tomadaEn, tareaId: tareaId, descripcion: descripcion),
    ]);
  }

  /// El servidor rechazó el evento (p. ej. un dato inválido): sus fotos salen de la cola, pero los archivos quedan para
  /// que el formulario las vuelva a usar al corregir y guardar.
  Future<void> sacarDeLaCola(String eventoLocalId) async {
    for (final f in await enTelefono(eventoLocalId: eventoLocalId)) {
      await _local.quitarFoto(f.uuid);
    }
  }

  /// El evento ya está en el servidor: sus fotos reciben su id y se intentan subir. Nunca lanza: una foto que falla
  /// queda en la cola y el evento sigue registrado. Con [esperar] en false sube en segundo plano.
  Future<void> eventoGuardado(String eventoLocalId, int? eventoId, {bool esperar = false}) async {
    if (eventoId == null) return;
    try {
      await _local.asignarEventoAFotos(eventoLocalId, eventoId);
      final subida = subir(forzar: true, eventoId: eventoId);
      enSegundoPlano = subida;
      if (esperar) await subida.timeout(const Duration(seconds: 25), onTimeout: () => const ResumenFotos());
    } catch (e) {
      debugPrint('[fotos] no se pudieron preparar las fotos del evento $eventoId: $e');
    }
  }

  /// Sube las fotos cuyo evento ya tiene id. Respeta la espera creciente salvo con [forzar] (al volver la conexión o
  /// con «Sincronizar ahora»). Con [tareaId] o [eventoId], solo esas. Nunca lanza.
  Future<ResumenFotos> subir({bool forzar = false, int? tareaId, int? eventoId}) async {
    if (_subiendo) return const ResumenFotos();
    _subiendo = true;
    var subidas = 0;
    var rechazadas = 0;
    try {
      final u = await AuthService.instance.obtenerUsuarioActual();
      if (u == null) return const ResumenFotos();
      await _local.reiniciarFotosEnviando(u.id);
      final ahora = DateTime.now();
      for (final f in await _local.fotosDe(u.id)) {
        // DEF-22: la foto del lote no espera ningún evento: entra a subir de inmediato con su tarea_id.
        if (f.rechazada || (f.eventoId == null && !f.esDeLabor)) continue;
        if (tareaId != null && f.tareaId != tareaId) continue;
        if (eventoId != null && f.eventoId != eventoId) continue;
        if (!forzar && f.proximoIntento != null && f.proximoIntento!.isAfter(ahora)) continue;
        final r = await _subirUna(f);
        if (r == AccionFoto.subida) subidas++;
        if (r == AccionFoto.rechazada) rechazadas++;
        if (r == null) break; // sin conexión con el ERP: las demás esperan
      }
      return ResumenFotos(subidas: subidas, rechazadas: rechazadas, enEspera: await _local.contarFotos(u.id));
    } catch (e) {
      debugPrint('[fotos] error al subir: $e');
      return ResumenFotos(subidas: subidas, rechazadas: rechazadas);
    } finally {
      _subiendo = false;
    }
  }

  /// Devuelve la acción aplicada, o null si no hubo conexión.
  Future<AccionFoto?> _subirUna(FotoPendiente f) async {
    if (!await File(f.ruta).exists()) {
      // El archivo ya no está (se limpió la memoria de la app): no hay nada que subir.
      await _local.actualizarFoto(f.uuid, estado: EstadoFoto.rechazada, error: 'El archivo de la foto ya no está en el teléfono.');
      return AccionFoto.rechazada;
    }
    await _local.actualizarFoto(f.uuid, estado: EstadoFoto.enviando);
    try {
      final res = await _erp.subirArchivo('/evidencias', campoArchivo: 'archivo', rutaArchivo: f.ruta, campos: camposDeSubida(f));
      var accion = accionPara(res.statusCode);
      // DEF-20: con la contraseña temporal el ERP da 403 a todo; no es «registro de otra persona»: la foto espera y se
      // lleva al usuario a cambiar la contraseña.
      if (AuthService.esClaveTemporal(res.statusCode, mensajeDelServidor(decodificar(res.body)))) {
        await AuthService.instance.irACambiarClave();
        accion = AccionFoto.reintentar;
      }
      switch (accion) {
        case AccionFoto.subida:
          await _local.quitarFoto(f.uuid); // solo con 200 o 201 se borra del teléfono
          try {
            await File(f.ruta).delete();
          } catch (_) {}
        case AccionFoto.rechazada:
          final msg = mensajeRechazoFoto(res.statusCode, deLabor: f.esDeLabor);
          await _local.actualizarFoto(f.uuid, estado: EstadoFoto.rechazada, error: msg, sumarIntento: true);
          ultimoRechazo.value = '${f.descripcion.isEmpty ? 'Foto' : 'Foto de ${f.descripcion}'}: $msg';
        case AccionFoto.reintentar:
          await _local.actualizarFoto(f.uuid,
              estado: EstadoFoto.pendiente, error: avisoReintentoFoto(res.statusCode), proximoIntento: DateTime.now().add(esperaTras(f.intentos + 1)), sumarIntento: true);
      }
      return accion;
    } catch (e) {
      await _local.actualizarFoto(f.uuid, estado: EstadoFoto.pendiente, proximoIntento: DateTime.now().add(esperaTras(f.intentos + 1)), sumarIntento: true);
      return ApiClient.esErrorDeRed(e) ? null : AccionFoto.reintentar;
    }
  }

  /// DEF-18: fotos de una labor que aún esperan en el teléfono para subir (no cuentan las rechazadas).
  Future<int> porSubirDeLabor(int tareaId) async {
    final u = await AuthService.instance.obtenerUsuarioActual();
    if (u == null) return 0;
    return (await _local.fotosDe(u.id)).where((f) => f.tareaId == tareaId && !f.rechazada).length;
  }

  /// Fotos del usuario que siguen en el teléfono (por subir o rechazadas).
  Future<List<FotoPendiente>> enTelefono({String? eventoLocalId, int? eventoId}) async {
    final u = await AuthService.instance.obtenerUsuarioActual();
    if (u == null) return const [];
    return _local.fotosDe(u.id, eventoLocalId: eventoLocalId, eventoId: eventoId);
  }

  /// Borra del teléfono una foto que el ERP rechazó (o la de un evento que se descartó).
  Future<void> quitarDelTelefono(FotoPendiente f) async {
    await _local.quitarFoto(f.uuid);
    try {
      await File(f.ruta).delete();
    } catch (_) {}
  }

  /// Al descartar eventos de la cola, sus fotos se van con ellos.
  Future<void> quitarDeEventos(Iterable<String> eventosLocales) async {
    for (final id in eventosLocales) {
      for (final f in await enTelefono(eventoLocalId: id)) {
        await quitarDelTelefono(f);
      }
    }
  }

  /// Fotos ya guardadas en el ERP de un evento. Las ocultas vienen con `oculta` y su motivo.
  Future<List<FotoEvidencia>> delEvento(int eventoId) async {
    final r = await _erp.get('/evidencias?afectacion_evento_id=$eventoId', usarCache: false);
    final lista = r is List ? r : (r is Map && r['data'] is List ? r['data'] as List : const []);
    return lista.whereType<Map>().map((e) => FotoEvidencia.fromJson(Map<String, dynamic>.from(e))).toList();
  }

  /// Borra una foto propia del ERP. 409 = el evento ya no está REGISTRADO.
  Future<void> borrarDelErp(int fotoId) async {
    try {
      await _erp.delete('/evidencias/$fotoId');
    } on ApiException catch (e) {
      if (e.statusCode == 409) {
        throw ApiException('Esta foto ya es parte del historial: el registro fue validado o anulado y no se puede borrar.', statusCode: 409);
      }
      if (e.statusCode == 403) throw ApiException('Solo quien subió la foto puede borrarla.', statusCode: 403);
      rethrow;
    }
  }

  /// Encabezado para pedir las imágenes al ERP con la sesión (`Image.network(url, headers: …)`).
  Future<Map<String, String>> encabezados() async {
    final t = await AuthService.instance.obtenerToken();
    return t == null ? const {} : {'Authorization': 'Bearer $t'};
  }
}
