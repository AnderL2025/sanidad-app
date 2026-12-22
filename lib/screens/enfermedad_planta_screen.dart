import '../utils/planta.dart';
import 'package:material_ui/material_ui.dart';
import '../models/tipo_afectacion.dart';
import '../models/tipo_catalogo.dart';
import '../services/catalogo_service.dart';
import '../theme/app_theme.dart';
import '../utils/fecha.dart';
import '../widgets/nivel_badge.dart';
import '../widgets/seccion_info.dart';
import '../widgets/tarjeta_registro.dart';
import 'catalogo_detalle_screen.dart';

/// Una enfermedad en una planta: aquí sí se ve en grande, con la ficha técnica del
/// catálogo (síntomas, condiciones favorables, tratamientos) y las detecciones de la planta.
class EnfermedadPlantaScreen extends StatefulWidget {
  final String nombre;
  final String? codigo;
  final String? cientifico;
  final String? nivel;
  final String codigoPlanta;
  final TipoAfectacion tipo; // de qué catálogo es la ficha
  final List<ItemHistorial> registros; // del más reciente al más antiguo

  const EnfermedadPlantaScreen({
    super.key,
    required this.nombre,
    required this.codigo,
    required this.cientifico,
    required this.nivel,
    required this.codigoPlanta,
    required this.registros,
    this.tipo = TipoAfectacion.enfermedad,
  });

  @override
  State<EnfermedadPlantaScreen> createState() => _EnfermedadPlantaScreenState();
}

class _Ficha {
  _Ficha(this.ficha, this.tratamientos);
  final FichaCatalogo? ficha;
  final List<FichaCatalogo> tratamientos;
}

class _EnfermedadPlantaScreenState extends State<EnfermedadPlantaScreen> {
  late final Future<_Ficha> _future = _cargarFicha();

  /// La ficha técnica es un complemento: si no se puede leer, igual se ven las detecciones.
  Future<_Ficha> _cargarFicha() async {
    if (widget.codigo == null) return _Ficha(null, const []);
    try {
      final svc = CatalogoService.instance;
      // DEF-24: la lista con inactivas nunca se precarga; sin red se usa la de activas que sí se guardó.
      final todas = await svc.listar(widget.tipo.ruta, inactivos: true).catchError((_) async => await svc.listarDeCache(widget.tipo.ruta) ?? <FichaCatalogo>[]);
      final f = todas.where((x) => x.codigo == widget.codigo).firstOrNull;
      if (f == null) return _Ficha(null, const []);
      List<FichaCatalogo> trat = const [];
      try {
        trat = await svc.tratamientosDe(widget.tipo.ruta, f.id);
      } catch (_) {}
      return _Ficha(f, trat);
    } catch (_) {
      return _Ficha(null, const []);
    }
  }

  @override
  Widget build(BuildContext context) {
    final r = widget.registros;
    final nivel = widget.nivel;
    final (fg, bg) = nivel != null && nivel.isNotEmpty ? NivelBadge.colores(nivel) : (AppColors.danger, AppColors.dangerSoft);
    return Scaffold(
      appBar: AppBar(title: Text(etiquetaPlanta(widget.codigoPlanta))),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 32),
        children: [
          // Encabezado grande de la enfermedad
          Container(
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(20)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Container(
                  width: 52,
                  height: 52,
                  decoration: BoxDecoration(color: Colors.white.withAlpha(170), borderRadius: BorderRadius.circular(14)),
                  child: Icon(widget.tipo.icono, color: fg, size: 28),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(widget.nombre, style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: fg, height: 1.15)),
                    if (widget.cientifico != null && widget.cientifico!.isNotEmpty)
                      Text(widget.cientifico!, style: TextStyle(fontSize: 13, fontStyle: FontStyle.italic, color: fg.withAlpha(210))),
                  ]),
                ),
              ]),
              if (nivel != null && nivel.isNotEmpty) ...[
                const SizedBox(height: 12),
                // Wrap y no Row: en un teléfono pequeño la insignia no cabía junto al texto y se desbordaba.
                Wrap(crossAxisAlignment: WrapCrossAlignment.center, runSpacing: 4, children: [
                  Text('Nivel de importancia: ', style: TextStyle(fontSize: 12.5, color: fg)),
                  NivelBadge(nivel),
                ]),
              ],
            ]),
          ),
          // Segunda vuelta (22/12): esta ficha repetía la cronología que ya cuenta la línea de vida del historial,
          // de donde se llega. Aquí queda solo lo que la línea no da: la ficha técnica del catálogo, las fotos y
          // quién registró. La cronología se resume en una línea, con el camino de vuelta.
          _ResumenCronologia(registros: r, onVolver: () => Navigator.maybePop(context)),
          FutureBuilder<_Ficha>(
            future: _future,
            builder: (context, snap) {
              if (snap.connectionState == ConnectionState.waiting) {
                return const Padding(padding: EdgeInsets.all(28), child: Center(child: CircularProgressIndicator()));
              }
              final f = snap.data?.ficha;
              if (f == null) {
                return SeccionInfo(
                  titulo: 'Ficha técnica',
                  icono: Icons.menu_book_outlined,
                  hijo: Text('La ficha técnica de esta ${widget.tipo.singular} no está disponible en este momento.', style: const TextStyle(color: AppColors.textMuted)),
                );
              }
              return _fichaTecnica(f, snap.data!.tratamientos);
            },
          ),
          SeccionInfo(
            titulo: r.length == 1 ? 'Registro en esta planta' : 'Registros en esta planta',
            icono: Icons.photo_library_outlined,
            hijo: Column(children: [
              for (final i in r)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: TarjetaRegistro(item: i, mostrarPlanta: false, mostrarTitulo: false, mostrarEventos: false),
                ),
            ]),
          ),
        ],
      ),
    );
  }

  Widget _fichaTecnica(FichaCatalogo f, List<FichaCatalogo> trat) {
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      const Padding(
        padding: EdgeInsets.only(top: 16),
        child: Text('Ficha: información técnica de la enfermedad o plaga.', style: TextStyle(fontSize: 12.5, color: AppColors.textMuted)),
      ),
      if (f.descripcion?.isNotEmpty == true)
        SeccionInfo(titulo: 'Descripción', icono: Icons.notes_outlined, hijo: Text(f.descripcion!, style: const TextStyle(height: 1.4))),
      if (f.sintomas.isNotEmpty) SeccionInfo(titulo: 'Síntomas a observar', icono: Icons.healing_outlined, hijo: ListaPuntos(f.sintomas)),
      if (f.organosAfectados.isNotEmpty)
        SeccionInfo(
          titulo: 'Órganos afectados',
          icono: Icons.eco_outlined,
          hijo: Wrap(spacing: 8, runSpacing: 8, children: [
            for (final o in f.organosAfectados)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                decoration: BoxDecoration(color: AppColors.primarySoft, borderRadius: BorderRadius.circular(10)),
                child: Text(o, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: AppColors.primaryLight)),
              ),
          ]),
        ),
      if (f.condicionesFavorables.isNotEmpty)
        SeccionInfo(titulo: 'Condiciones que la favorecen', icono: Icons.cloud_outlined, hijo: ListaPuntos(f.condicionesFavorables, color: AppColors.tertiary)),
      SeccionInfo(
        titulo: 'Tratamientos del catálogo',
        icono: Icons.science_outlined,
        hijo: trat.isEmpty
            ? Text('Aún no hay tratamientos vinculados a esta ${widget.tipo.singular} en el catálogo.', style: TextStyle(color: AppColors.textMuted))
            : Column(children: [
                for (final t in trat)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Material(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(14),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(14),
                        onTap: () => Navigator.push(
                          context,
                          MaterialPageRoute(builder: (_) => CatalogoDetalleScreen(tipo: TipoCatalogo.tratamiento, ficha: t, puedeEditar: false)),
                        ),
                        child: Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(borderRadius: BorderRadius.circular(14), border: Border.all(color: AppColors.border)),
                          child: Row(children: [
                            Container(
                              width: 40,
                              height: 40,
                              decoration: BoxDecoration(color: TipoCatalogo.tratamiento.colorSuave, borderRadius: BorderRadius.circular(10)),
                              child: Icon(TipoCatalogo.tratamiento.icon, color: TipoCatalogo.tratamiento.color, size: 22),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                Text(t.nombreComun, style: const TextStyle(fontWeight: FontWeight.w800)),
                                if (t.ingredienteActivo?.isNotEmpty == true)
                                  Text(t.ingredienteActivo!, style: const TextStyle(fontSize: 12, color: AppColors.textMuted)),
                                if (t.dosis?.isNotEmpty == true) Text('Dosis: ${t.dosis}', style: const TextStyle(fontSize: 12, color: AppColors.textMuted)),
                              ]),
                            ),
                            const Icon(Icons.chevron_right, color: AppColors.textMuted),
                          ]),
                        ),
                      ),
                    ),
                  ),
              ]),
      ),
      const Padding(
        padding: EdgeInsets.only(top: 16),
        child: Text(
          'Información de la base de conocimientos validada. No sustituye la inspección del técnico: confirma siempre en campo.',
          style: TextStyle(fontSize: 11.5, color: AppColors.textMuted, height: 1.3),
        ),
      ),
    ]);
  }
}

/// La cronología de la afectación en una línea («3 detecciones · primera el 14 oct 2026 · última el 5 dic 2026»)
/// y el enlace de vuelta a la línea de vida, donde está completa.
class _ResumenCronologia extends StatelessWidget {
  const _ResumenCronologia({required this.registros, required this.onVolver});
  final List<ItemHistorial> registros; // del más reciente al más antiguo
  final VoidCallback onVolver;

  @override
  Widget build(BuildContext context) {
    final r = registros;
    final texto = r.isEmpty
        ? 'Sin detecciones en esta planta.'
        : r.length == 1
            ? 'Detectada el ${fechaCorta(r.first.fecha)}.'
            : '${r.length} detecciones · primera el ${fechaCorta(r.last.fecha)} · última el ${fechaCorta(r.first.fecha)}.';
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Wrap(crossAxisAlignment: WrapCrossAlignment.center, spacing: 4, children: [
        Text(texto, style: const TextStyle(fontSize: 12.5, color: AppColors.textMuted)),
        TextButton.icon(
          style: TextButton.styleFrom(minimumSize: const Size(48, 40), padding: const EdgeInsets.symmetric(horizontal: 4)),
          onPressed: onVolver,
          icon: const Icon(Icons.timeline, size: 18),
          label: const Text('Ver su evolución en el historial'),
        ),
      ]),
    );
  }
}
