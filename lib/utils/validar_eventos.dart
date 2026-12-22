import '../models/afectacion_enfermedad.dart';
import '../models/severidad.dart';
import '../models/tarea.dart';
import 'planta.dart';

/// Validaciones al guardar. Las pantallas ya ocultan lo que no se puede hacer, pero se vuelve a comprobar aquí,
/// al guardar, para que ningún camino registre algo que el botón no habría permitido. Null = se puede guardar.

/// DEF-23: sin tratamiento, una afectación solo se puede cerrar como falsa alarma.
String? bloqueoSeguimiento(AfectacionEnfermedad a, ResultadoSeguimiento r) =>
    a.porTratar && r != ResultadoSeguimiento.descartada
        ? 'Esta afectación todavía no tiene tratamiento: solo se puede cerrar como falsa alarma.'
        : null;

/// El tratamiento solo se registra dentro de una labor de tratamiento que alcance a esa planta.
String? bloqueoTratamiento(TareaSanidad t, AfectacionEnfermedad a) => t.esTratamiento && laborCubre(t, a)
    ? null
    : 'Esta labor no incluye ${etiquetaPlantaCorta(a.codigoPlanta)}: el tratamiento se registra en la labor de tratamiento de esa planta.';
