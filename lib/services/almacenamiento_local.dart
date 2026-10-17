import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/registro_pendiente.dart';

/// Almacenamiento local (Sprint 1): cola de registros pendientes de envío
/// y caché de las listas consultadas (lotes, plantas, catálogo, historial),
/// para poder trabajar en campo sin internet.
class AlmacenamientoLocal {
  AlmacenamientoLocal._();
  static final AlmacenamientoLocal instance = AlmacenamientoLocal._();

  static const _kPendientes = 'pendientes_afectaciones_v1';
  static const _kPrefijoCache = 'cache_get_v1:';

  // ---------- Cola de registros pendientes ----------

  Future<List<RegistroPendiente>> _leerTodos() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_kPendientes);
    if (raw == null || raw.isEmpty) return [];
    try {
      final lista = jsonDecode(raw) as List<dynamic>;
      return lista.map((e) => RegistroPendiente.fromJson(e as Map<String, dynamic>)).toList();
    } catch (_) {
      return []; // datos corruptos: se ignoran en lugar de romper la app
    }
  }

  Future<void> _guardarTodos(List<RegistroPendiente> lista) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kPendientes, jsonEncode(lista.map((e) => e.toJson()).toList()));
  }

  /// Pendientes del usuario indicado, del más antiguo al más reciente.
  Future<List<RegistroPendiente>> pendientesDe(int usuarioId) async {
    final todos = await _leerTodos();
    return todos.where((r) => r.usuarioId == usuarioId).toList();
  }

  Future<int> contarPendientes(int usuarioId) async => (await pendientesDe(usuarioId)).length;

  Future<void> agregarPendiente(RegistroPendiente r) async {
    final todos = await _leerTodos();
    todos.add(r);
    await _guardarTodos(todos);
  }

  Future<void> actualizarPendiente(RegistroPendiente r) async {
    final todos = await _leerTodos();
    final i = todos.indexWhere((x) => x.localId == r.localId);
    if (i >= 0) {
      todos[i] = r;
      await _guardarTodos(todos);
    }
  }

  Future<void> eliminarPendiente(String localId) async {
    final todos = await _leerTodos();
    todos.removeWhere((x) => x.localId == localId);
    await _guardarTodos(todos);
  }

  // ---------- Caché de consultas GET ----------

  Future<void> guardarCache(String path, String cuerpoJson) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('$_kPrefijoCache$path', cuerpoJson);
  }

  Future<String?> leerCache(String path) async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString('$_kPrefijoCache$path');
  }

  /// Borra solo el caché de consultas (al cerrar sesión). La cola de
  /// pendientes NO se borra para no perder registros de campo.
  Future<void> limpiarCache() async {
    final prefs = await SharedPreferences.getInstance();
    for (final k in prefs.getKeys().where((k) => k.startsWith(_kPrefijoCache)).toList()) {
      await prefs.remove(k);
    }
  }
}
