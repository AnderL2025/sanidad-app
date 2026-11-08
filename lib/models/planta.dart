import 'estado_sanidad.dart';

/// Planta del ERP (GET /agronomia/lotes/:id/plantas) con los conteos de Sanidad ya unidos.
class Planta {
  final int id;
  final int loteId;
  final String codigoPlanta; // p. ej. T001-L1-F02C03
  final String? fechaSiembra;
  final String estadoPlanta; // lo fija el ERP; Sanidad nunca lo modifica
  final int? fila;
  final int? columna;
  final int totalRegistros; // enfermedades (no anuladas)
  final String? ultimoRegistro; // YYYY-MM-DD
  final int totalPlagas; // plagas (no anuladas)
  final String? ultimaPlaga; // YYYY-MM-DD
  final int afectacionesActivas; // abiertas o en seguimiento
  final int abiertas;
  final int enSeguimiento;

  Planta({
    required this.id,
    required this.loteId,
    required this.codigoPlanta,
    required this.fechaSiembra,
    required this.estadoPlanta,
    this.fila,
    this.columna,
    this.totalRegistros = 0,
    this.ultimoRegistro,
    this.totalPlagas = 0,
    this.ultimaPlaga,
    this.afectacionesActivas = 0,
    this.abiertas = 0,
    this.enSeguimiento = 0,
  });

  /// Estado según sus afectaciones (no es [estadoPlanta], que es del ERP).
  EstadoSanidad get estadoDeSanidad => estadoSanidad(abiertas: abiertas, enSeguimiento: enSeguimiento, total: totalRegistros + totalPlagas);

  /// Acepta los nombres del ERP (snake_case) y los de la versión anterior (camelCase).
  factory Planta.fromJson(Map<String, dynamic> j) => Planta(
        id: (j['id'] as num).toInt(),
        loteId: ((j['lote_id'] ?? j['loteId']) as num).toInt(),
        codigoPlanta: (j['codigo_planta'] ?? j['codigoPlanta']).toString(),
        fechaSiembra: (j['fecha_siembra'] ?? j['fechaSiembra']) as String?,
        estadoPlanta: (j['estado_planta'] ?? j['estadoPlanta'] ?? 'ACTIVA').toString(),
        fila: (j['fila'] as num?)?.toInt(),
        columna: (j['columna'] as num?)?.toInt(),
        totalRegistros: (j['totalRegistros'] as num?)?.toInt() ?? 0,
        ultimoRegistro: j['ultimoRegistro'] as String?,
        totalPlagas: (j['totalPlagas'] as num?)?.toInt() ?? 0,
        ultimaPlaga: j['ultimaPlaga'] as String?,
        afectacionesActivas: (j['afectacionesActivas'] as num?)?.toInt() ?? 0,
        abiertas: (j['abiertas'] as num?)?.toInt() ?? 0,
        enSeguimiento: (j['enSeguimiento'] as num?)?.toInt() ?? 0,
      );
}
