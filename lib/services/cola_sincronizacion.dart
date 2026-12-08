import '../models/registro_pendiente.dart';
import 'almacenamiento_local.dart';
import 'api_client.dart';
import 'auth_service.dart';
import 'erp_service.dart';
import 'fotos_evidencia.dart';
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
///  - Fotos de evidencia (v13): al enviarse un evento, sus fotos reciben su id; antes de finalizar una labor se suben
///    las fotos de esa labor, y al final las demás. Una foto que falla nunca detiene la cola: queda para después.
class ColaSincronizacion {
  ColaSincronizacion({SanidadService? sanidad, ErpService? erp, FotosEvidencia? fotos})
      : _sanidad = sanidad ?? SanidadService(),
        _erp = erp ?? ErpService(),
        _fotosPropias = fotos;

  final SanidadService _sanidad;
  final ErpService _erp;
  final FotosEvidencia? _fotosPropias;
  FotosEvidencia get _fotos => _fotosPropias ?? FotosEvidencia.instance;
  AlmacenamientoLocal get _local => AlmacenamientoLocal.instance;

  static bool _enCurso = false;

  /// [reintentarErrores] en false salta lo que el servidor ya rechazó (envío automático);
  /// lo reintenta "Sincronizar ahora". [forzarFotos] sube las fotos sin esperar su próximo intento (al volver la
  /// conexión); por defecto lo hace "Sincronizar ahora".
  Future<ResumenSync> sincronizar({bool reintentarErrores = true, bool? forzarFotos}) async {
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
        // DEF-28 (pruebas en teléfono del 07/12): un registro rechazado detenía TODA su labor, también los que
        // no dependían de él. Una reinspección que el servidor nunca podría aceptar —sobre una afectación sin
        // tratar— dejó varada para siempre la reinspección válida de otra planta de la misma labor, y el
        // usuario solo veía «se enviará al volver la conexión». Ahora la labor detenida frena únicamente lo que
        // de verdad depende de ella: los pasos encadenados, que ya llevan su `depende_de`, y el cierre de la
        // labor, que no puede darse por hecho si algo suyo no llegó.
        final cierraLaLabor = r.operacion == OperacionCola.finalizarTarea;
        final espera = r.dependeDe != null || (cierraLaLabor && tareasDetenidas.contains(r.tareaId));
        if (espera || (r.conError && !reintentarErrores)) {
          if (r.tareaId != null) tareasDetenidas.add(r.tareaId!);
          continue;
        }

        await _local.marcarEstado(r.localId, EstadoCola.enviando);
        try {
          final (afectacionId, eventoId) = await _enviar(r);
          await _local.completar(r.localId, afectacionId: afectacionId);
          if (eventoId != null) await _asignarFotos(r.localId, eventoId);
          enviados++;
        } on FinalizarEsperaFotos catch (e) {
          // DEF-18: el 422 es porque las fotos de la labor aún no suben: no es un rechazo. Queda pendiente con el aviso
          // y la siguiente vuelta (cada 30 s con pendientes, o al reconectar) sube las fotos primero y vuelve a finalizar.
          await _local.marcarEstado(r.localId, EstadoCola.pendiente, error: e.message);
          if (r.tareaId != null) tareasDetenidas.add(r.tareaId!);
        } on ApiException catch (e) {
          // 429 (límite de escrituras del servidor): igual que sin conexión, se reintenta después sin marcar error.
          // DEF-20: 403 por contraseña temporal: nada se puede enviar hasta cambiarla; se espera sin marcar error.
          if (e.statusCode == 401 || e.statusCode == 429 || (e.statusCode ?? 500) >= 500 || AuthService.esClaveTemporal(e.statusCode, e.delServidor)) {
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
      // Las fotos van al ERP, que puede estar disponible aunque el backend de Sanidad no (y al revés).
      await _fotos.subir(forzar: forzarFotos ?? reintentarErrores);
      return ResumenSync(enviados: enviados, rechazados: rechazados, pendientes: await _local.contarPendientes(u.id), sinConexion: sinConexion);
    } finally {
      _enCurso = false;
    }
  }

  Future<void> _rechazar(RegistroPendiente r, String motivo, Set<int> tareasDetenidas) async {
    await _local.marcarEstado(r.localId, EstadoCola.error, error: motivo, sumarIntento: true);
    if (r.tareaId != null) tareasDetenidas.add(r.tareaId!);
  }

  Future<void> _asignarFotos(String eventoLocalId, int eventoId) async {
    try {
      await _local.asignarEventoAFotos(eventoLocalId, eventoId);
    } catch (_) {} // las fotos nunca detienen la cola
  }

  /// Devuelve el id de la afectación (si el evento es una detección) y el id del evento (para sus fotos).
  Future<(int?, int?)> _enviar(RegistroPendiente r) async {
    final c = r.carga ?? const <String, dynamic>{};
    switch (r.operacion) {
      case OperacionCola.deteccion:
        final id = await _sanidad.enviarDeteccion(r);
        return (id, id);
      case OperacionCola.tratamiento:
        final ev = await _sanidad.registrarTratamiento(
          afectacionId: (c['afectacion_id'] as num).toInt(),
          tareaId: r.tareaId!,
          insumoId: (c['insumo_id'] as num).toInt(),
          dosis: (c['dosis'] as num).toDouble(),
          dosisUnidad: c['dosis_unidad'] as String,
          fecha: r.fechaDeteccion,
          observacion: r.observacion,
          idCliente: r.localId,
        );
        return (null, ev);
      case OperacionCola.seguimiento:
        return (null, await _sanidad.enviarSeguimiento(r));
      case OperacionCola.gastoInsumo:
        await _erp.registrarGasto(r.tareaId!, (c['insumo_id'] as num).toInt(), (c['cantidad_usada'] as num).toDouble());
      case OperacionCola.finalizarTarea:
        // Contrato: primero el evento, después sus fotos y al final finalizar la labor.
        await _fotos.subir(forzar: true, tareaId: r.tareaId);
        await _erp.finalizarTarea(r.tareaId!, fecha: c['fecha'] as String?);
    }
    return (null, null);
  }
}
