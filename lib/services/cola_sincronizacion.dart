import '../models/registro_pendiente.dart';
import 'almacenamiento_local.dart';
import 'api_client.dart';
import 'auth_service.dart';
import 'erp_service.dart';
import 'sanidad_service.dart';

/// Resumen de una sincronización.
class ResumenSync {
  const ResumenSync({this.enviados = 0, this.rechazados = 0, this.pendientes = 0, this.sinConexion = false});
  final int enviados; // llegaron al servidor
  final int rechazados; // el servidor los rechazó (quedan en la lista con su motivo)
  final int pendientes; // siguen en el dispositivo (incluye rechazados)
  final bool sinConexion; // se detuvo por falta de red o servidor caído
}

/// Envía la cola en el orden en que se registró.
///  - Un evento con `depende_de` espera a que se envíe aquel del que depende; al enviarse una
///    detección, sus eventos reciben el id real de la afectación.
///  - Dentro de una labor los pasos van en orden: si uno falla, los siguientes esperan.
///  - Reintentar es seguro: cada evento lleva su `id_cliente`, el gasto repetido corrige y
///    finalizar lo ya finalizado cuenta como hecho.
class ColaSincronizacion {
  ColaSincronizacion({SanidadService? sanidad, ErpService? erp})
      : _sanidad = sanidad ?? SanidadService(),
        _erp = erp ?? ErpService();

  final SanidadService _sanidad;
  final ErpService _erp;
  AlmacenamientoLocal get _local => AlmacenamientoLocal.instance;

  static bool _enCurso = false;

  /// [reintentarErrores] en false salta lo que el servidor ya rechazó (envío automático);
  /// lo reintenta "Sincronizar ahora".
  Future<ResumenSync> sincronizar({bool reintentarErrores = true}) async {
    if (_enCurso) return const ResumenSync();
    _enCurso = true;
    try {
      final u = await AuthService.instance.obtenerUsuarioActual();
      if (u == null) return const ResumenSync();
      await _local.reiniciarEnviando(u.id); // un corte pudo dejarlos a medias
      final tareasDetenidas = <int>{};
      var enviados = 0;
      var rechazados = 0;
      var sinConexion = false;

      for (final original in await _local.pendientesDe(u.id)) {
        // Se relee: enviar un evento anterior pudo resolver su dependencia.
        final r = await _local.pendiente(original.localId);
        if (r == null) continue;
        final espera = r.dependeDe != null || tareasDetenidas.contains(r.tareaId);
        if (espera || (r.conError && !reintentarErrores)) {
          if (r.tareaId != null) tareasDetenidas.add(r.tareaId!);
          continue;
        }

        await _local.marcarEstado(r.localId, EstadoCola.enviando);
        try {
          final afectacionId = await _enviar(r);
          await _local.completar(r.localId, afectacionId: afectacionId);
          enviados++;
        } on ApiException catch (e) {
          // 429 (límite de escrituras del servidor): igual que sin conexión, se reintenta después sin marcar error.
          if (e.statusCode == 401 || e.statusCode == 429 || (e.statusCode ?? 500) >= 500) {
            await _local.marcarEstado(r.localId, EstadoCola.pendiente);
            sinConexion = true;
            break;
          }
          await _rechazar(r, e.message, tareasDetenidas);
          rechazados++;
        } catch (e) {
          if (ApiClient.esErrorDeRed(e)) {
            await _local.marcarEstado(r.localId, EstadoCola.pendiente);
            sinConexion = true;
            break;
          }
          await _rechazar(r, textoError(e), tareasDetenidas);
          rechazados++;
        }
      }
      return ResumenSync(enviados: enviados, rechazados: rechazados, pendientes: await _local.contarPendientes(u.id), sinConexion: sinConexion);
    } finally {
      _enCurso = false;
    }
  }

  Future<void> _rechazar(RegistroPendiente r, String motivo, Set<int> tareasDetenidas) async {
    await _local.marcarEstado(r.localId, EstadoCola.error, error: motivo, sumarIntento: true);
    if (r.tareaId != null) tareasDetenidas.add(r.tareaId!);
  }

  /// Devuelve el id de la afectación cuando el evento es una detección.
  Future<int?> _enviar(RegistroPendiente r) async {
    final c = r.carga ?? const <String, dynamic>{};
    switch (r.operacion) {
      case OperacionCola.deteccion:
        return _sanidad.enviarDeteccion(r);
      case OperacionCola.tratamiento:
        await _sanidad.registrarTratamiento(
          afectacionId: (c['afectacion_id'] as num).toInt(),
          tareaId: r.tareaId!,
          insumoId: (c['insumo_id'] as num).toInt(),
          dosis: (c['dosis'] as num).toDouble(),
          dosisUnidad: c['dosis_unidad'] as String,
          fecha: r.fechaDeteccion,
          observacion: r.observacion,
          idCliente: r.localId,
        );
      case OperacionCola.seguimiento:
        await _sanidad.enviarSeguimiento(r);
      case OperacionCola.gastoInsumo:
        await _erp.registrarGasto(r.tareaId!, (c['insumo_id'] as num).toInt(), (c['cantidad_usada'] as num).toDouble());
      case OperacionCola.finalizarTarea:
        await _erp.finalizarTarea(r.tareaId!, fecha: c['fecha'] as String?);
    }
    return null;
  }
}
