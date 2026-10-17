import '../models/lote.dart';
import '../models/planta.dart';
import '../models/enfermedad.dart';
import '../models/afectacion_enfermedad.dart';
import 'api_client.dart';
import 'auth_service.dart';

class SanidadService {
  final ApiClient _client = ApiClient();

  Future<List<Lote>> obtenerLotes() async {
    final data = await _client.get('/lotes');
    final lista = data['data'] as List<dynamic>;
    return lista.map((e) => Lote.fromJson(e)).toList();
  }

  Future<List<Planta>> obtenerPlantasPorLote(int loteId) async {
    final data = await _client.get('/lotes/$loteId/plantas');
    final lista = data['data'] as List<dynamic>;
    return lista.map((e) => Planta.fromJson(e)).toList();
  }

  Future<List<Enfermedad>> obtenerCatalogoEnfermedades() async {
    final data = await _client.get('/enfermedades') as List<dynamic>;
    return data.map((e) => Enfermedad.fromJson(e)).toList();
  }

  /// Registra la afectación. Si el servidor responde 2xx, el registro quedó guardado.
  /// No se interpreta el cuerpo de la respuesta: la pantalla no lo necesita.
  Future<void> registrarAfectacion({
    required int loteId,
    required int plantaId,
    required String enfermedadId,
    required String fechaDeteccion,
    required String observacion,
  }) async {
    final usuario = await AuthService.instance.obtenerUsuarioActual();
    if (usuario == null) {
      throw Exception('No hay una sesión activa. Vuelve a iniciar sesión.');
    }

    await _client.post('/afectaciones/enfermedades', {
      'loteId': loteId,
      'plantaId': plantaId,
      'enfermedadId': enfermedadId,
      'fechaDeteccion': fechaDeteccion,
      'observacion': observacion,
      'usuarioId': usuario.id,
    });
  }

  Future<List<AfectacionEnfermedad>> obtenerEnfermedadesPorPlanta(int plantaId) async {
    final data = await _client.get('/plantas/$plantaId/enfermedades') as List<dynamic>;
    return data.map((e) => AfectacionEnfermedad.fromJson(e)).toList();
  }

  Future<List<AfectacionEnfermedad>> obtenerEnfermedadesPorLote(int loteId) async {
    final data = await _client.get('/lotes/$loteId/enfermedades') as List<dynamic>;
    return data.map((e) => AfectacionEnfermedad.fromJson(e)).toList();
  }
}