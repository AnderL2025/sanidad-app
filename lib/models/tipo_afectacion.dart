import 'package:flutter/material.dart';

/// Tipos de afectación que se registran por planta. Enfermedades y plagas comparten el mismo
/// flujo (lote → planta → ficha del catálogo → fecha → observación); solo cambian estos datos.
enum TipoAfectacion {
  enfermedad(
    clave: 'ENFERMEDAD',
    ruta: 'enfermedades',
    singular: 'enfermedad',
    plural: 'enfermedades',
    titulo: 'Enfermedad',
    icono: Icons.coronavirus_outlined,
  ),
  plaga(
    clave: 'PLAGA',
    ruta: 'plagas',
    singular: 'plaga',
    plural: 'plagas',
    titulo: 'Plaga',
    icono: Icons.bug_report_outlined,
  );

  const TipoAfectacion({
    required this.clave,
    required this.ruta,
    required this.singular,
    required this.plural,
    required this.titulo,
    required this.icono,
  });

  final String clave; // como se guarda en SQLite
  final String ruta; // segmento de la API: /plantas/:id/<ruta>, /catalogo/<ruta>
  final String singular;
  final String plural;
  final String titulo; // con mayúscula inicial
  final IconData icono;

  /// Campo del cuerpo del POST que lleva el código de la ficha.
  String get campoId => this == TipoAfectacion.plaga ? 'plagaId' : 'enfermedadId';

  static TipoAfectacion deClave(String? c) => c == 'PLAGA' ? TipoAfectacion.plaga : TipoAfectacion.enfermedad;
}
