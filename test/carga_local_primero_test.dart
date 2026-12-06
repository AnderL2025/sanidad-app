import 'package:flutter_test/flutter_test.dart';
import 'package:sanidad_uleam/services/api_client.dart';
import 'package:sanidad_uleam/services/cambios.dart';
import 'package:sanidad_uleam/services/carga_local_primero.dart';

/// LENT-01: carga en dos pasos (primero lo guardado, luego el servidor).
void main() {
  setUp(() {
    datosLocalesDesde.value = null;
    sanidadSinConexion.value = false;
  });

  /// Simula una carga: en el paso local devuelve lo guardado (o falla si no hay); con red, lo del servidor.
  Future<String> Function() carga({String? guardado, Object? errorServidor, DateTime? fechaGuardado}) => () async {
        if (enLecturaSoloLocal) {
          if (guardado == null) throw const SinCopiaLocal();
          anotarLecturaLocal(fechaGuardado);
          return guardado;
        }
        if (errorServidor != null) throw errorServidor;
        return 'servidor';
      };

  test('con copia local: primero lo guardado y después lo del servidor', () async {
    final c = CargaLocalPrimero(carga(guardado: 'local'));
    expect(await c.stream.toList(), ['local', 'servidor']);
    expect(datosLocalesDesde.value, isNull);
  });

  test('sin copia local: solo lo del servidor, como antes', () async {
    expect(await CargaLocalPrimero(carga()).stream.toList(), ['servidor']);
  });

  test('sin copia local y el servidor falla: se ve el error', () async {
    final c = CargaLocalPrimero(carga(errorServidor: ApiException('No encontrado', statusCode: 404)));
    await expectLater(c.stream, emitsInOrder([emitsError(isA<ApiException>()), emitsDone]));
  });

  test('con copia local y el servidor falla: se queda lo guardado y se avisa de cuándo es', () async {
    final fecha = DateTime(2026, 12, 5, 9);
    final c = CargaLocalPrimero(carga(guardado: 'local', fechaGuardado: fecha, errorServidor: ApiException('Error', statusCode: 500)));
    expect(await c.stream.toList(), ['local']);
    expect(datosLocalesDesde.value, fecha);
  });

  test('al recargar (usarLocal: false) no repite el paso local', () async {
    expect(await CargaLocalPrimero(carga(guardado: 'local'), usarLocal: false).stream.toList(), ['servidor']);
  });

  test('sin conexión conocida no hace el paso local (la carga normal ya lee lo guardado)', () async {
    sanidadSinConexion.value = true;
    expect(await CargaLocalPrimero(carga(guardado: 'local')).stream.toList(), ['servidor']);
  });

  test('el paso local nunca usa la red: ni lecturas sin caché ni envíos', () async {
    final api = ApiClient(cliente: null);
    Object? error;
    final c = CargaLocalPrimero(() async {
      if (enLecturaSoloLocal) {
        try {
          await api.post('/fitosanitario/afectaciones', {});
        } catch (e) {
          error = e;
        }
        await api.get('/fitosanitario/afectaciones?lote_id=1', usarCache: false);
      }
      return 'servidor';
    });
    expect(await c.stream.toList(), ['servidor']);
    expect(error, isA<SinCopiaLocal>());
  });
}
