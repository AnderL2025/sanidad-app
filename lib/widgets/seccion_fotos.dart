import 'dart:io';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart' show PlatformException;
import '../services/fotos_evidencia.dart';
import '../theme/app_theme.dart';

/// Fotos de un formulario (detección, tratamiento o reinspección) mientras no se guarda. Si el usuario sale sin
/// guardar, las fotos se borran del teléfono; al guardar pasan a la cola persistente con el uuid del evento.
class FotosFormulario extends ChangeNotifier {
  FotosFormulario({FotosEvidencia? servicio}) : _servicioPropio = servicio;
  final FotosEvidencia? _servicioPropio;
  FotosEvidencia get _servicio => _servicioPropio ?? FotosEvidencia.instance;

  final List<FotoTomada> fotos = [];
  bool tomando = false;
  bool _entregadas = false;
  String? _eventoLocalId;

  bool get llenas => fotos.length >= maximoFotosPorEvento;

  /// Abre la cámara. Devuelve un mensaje de error para mostrar, o null.
  Future<String?> tomar() async {
    if (tomando || llenas) return null;
    tomando = true;
    notifyListeners();
    try {
      final f = await _servicio.tomarFoto();
      if (f != null) fotos.add(f);
      return null;
    } on PlatformException catch (e) {
      return e.code.contains('denied') ? 'La app no tiene permiso para usar la cámara. Actívalo en los ajustes del teléfono.' : 'No se pudo abrir la cámara.';
    } catch (e) {
      return 'No se pudo procesar la foto. Inténtalo de nuevo.';
    } finally {
      tomando = false;
      notifyListeners();
    }
  }

  Future<void> quitar(FotoTomada f) async {
    fotos.remove(f);
    notifyListeners();
    await _servicio.descartarTomada(f);
  }

  /// Deja las fotos en la cola del teléfono con el uuid de su evento (antes de enviar el evento).
  Future<void> encolar({required String eventoLocalId, int? tareaId, String descripcion = ''}) async {
    await _servicio.encolar(List.of(fotos), eventoLocalId: eventoLocalId, tareaId: tareaId, descripcion: descripcion);
    _entregadas = true;
    _eventoLocalId = eventoLocalId;
  }

  /// El servidor rechazó el evento: las fotos vuelven al formulario (salen de la cola) para guardarlas al corregir.
  Future<void> devolver() async {
    final id = _eventoLocalId;
    if (!_entregadas || id == null) return;
    await _servicio.sacarDeLaCola(id);
    _entregadas = false;
  }

  /// Al cerrar el formulario sin guardar, las fotos tomadas no quedan ocupando espacio.
  @override
  void dispose() {
    if (!_entregadas) {
      for (final f in fotos) {
        _servicio.descartarTomada(f);
      }
    }
    super.dispose();
  }
}

/// Aviso para la confirmación de guardar cuando faltan fotos para el mínimo; null si no falta ninguna.
String? avisoFaltanFotos({required int tiene, required int minimo}) {
  if (tiene >= minimo) return null;
  final faltan = minimo - tiene;
  return 'Este registro pide $minimo ${minimo == 1 ? 'foto' : 'fotos'} de evidencia y ${tiene == 0 ? 'no tomaste ninguna' : 'llevas $tiene'} '
      '(${faltan == 1 ? 'falta 1' : 'faltan $faltan'}). Puedes guardarlo igual, pero el docente verá que falta.';
}

/// DEF-13: si el evento es de una labor y le faltan fotos para el mínimo, devuelve por qué NO se puede guardar
/// (contrato de fotos: no dejar cerrar el evento sin cumplir el mínimo). Sin labor las fotos son recomendadas: null
/// (ahí solo se avisa con [avisoFaltanFotos]).
String? bloqueoPorFotos({required int tiene, required int minimo, required bool conLabor}) {
  if (!conLabor || tiene >= minimo) return null;
  final faltan = minimo - tiene;
  return tiene == 0
      ? 'Esta labor pide $minimo ${minimo == 1 ? 'foto' : 'fotos'} de evidencia: toma ${minimo == 1 ? '1 foto' : '$minimo fotos'} antes de guardar.'
      : 'Esta labor pide $minimo fotos de evidencia y llevas $tiene (${faltan == 1 ? 'falta 1' : 'faltan $faltan'}).';
}

/// Botón «Tomar foto», vista previa con la opción de quitar cada foto y el contador «Fotos: N de M».
class SeccionFotos extends StatelessWidget {
  const SeccionFotos({super.key, required this.control, required this.minimo, this.habilitado = true, this.onError});

  final FotosFormulario control;
  final int minimo; // 0 = opcionales
  final bool habilitado;
  final void Function(String mensaje)? onError;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: control,
      builder: (context, _) {
        final n = control.fotos.length;
        final falta = minimo > 0 && n < minimo;
        final contador = minimo > 0 ? 'Fotos: $n de $minimo' : 'Fotos: $n (opcionales)';
        final leer = minimo > 0
            ? 'Fotos de evidencia: $n de $minimo${falta ? ', ${minimo - n == 1 ? 'falta 1' : 'faltan ${minimo - n}'}' : ', completas'}'
            : 'Fotos de evidencia opcionales: $n tomadas';
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Padding(
            padding: const EdgeInsets.only(top: 18, bottom: 6),
            // Wrap: con letra grande el contador baja a la línea siguiente en vez de desbordarse.
            child: Wrap(alignment: WrapAlignment.spaceBetween, spacing: 12, runSpacing: 2, children: [
              Text('Fotos de evidencia', style: Theme.of(context).textTheme.labelLarge),
              Semantics(
                label: leer,
                liveRegion: true,
                excludeSemantics: true,
                child: Text(contador, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: falta ? AppColors.danger : AppColors.primary)),
              ),
            ]),
          ),
          if (n > 0)
            Wrap(spacing: 8, runSpacing: 8, children: [
              for (var i = 0; i < n; i++) _Miniatura(foto: control.fotos[i], numero: i + 1, habilitado: habilitado, onQuitar: () => control.quitar(control.fotos[i])),
            ]),
          const SizedBox(height: 8),
          Semantics(
            button: true,
            label: control.llenas ? 'Ya tienes $maximoFotosPorEvento fotos, el máximo' : 'Tomar foto de evidencia con la cámara',
            excludeSemantics: true,
            child: OutlinedButton.icon(
              style: OutlinedButton.styleFrom(minimumSize: const Size(48, 48)),
              onPressed: !habilitado || control.tomando || control.llenas
                  ? null
                  : () async {
                      final error = await control.tomar();
                      if (error != null) onError?.call(error);
                    },
              icon: control.tomando
                  ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.photo_camera_outlined),
              label: Text(control.tomando ? 'Procesando foto...' : (control.llenas ? 'Máximo de $maximoFotosPorEvento fotos' : 'Tomar foto')),
            ),
          ),
          if (falta)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                minimo == 1 ? 'Este registro pide una foto de evidencia.' : 'Este registro pide $minimo fotos de evidencia.',
                style: const TextStyle(fontSize: 12, color: AppColors.textMuted),
              ),
            ),
        ]);
      },
    );
  }
}

class _Miniatura extends StatelessWidget {
  const _Miniatura({required this.foto, required this.numero, required this.habilitado, required this.onQuitar});
  final FotoTomada foto;
  final int numero;
  final bool habilitado;
  final VoidCallback onQuitar;

  @override
  Widget build(BuildContext context) {
    final kb = foto.bytes > 0 ? ', ${(foto.bytes / 1024).round()} KB' : '';
    return SizedBox(
      width: 88,
      height: 88,
      child: Stack(children: [
        Positioned.fill(
          child: Semantics(
            image: true,
            button: true,
            label: 'Foto $numero de la evidencia$kb. Toca para verla grande',
            excludeSemantics: true,
            child: InkWell(
              borderRadius: BorderRadius.circular(10),
              onTap: () => verFotoLocal(context, foto.ruta, titulo: 'Foto $numero'),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: Image.file(File(foto.ruta), fit: BoxFit.cover, cacheWidth: 200, errorBuilder: (_, _, _) => const ColoredBox(color: AppColors.surfaceTonal, child: Icon(Icons.broken_image_outlined))),
              ),
            ),
          ),
        ),
        Positioned(
          top: -6,
          right: -6,
          child: Semantics(
            button: true,
            label: 'Quitar la foto $numero',
            excludeSemantics: true,
            child: IconButton(
              constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
              onPressed: habilitado ? onQuitar : null,
              icon: const CircleAvatar(radius: 12, backgroundColor: Colors.black54, child: Icon(Icons.close, size: 16, color: Colors.white)),
            ),
          ),
        ),
      ]),
    );
  }
}

/// Foto del teléfono a pantalla completa.
Future<void> verFotoLocal(BuildContext context, String ruta, {String titulo = 'Foto'}) => Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => Scaffold(
          backgroundColor: Colors.black,
          appBar: AppBar(title: Text(titulo), backgroundColor: Colors.black, foregroundColor: Colors.white),
          body: Center(child: InteractiveViewer(child: Image.file(File(ruta)))),
        ),
      ),
    );
