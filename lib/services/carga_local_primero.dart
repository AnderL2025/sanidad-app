import 'dart:async';

import 'package:flutter/foundation.dart';

import 'cambios.dart';

/// LENT-01 (pruebas en teléfono del 06/12: «con internet es todo muy lento y se queda cargando»). Las pantallas
/// esperaban al servidor aunque el teléfono ya tuviera los datos. Ahora cargan en dos pasos: primero lo guardado
/// (al instante) y luego lo del servidor, que lo reemplaza. Sin copia local completa se espera al servidor como antes.

/// La lectura «solo local» no encontró algo en el teléfono: ese paso se descarta y se espera al servidor.
class SinCopiaLocal implements Exception {
  const SinCopiaLocal();
  @override
  String toString() => 'Sin copia local';
}

/// Fecha de lo más viejo leído en el paso local (para el aviso «Datos del …» si el servidor luego falla).
class _LecturaLocal {
  DateTime? desde;
  void anotar(DateTime? fecha) {
    final f = fecha ?? DateTime.fromMillisecondsSinceEpoch(0);
    if (desde == null || f.isBefore(desde!)) desde = f;
  }
}

const Symbol _clave = #sanidadSoloLocal;

/// true mientras corre el paso local: las lecturas no tocan la red y nada se envía.
bool get enLecturaSoloLocal => Zone.current[_clave] != null;

/// Las lecturas locales anotan de cuándo es lo que devolvieron.
void anotarLecturaLocal(DateTime? fecha) => (Zone.current[_clave] as _LecturaLocal?)?.anotar(fecha);

/// Corre [cargar] dos veces: primero solo con lo guardado en el teléfono y después con el servidor.
/// [stream] entrega cada resultado (para un `StreamBuilder`) y [listo] se completa al terminar el segundo paso.
class CargaLocalPrimero<T> {
  CargaLocalPrimero(Future<T> Function() cargar, {bool usarLocal = true}) {
    _correr(cargar, usarLocal);
  }

  final _salida = StreamController<T>();
  final _fin = Completer<void>();

  Stream<T> get stream => _salida.stream;
  Future<void> get listo => _fin.future;

  Future<void> _correr(Future<T> Function() cargar, bool usarLocal) async {
    _LecturaLocal? mostrado;
    // Sin conexión conocida, la carga normal ya lee lo guardado sin esperar: no hace falta el paso local.
    if (usarLocal && !sanidadSinConexion.value) {
      final lectura = _LecturaLocal();
      try {
        _salida.add(await runZoned(cargar, zoneValues: {_clave: lectura}));
        mostrado = lectura;
      } catch (_) {
        // Falta algo en el teléfono: se espera al servidor.
      }
    }
    try {
      _salida.add(await cargar());
    } catch (e, pila) {
      if (mostrado == null) {
        _salida.addError(e, pila);
      } else {
        // Se queda lo guardado y se avisa de cuándo es, igual que cuando no hay conexión.
        datosLocalesDesde.value = mostrado.desde ?? DateTime.fromMillisecondsSinceEpoch(0);
        debugPrint('[sanidad] no se pudo completar con el servidor; se muestra lo guardado: $e');
      }
    }
    _fin.complete();
    await _salida.close();
  }
}
