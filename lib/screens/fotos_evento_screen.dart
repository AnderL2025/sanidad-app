import 'dart:io';
import 'package:material_ui/material_ui.dart';
import '../models/afectacion_enfermedad.dart';
import '../models/foto_evidencia.dart';
import '../services/api_client.dart';
import '../services/auth_service.dart';
import '../services/fotos_evidencia.dart';
import '../theme/app_theme.dart';
import '../utils/fecha.dart';
import '../widgets/dialogo_eliminar.dart';
import '../widgets/seccion_fotos.dart' show verFotoLocal;

/// Un evento de la afectación cuyas fotos se muestran.
class EventoConFotos {
  const EventoConFotos({required this.id, required this.titulo, required this.estado});
  final int id; // id en fito_afectaciones (la DETECCIÓN tiene el de la afectación)
  final String titulo; // «Detección · 14/10/2026»
  final String estado; // REGISTRADO | VALIDADO | ANULADO: solo con REGISTRADO se puede borrar una foto propia
}

/// Los eventos de una afectación, del más antiguo al más reciente (los anulados no tienen fotos nuevas, pero se ven).
List<EventoConFotos> eventosConFotos({required int afectacionId, required String? fechaDeteccion, required String estadoDeteccion, required List<EventoAfectacion> eventos}) => [
      EventoConFotos(id: afectacionId, titulo: 'Detección · ${fechaCorta(fechaDeteccion)}', estado: estadoDeteccion),
      for (final e in eventos)
        EventoConFotos(id: e.id, titulo: '${e.esTratamiento ? 'Tratamiento' : 'Reinspección'} · ${fechaCorta(e.fecha)}', estado: e.estado),
    ];

/// Fotos de evidencia de cada evento: las del ERP (miniatura con la sesión; la grande al tocarla) y las que siguen en
/// el teléfono por subir. Las ocultas por el docente se muestran como tales, con su motivo.
class FotosEventoScreen extends StatefulWidget {
  const FotosEventoScreen({super.key, required this.titulo, required this.eventos});
  final String titulo;
  final List<EventoConFotos> eventos;

  @override
  State<FotosEventoScreen> createState() => _FotosEventoScreenState();
}

class _FotosEventoScreenState extends State<FotosEventoScreen> {
  final _servicio = FotosEvidencia.instance;
  late Future<_Datos> _datos = _cargar();

  Future<_Datos> _cargar() async {
    final cab = await _servicio.encabezados();
    final yo = (await AuthService.instance.obtenerUsuarioActual())?.id;
    final porEvento = <int, List<FotoEvidencia>>{};
    final errores = <int, String>{};
    final locales = <int, List<FotoPendiente>>{};
    for (final e in widget.eventos) {
      try {
        porEvento[e.id] = await _servicio.delEvento(e.id);
      } catch (err) {
        errores[e.id] = _textoErrorLista(err);
      }
      locales[e.id] = await _servicio.enTelefono(eventoId: e.id);
    }
    return _Datos(cab, yo, porEvento, errores, locales);
  }

  String _textoErrorLista(Object e) {
    if (e is ApiException && e.statusCode == 503) return 'Las fotos aún no están disponibles en el servidor.';
    if (ApiClient.esErrorDeRed(e)) return 'Sin conexión: las fotos se verán cuando vuelva la red.';
    return textoError(e);
  }

  void _recargar() => setState(() => _datos = _cargar());

  Future<void> _borrar(FotoEvidencia f) async {
    final ok = await confirmarAccion(context, titulo: '¿Borrar esta foto?', mensaje: 'Se quita de la evidencia del registro.', confirmar: 'Borrar', icono: Icons.delete_outline, peligro: true);
    if (!ok || !mounted) return;
    try {
      await _servicio.borrarDelErp(f.id);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Foto borrada.')));
      _recargar();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(textoError(e))));
      if (e is ApiException && e.statusCode == 409) _recargar();
    }
  }

  Future<void> _quitarLocal(FotoPendiente f) async {
    await _servicio.quitarDelTelefono(f);
    _recargar();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text('Fotos · ${widget.titulo}', overflow: TextOverflow.ellipsis)),
      body: FutureBuilder<_Datos>(
        future: _datos,
        builder: (context, snap) {
          if (!snap.hasData) return const Center(child: CircularProgressIndicator());
          final d = snap.data!;
          return RefreshIndicator(
            onRefresh: () async => _recargar(),
            child: ListView(padding: const EdgeInsets.all(16), children: [
              for (final e in widget.eventos) ..._seccion(e, d),
            ]),
          );
        },
      ),
    );
  }

  List<Widget> _seccion(EventoConFotos e, _Datos d) {
    final remotas = d.porEvento[e.id] ?? const <FotoEvidencia>[];
    final locales = d.locales[e.id] ?? const <FotoPendiente>[];
    final visibles = remotas.where((f) => !f.oculta).length;
    final error = d.errores[e.id];
    return [
      Padding(
        padding: const EdgeInsets.only(top: 8, bottom: 8),
        child: Semantics(
          header: true,
          child: Text(
            '${e.titulo}${e.estado == 'ANULADO' ? ' · anulado' : ''} · ${visibles == 1 ? '1 foto' : '$visibles fotos'}',
            style: const TextStyle(fontWeight: FontWeight.w800, color: AppColors.primary),
          ),
        ),
      ),
      if (error != null) Text(error, style: const TextStyle(color: AppColors.textMuted, fontSize: 13)),
      if (error == null && remotas.isEmpty && locales.isEmpty)
        const Text('Sin fotos de evidencia.', style: TextStyle(color: AppColors.textMuted, fontSize: 13)),
      Wrap(spacing: 8, runSpacing: 8, children: [
        for (var i = 0; i < remotas.length; i++)
          _MiniaturaErp(
            foto: remotas[i],
            numero: i + 1,
            encabezados: d.encabezados,
            puedeBorrar: e.estado == 'REGISTRADO' && (remotas[i].usuarioId == null || remotas[i].usuarioId == d.yo),
            onBorrar: () => _borrar(remotas[i]),
          ),
        for (final f in locales) _MiniaturaLocal(foto: f, onQuitar: f.rechazada ? () => _quitarLocal(f) : null),
      ]),
      const Divider(height: 24),
    ];
  }
}

class _Datos {
  _Datos(this.encabezados, this.yo, this.porEvento, this.errores, this.locales);
  final Map<String, String> encabezados;
  final int? yo;
  final Map<int, List<FotoEvidencia>> porEvento;
  final Map<int, String> errores;
  final Map<int, List<FotoPendiente>> locales;
}

class _MiniaturaErp extends StatelessWidget {
  const _MiniaturaErp({required this.foto, required this.numero, required this.encabezados, required this.puedeBorrar, required this.onBorrar});
  final FotoEvidencia foto;
  final int numero;
  final Map<String, String> encabezados;
  final bool puedeBorrar;
  final VoidCallback onBorrar;

  @override
  Widget build(BuildContext context) {
    final etiqueta = foto.oculta
        ? 'Foto $numero, oculta por el docente${foto.motivoOcultar == null ? '' : ': ${foto.motivoOcultar}'}'
        : 'Foto $numero de la evidencia. Toca para verla grande';
    return SizedBox(
      width: 104,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Semantics(
          image: true,
          button: true,
          label: etiqueta,
          excludeSemantics: true,
          child: InkWell(
            borderRadius: BorderRadius.circular(10),
            onTap: () => Navigator.push(
              context,
              MaterialPageRoute(
                builder: (_) => Scaffold(
                  backgroundColor: Colors.black,
                  appBar: AppBar(title: Text('Foto $numero'), backgroundColor: Colors.black, foregroundColor: Colors.white),
                  body: Center(
                    child: InteractiveViewer(
                      child: Image.network(ApiClient.urlDelErp(foto.url).toString(), headers: encabezados,
                          errorBuilder: (_, _, _) => const Text('No se pudo cargar la foto.', style: TextStyle(color: Colors.white))),
                    ),
                  ),
                ),
              ),
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: SizedBox(
                width: 104,
                height: 104,
                child: Stack(fit: StackFit.expand, children: [
                  Image.network(ApiClient.urlDelErp(foto.urlMiniatura).toString(), headers: encabezados, fit: BoxFit.cover,
                      color: foto.oculta ? Colors.white.withValues(alpha: 0.6) : null, colorBlendMode: foto.oculta ? BlendMode.lighten : null,
                      errorBuilder: (_, _, _) => const ColoredBox(color: AppColors.surfaceTonal, child: Icon(Icons.broken_image_outlined))),
                  if (foto.oculta)
                    const Align(alignment: Alignment.center, child: Icon(Icons.visibility_off_outlined, color: AppColors.textMuted, size: 32)),
                ]),
              ),
            ),
          ),
        ),
        if (foto.oculta)
          Text('Oculta: ${foto.motivoOcultar ?? 'sin motivo'}', style: const TextStyle(fontSize: 11, color: AppColors.danger), maxLines: 3, overflow: TextOverflow.ellipsis),
        if (puedeBorrar)
          Semantics(
            button: true,
            label: 'Borrar la foto $numero',
            excludeSemantics: true,
            child: TextButton.icon(
              style: TextButton.styleFrom(minimumSize: const Size(48, 48), padding: EdgeInsets.zero),
              onPressed: onBorrar,
              icon: const Icon(Icons.delete_outline, size: 18),
              label: const Text('Borrar'),
            ),
          ),
      ]),
    );
  }
}

class _MiniaturaLocal extends StatelessWidget {
  const _MiniaturaLocal({required this.foto, this.onQuitar});
  final FotoPendiente foto;
  final VoidCallback? onQuitar;

  @override
  Widget build(BuildContext context) {
    final texto = foto.rechazada ? 'No se subió: ${foto.error ?? ''}' : 'Por subir';
    return SizedBox(
      width: 104,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Semantics(
          image: true,
          button: true,
          label: 'Foto en el teléfono. $texto',
          excludeSemantics: true,
          child: InkWell(
            borderRadius: BorderRadius.circular(10),
            onTap: () => verFotoLocal(context, foto.ruta),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: SizedBox(
                width: 104,
                height: 104,
                child: Image.file(File(foto.ruta), fit: BoxFit.cover, cacheWidth: 220,
                    errorBuilder: (_, _, _) => const ColoredBox(color: AppColors.surfaceTonal, child: Icon(Icons.broken_image_outlined))),
              ),
            ),
          ),
        ),
        Text(texto, style: TextStyle(fontSize: 11, color: foto.rechazada ? AppColors.danger : const Color(0xFF92400E)), maxLines: 4, overflow: TextOverflow.ellipsis),
        if (onQuitar != null)
          Semantics(
            button: true,
            label: 'Quitar del teléfono la foto que no se subió',
            excludeSemantics: true,
            child: TextButton(style: TextButton.styleFrom(minimumSize: const Size(48, 48), padding: EdgeInsets.zero), onPressed: onQuitar, child: const Text('Quitar')),
          ),
      ]),
    );
  }
}
