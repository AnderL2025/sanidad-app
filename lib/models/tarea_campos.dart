/// Nombres de los campos que la app lee de `GET /agronomia/mis-tareas`. Es el único lugar donde
/// aparecen; las listas indican alternativas aceptadas, en orden. El acuerdo con el ERP está en
/// `db/ACUERDO_CAMPOS_MIS_TAREAS.md` del backend: si cambia uno, se actualizan los dos.
class CamposTarea {
  CamposTarea._();

  // Obligatorios: una tarea sin alguno de estos se ignora.
  static const id = 'id';
  static const tipo = ['tipo', 'tipo_tarea']; // texto, u objeto con nombre y app_registro
  static const appRegistro = 'app_registro'; // en la tarea o dentro del tipo
  static const lote = 'lote'; // texto, u objeto con id y nombre
  static const loteId = 'lote_id';

  // Opcionales.
  static const estado = 'estado'; // sin dato se toma como PENDIENTE
  static const nombreLote = 'nombre_lote';
  static const plantas = 'plantas'; // vacío = todo el lote
  static const plantaId = 'planta_id'; // en la tarea o en cada planta
  static const codigoPlanta = 'codigo_planta';
  static const insumos = 'insumos'; // planificados
  static const insumoId = 'insumo_id';
  static const nombreInsumo = ['insumo', 'nombre'];
  static const unidad = 'unidad';
  // DEF-15: el ERP real (backend-agronomia DEVjenner) la manda como «planificado»; los otros dos son del simulador.
  static const cantidadPlanificada = ['planificado', 'cantidad_planificada', 'cantidad'];
  static const fechaInicio = 'fecha_inicio';
  static const fechaFin = 'fecha_fin';
  static const observacion = 'observacion';
  static const fotosMinimas = 'fotos_minimas'; // v13: fotos que pide cada evento de la labor (0 = opcionales)
  static const fotosFaltantes = 'fotos_faltantes'; // DEF-19 (ERP cadbc2f): las que faltan para poder finalizar
  static const tipoTareaId = 'tipo_tarea_id'; // DEF-21: el tipo se reconoce por su id, no por su nombre
  static const consumeInsumos = 'consume_insumos'; // DEF-21: en GET /tipos-tarea; true = tratamiento (gasta insumo)

  // Nombres dentro de un objeto (tipo o lote).
  static const nombreDeObjeto = ['nombre_tarea', 'nombre_lote', 'nombre', 'codigo_lote'];
}

/// Primer valor no nulo entre varios nombres de campo.
dynamic primerValor(Map<dynamic, dynamic> j, List<String> nombres) {
  for (final n in nombres) {
    if (j[n] != null) return j[n];
  }
  return null;
}
