import '../utils/planta.dart';
import 'package:material_ui/material_ui.dart';
import '../models/afectacion_enfermedad.dart';
import '../models/estado_sanidad.dart';
import '../models/registro_pendiente.dart';
import '../models/severidad.dart';
import '../models/tipo_afectacion.dart';
import '../theme/app_theme.dart';
import '../utils/fecha.dart';
import '../utils/severidad_hoy.dart';
import 'linea_eventos.dart';
import '../screens/fotos_evento_screen.dart';
import 'nivel_badge.dart';

/// Un registro del historial: puede venir del servidor o estar pendiente de enviar.
class ItemHistorial {
  ItemHistorial({
    required this.fecha,
    required this.enfermedad,
    this.codigo,
    this.cientifico,
    this.nivel,
    this.plantaId,
    this.codigoPlanta,
    this.codigoLote,
    this.nombreLote,
    this.observacion,
    this.registradoPor,
    this.tipo = TipoAfectacion.enfermedad,
    this.estado = 'REGISTRADO',
    this.severidad,
    this.severidadInicial,
    this.estadoAfectacion,
    this.tratamientos = 0,
    this.afectacionId,
    this.eventos = const [],
    this.pendiente = false,
    this.errorPendiente,
  });

  final String? fecha; // YYYY-MM-DD
  final String enfermedad;
  final String? codigo; // código de la ficha del catálogo
  final String? cientifico;
  final String? nivel;
  final int? plantaId;
  final String? codigoPlanta;
  final String? codigoLote;
  final String? nombreLote;
  final String? observacion;
  final String? registradoPor;
  final TipoAfectacion tipo; // enfermedad o plaga (el campo `enfermedad` lleva el nombre de la ficha)
  final String estado; // REGISTRADO | VALIDADO
  final String? severidad; // LEVE | MODERADA | SEVERA (la actual)
  final String? severidadInicial; // la que tuvo al detectarse
  final String? estadoAfectacion; // ABIERTA | EN_SEGUIMIENTO | RESUELTA (lo calcula el servidor)
  final int tratamientos;
  final int? afectacionId;
  final List<EventoAfectacion> eventos; // tratamientos y seguimientos
  final bool pendiente; // guardado solo en este teléfono
  final String? errorPendiente;

  /// Identifica la ficha del catálogo sin mezclar enfermedades con plagas.
  String get clave => '${tipo.clave}:${codigo ?? enfermedad}';

  factory ItemHistorial.deServidor(AfectacionEnfermedad a) => ItemHistorial(
        tipo: a.tipo,
        fecha: a.fechaDeteccion,
        enfermedad: a.enfermedad ?? '${a.tipo.titulo} no identificada',
        codigo: a.enfermedadId,
        cientifico: a.nombreCientifico,
        nivel: a.nivelImportancia,
        plantaId: a.plantaId,
        codigoPlanta: a.codigoPlanta,
        codigoLote: a.codigoLote,
        nombreLote: a.nombreLote,
        observacion: a.observacion,
        registradoPor: a.registradoPor,
        estado: a.estadoRegistro,
        severidad: a.severidad,
        severidadInicial: a.severidadInicial,
        estadoAfectacion: a.estado,
        tratamientos: a.tratamientos,
        afectacionId: a.registroId,
        eventos: a.eventos,
      );

  factory ItemHistorial.dePendiente(RegistroPendiente r) => ItemHistorial(
        tipo: r.tipo,
        fecha: fechaEcuador(r.fechaDeteccion),
        severidad: r.severidad,
        enfermedad: r.enfermedadNombre,
        codigo: r.enfermedadId,
        plantaId: r.plantaId,
        codigoPlanta: r.codigoPlanta,
        codigoLote: r.codigoLote,
        observacion: r.observacion,
        pendiente: true,
        errorPendiente: r.error,
      );
}

/// Tarjeta de un registro del historial. Muestra toda la información disponible.
class TarjetaRegistro extends StatelessWidget {
  final ItemHistorial item;
  final bool mostrarLote;
  final bool mostrarPlanta;
  final bool mostrarTitulo; // false: no repite el nombre de la enfermedad (ya está en la cabecera)
  final bool mostrarEventos; // false: sin la cronología de tratamientos y reinspecciones (ya la da la línea de vida)
  final VoidCallback? onTapPlanta;
  const TarjetaRegistro({
    super.key,
    required this.item,
    this.mostrarLote = false,
    this.mostrarPlanta = true,
    this.mostrarTitulo = true,
    this.mostrarEventos = true,
    this.onTapPlanta,
  });

  @override
  Widget build(BuildContext context) {
    final i = item;
    final (nivelFg, nivelBg) = i.nivel != null && i.nivel!.isNotEmpty ? NivelBadge.colores(i.nivel!) : (AppColors.danger, AppColors.dangerSoft);
    return Container(
      decoration: BoxDecoration(
        color: i.pendiente ? const Color(0xFFFFFBEB) : Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: i.pendiente ? const Color(0xFFFCD34D) : AppColors.border),
      ),
      padding: const EdgeInsets.all(12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Bloque de fecha
          Container(
            width: 54,
            padding: const EdgeInsets.symmetric(vertical: 8),
            decoration: BoxDecoration(color: nivelBg, borderRadius: BorderRadius.circular(12)),
            child: Column(
              children: [
                Text(mesCorto(i.fecha), style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800, color: nivelFg, letterSpacing: 0.6)),
                Text(diaDe(i.fecha), style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: nivelFg, height: 1.1)),
                Text(anioDe(i.fecha), style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w600, color: nivelFg)),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (mostrarTitulo) ...[
                  Text(i.enfermedad, style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800, color: AppColors.primary)),
                  if (i.cientifico != null && i.cientifico!.isNotEmpty)
                    Text(i.cientifico!, style: const TextStyle(fontSize: 12, fontStyle: FontStyle.italic, color: AppColors.textMuted)),
                  const SizedBox(height: 8),
                ],
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    if (mostrarTitulo) _Chip(icono: i.tipo.icono, texto: i.tipo.titulo),
                    if (mostrarTitulo && i.nivel != null && i.nivel!.isNotEmpty) NivelBadge(i.nivel!),
                    if (mostrarPlanta && i.codigoPlanta != null)
                      _Chip(
                        icono: Icons.local_florist_outlined,
                        texto: etiquetaPlantaCorta(i.codigoPlanta),
                        onTap: onTapPlanta,
                      ),
                    if (mostrarLote && i.codigoLote != null)
                      _Chip(icono: Icons.grass, texto: i.nombreLote != null ? '${i.nombreLote} · ${i.codigoLote}' : i.codigoLote!),
                    if (i.pendiente || i.estado == 'VALIDADO') _estado(),
                    if (i.severidad != null) _severidad(),
                    if (!i.pendiente && i.estadoAfectacion != null) _estadoAfectacion(),
                  ],
                ),
                // Junto a la fecha de detección va la severidad de ese día; si hoy es otra, se dice aparte.
                if (_sev.notaHoy != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(_sev.notaHoy!, style: const TextStyle(fontSize: 11.5, color: AppColors.textMuted)),
                  ),
                if (i.observacion != null && i.observacion!.trim().isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(color: AppColors.background, borderRadius: BorderRadius.circular(10)),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Icon(Icons.notes_outlined, size: 16, color: AppColors.textMuted),
                        const SizedBox(width: 8),
                        Expanded(child: Text(i.observacion!.trim(), style: const TextStyle(fontSize: 13, height: 1.35))),
                      ],
                    ),
                  ),
                ],
                if (mostrarEventos) LineaEventos(eventos: i.eventos),
                if (!i.pendiente && i.afectacionId != null)
                  Semantics(
                    button: true,
                    label: 'Ver las fotos de evidencia de ${i.enfermedad}',
                    excludeSemantics: true,
                    child: TextButton.icon(
                      style: TextButton.styleFrom(minimumSize: const Size(48, 48), padding: const EdgeInsets.symmetric(horizontal: 4)),
                      onPressed: () => Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => FotosEventoScreen(
                            titulo: i.enfermedad,
                            eventos: eventosConFotos(afectacionId: i.afectacionId!, fechaDeteccion: i.fecha, estadoDeteccion: i.estado, eventos: i.eventos),
                          ),
                        ),
                      ),
                      icon: const Icon(Icons.photo_library_outlined, size: 18),
                      label: const Text('Fotos de evidencia'),
                    ),
                  ),
                if (i.errorPendiente != null) ...[
                  const SizedBox(height: 8),
                  Text('El servidor lo rechazó: ${i.errorPendiente}', style: const TextStyle(fontSize: 12, color: AppColors.danger)),
                ],
                if (i.registradoPor != null && i.registradoPor!.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Row(children: [
                    const Icon(Icons.person_outline, size: 14, color: AppColors.textMuted),
                    const SizedBox(width: 4),
                    Expanded(
                      child: Text('Registrado por ${i.registradoPor}',
                          style: const TextStyle(fontSize: 11.5, color: AppColors.textMuted)),
                    ),
                  ]),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  ({Severidad? alDetectar, String? notaHoy}) get _sev => severidadDeRegistro(
        inicial: item.severidadInicial,
        actual: item.severidad,
        eventos: item.eventos,
        estado: item.estadoAfectacion,
      );

  Widget _severidad() {
    final sev = _sev.alDetectar;
    final (fg, bg) = switch (sev) {
      Severidad.severa => (AppColors.danger, AppColors.dangerSoft),
      Severidad.moderada => (const Color(0xFF92400E), const Color(0xFFFEF3C7)),
      _ => (AppColors.secondaryDark, AppColors.primarySoft),
    };
    return _Chip(icono: Icons.speed, texto: 'Severidad ${sev?.etiqueta.toLowerCase() ?? item.severidad}', fg: fg, bg: bg);
  }

  Widget _estadoAfectacion() {
    final e = item.estadoAfectacion;
    // COLOR-01: los colores salen de EstadoSanidad, igual que en la ficha de la planta y en las listas.
    final s = estadoDeAfectacion(e);
    if (s == null) return _Chip(icono: Icons.block, texto: etiquetaEstadoAfectacion(e), fg: AppColors.textMuted, bg: AppColors.surfaceTonal);
    return _Chip(icono: s.icono, texto: etiquetaEstadoAfectacion(e), fg: s.color, bg: s.fondo);
  }

  Widget _estado() {
    if (item.pendiente) {
      return const _Chip(icono: Icons.cloud_upload_outlined, texto: 'Pendiente de enviar', fg: Color(0xFF92400E), bg: Color(0xFFFEF3C7));
    }
    if (item.estado == 'VALIDADO') {
      return const _Chip(icono: Icons.verified_outlined, texto: 'Validado', fg: AppColors.secondaryDark, bg: AppColors.primarySoft);
    }
    return const _Chip(icono: Icons.check_circle_outline, texto: 'Registrado', fg: AppColors.primaryLight, bg: AppColors.primarySoft);
  }
}

class _Chip extends StatelessWidget {
  final IconData icono;
  final String texto;
  final Color fg;
  final Color bg;
  final VoidCallback? onTap;
  const _Chip({required this.icono, required this.texto, this.fg = AppColors.textMuted, this.bg = AppColors.surfaceTonal, this.onTap});

  @override
  Widget build(BuildContext context) {
    final contenido = Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(8)),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(icono, size: 13, color: fg),
        const SizedBox(width: 4),
        Flexible(child: Text(texto, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: fg))),
        if (onTap != null) Icon(Icons.chevron_right, size: 14, color: fg),
      ]),
    );
    return onTap == null ? contenido : InkWell(borderRadius: BorderRadius.circular(8), onTap: onTap, child: contenido);
  }
}
