import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/physics.dart';

import '../config/asistente.dart';
import '../theme/app_theme.dart';

/// Imágenes de Anona y su precarga. Se usa siempre el mismo [ImageProvider] (con el tamaño de decodificación ya fijado)
/// para que la precarga y el widget compartan la misma entrada de la caché de imágenes.
class AnonaImagenes {
  AnonaImagenes._();

  /// Alto de Anona en la bienvenida: un tercio de la pantalla, entre 160 y 260.
  static double altoBienvenida(BuildContext context) => (MediaQuery.sizeOf(context).height * 0.30).clamp(160.0, 260.0);

  static ImageProvider cuerpo(BuildContext context, double alto) =>
      ResizeImage(const AssetImage(AsistenteConfig.imagen), height: (alto * MediaQuery.devicePixelRatioOf(context)).round(), policy: ResizeImagePolicy.fit);

  static ImageProvider avatar(BuildContext context, double tam) =>
      ResizeImage(const AssetImage(AsistenteConfig.avatar), width: (tam * MediaQuery.devicePixelRatioOf(context)).round());

  /// Tamaños de avatar usados en el chat (cabecera y burbujas).
  static const double avatarCabecera = 34;
  static const double avatarMensaje = 28;

  /// Precarga lo que muestra el chat; se llama antes de abrirlo para que Anona aparezca sin parpadeo.
  static Future<void> precargar(BuildContext context) async {
    final errores = <Object>[];
    void onError(Object e, StackTrace? _) => errores.add(e); // sin imagen se usa el avatar dibujado
    await Future.wait([
      precacheImage(cuerpo(context, altoBienvenida(context)), context, onError: onError),
      precacheImage(avatar(context, avatarCabecera), context, onError: onError),
      precacheImage(avatar(context, avatarMensaje), context, onError: onError),
    ]);
  }
}

/// Avatar provisional dibujado en código (si la imagen no carga): círculo verde con la inicial.
class _AvatarDibujado extends StatelessWidget {
  const _AvatarDibujado({required this.tam});
  final double tam;
  @override
  Widget build(BuildContext context) => Container(
    width: tam,
    height: tam,
    alignment: Alignment.center,
    decoration: const BoxDecoration(color: AppColors.secondaryMid, shape: BoxShape.circle),
    child: Text(
      AsistenteConfig.nombre.characters.first,
      style: TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: tam * 0.45),
    ),
  );
}

/// Anona pequeña y ESTÁTICA (cabecera y junto a cada respuesta): no anima nada para ahorrar recursos.
class AnonaAvatar extends StatelessWidget {
  const AnonaAvatar({super.key, this.tam = AnonaImagenes.avatarMensaje});
  final double tam;

  @override
  Widget build(BuildContext context) => Semantics(
    label: AsistenteConfig.nombre,
    image: true,
    child: Container(
      width: tam,
      height: tam,
      decoration: const BoxDecoration(color: Color(0xFFDCEFD9), shape: BoxShape.circle),
      clipBehavior: Clip.antiAlias, // recorte simple (sin saveLayer)
      child: Image(
        image: AnonaImagenes.avatar(context, tam),
        fit: BoxFit.cover,
        gaplessPlayback: true,
        excludeFromSemantics: true,
        errorBuilder: (_, _, _) => _AvatarDibujado(tam: tam),
      ),
    ),
  );
}

/// Anona grande y animada para la bienvenida del chat:
/// - flota y respira suave (un solo controlador en bucle);
/// - saluda al abrir (balanceo corto + globo «¡Hola!»);
/// - se inclina en 3D (perspectiva con Matrix4) según el dedo al tocarla o arrastrarla y vuelve sola con un resorte.
///
/// Rendimiento: solo se repinta su [RepaintBoundary]; la imagen se construye una vez y se decodifica al tamaño mostrado;
/// la sombra es un óvalo con degradado (sin desenfoque ni capas de opacidad). Las animaciones se detienen con la app en
/// segundo plano, cuando otra pantalla la cubre (TickerMode) y al salir de la bienvenida (se desecha el widget).
/// Con «reducir animaciones» del sistema queda quieta y el saludo aparece sin movimiento.
class AnonaMascota extends StatefulWidget {
  const AnonaMascota({super.key, required this.alto, this.saludo});

  final double alto;

  /// Texto del globo de saludo (null = sin globo).
  final String? saludo;

  @override
  State<AnonaMascota> createState() => AnonaMascotaState();
}

@visibleForTesting
class AnonaMascotaState extends State<AnonaMascota> with TickerProviderStateMixin, WidgetsBindingObserver {
  late final AnimationController _flotar = AnimationController(vsync: this, duration: const Duration(milliseconds: 3600));
  late final AnimationController _saludo = AnimationController(vsync: this, duration: const Duration(milliseconds: 1500));
  late final AnimationController _vuelta = AnimationController.unbounded(vsync: this);
  final _inclinacion = ValueNotifier<Offset>(Offset.zero);
  Offset _alSoltar = Offset.zero;
  bool _reducir = false;
  bool _primerPlano = true;
  bool _saludoHecho = false;

  /// Para pruebas: inclinación actual (x, y en -1..1).
  @visibleForTesting
  Offset get inclinacion => _inclinacion.value;

  /// Para pruebas: true si alguna animación propia está corriendo.
  @visibleForTesting
  bool get animando => _flotar.isAnimating || _saludo.isAnimating || _vuelta.isAnimating;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final estado = WidgetsBinding.instance.lifecycleState;
    _primerPlano = estado == null || estado == AppLifecycleState.resumed;
    _vuelta.addListener(() => _inclinacion.value = _alSoltar * _vuelta.value);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reducir = MediaQuery.disableAnimationsOf(context);
    _actualizar();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _primerPlano = state == AppLifecycleState.resumed;
    _actualizar();
  }

  void _actualizar() {
    if (_reducir || !_primerPlano) {
      _flotar.stop();
      _vuelta.stop();
      if (_saludo.isAnimating) _saludo.value = 1; // el globo queda visible, sin movimiento
      if (_reducir) {
        _saludo.value = 1;
        _inclinacion.value = Offset.zero;
      }
      return;
    }
    if (!_flotar.isAnimating) _flotar.repeat();
    if (!_saludoHecho) {
      _saludoHecho = true;
      _saludo.forward(from: 0);
    }
  }

  void _inclinar(Offset pos, Size tam) {
    if (_reducir) return;
    _vuelta.stop();
    _inclinacion.value = Offset(
      ((pos.dx / tam.width) * 2 - 1).clamp(-1.0, 1.0),
      ((pos.dy / tam.height) * 2 - 1).clamp(-1.0, 1.0),
    );
  }

  void _soltar() {
    if (_reducir || _inclinacion.value == Offset.zero) return;
    _alSoltar = _inclinacion.value;
    _vuelta.value = 1;
    // Resorte poco amortiguado: vuelve a su sitio con un pequeño rebote.
    _vuelta.animateWith(SpringSimulation(const SpringDescription(mass: 1, stiffness: 160, damping: 10), 1, 0, 0));
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _flotar.dispose();
    _saludo.dispose();
    _vuelta.dispose();
    _inclinacion.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final alto = widget.alto;
    final ancho = alto * 1.12;
    // La imagen se arma una sola vez por build y se pasa como `child` a los AnimatedBuilder (no se reconstruye por cuadro).
    final imagen = Image(
      image: AnonaImagenes.cuerpo(context, alto),
      height: alto,
      fit: BoxFit.contain,
      filterQuality: FilterQuality.medium,
      gaplessPlayback: true,
      semanticLabel: '${AsistenteConfig.nombre}, la asistente fitosanitaria, saludando',
      errorBuilder: (_, _, _) => _AvatarDibujado(tam: alto * 0.7),
    );
    final saludo = widget.saludo;

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        RepaintBoundary(
          child: SizedBox(
            width: ancho,
            height: alto + 36, // 14 px de margen arriba: el vaivén sube la imagen hasta 10 px y no debe recortarse
            child: LayoutBuilder(
              // Listener (punteros crudos) y no GestureDetector: no compite con el desplazamiento de la lista, así la
              // inclinación sigue al dedo aunque el gesto sea vertical.
              builder: (context, c) => Listener(
                key: const Key('anona_mascota'),
                behavior: HitTestBehavior.opaque,
                onPointerDown: (e) => _inclinar(e.localPosition, c.biggest),
                onPointerMove: (e) => _inclinar(e.localPosition, c.biggest),
                onPointerUp: (_) => _soltar(),
                onPointerCancel: (_) => _soltar(),
                child: AnimatedBuilder(
                  animation: Listenable.merge([_flotar, _saludo, _inclinacion]),
                  child: imagen,
                  builder: (context, child) {
                    final t = _flotar.value * 2 * math.pi;
                    final sube = _reducir ? 0.0 : (math.sin(t) + 1) * 5; // 0..10 px
                    final respira = _reducir ? 0.0 : math.sin(t * 2 + math.pi / 2) * 0.012;
                    final s = _saludo.value;
                    final ola = _reducir ? 0.0 : math.sin(s * 4 * math.pi) * 0.07 * (1 - s);
                    final inc = _inclinacion.value;
                    final m = Matrix4.identity()
                      ..setEntry(3, 2, 0.0015) // perspectiva
                      ..translateByDouble(0.0, -sube, 0.0, 1.0)
                      ..rotateX(-inc.dy * 0.35)
                      ..rotateY(inc.dx * 0.45)
                      ..rotateZ(ola)
                      ..scaleByDouble(1 + respira * 0.6, 1 + respira, 1.0, 1.0);
                    final sombra = 1 - sube / 30; // la sombra se achica al subir
                    return Stack(
                      alignment: Alignment.bottomCenter,
                      children: [
                        Positioned(
                          bottom: 2,
                          child: Transform.scale(
                            scaleX: sombra,
                            scaleY: sombra,
                            child: CustomPaint(size: Size(alto * 0.55, 16), painter: const _SombraPiso()),
                          ),
                        ),
                        Positioned(
                          left: 0,
                          right: 0,
                          top: 14,
                          bottom: 10,
                          child: Transform(key: const Key('anona_transformacion'), alignment: Alignment.center, transform: m, child: child),
                        ),
                      ],
                    );
                  },
                ),
              ),
            ),
          ),
        ),
        if (saludo != null)
          ScaleTransition(
            key: const Key('anona_saludo'),
            scale: CurvedAnimation(parent: _saludo, curve: const Interval(0.05, 0.45, curve: Curves.easeOutBack)),
            child: _Globo(texto: saludo),
          ),
      ],
    );
  }
}

/// Sombra suave en el piso: óvalo con degradado radial (barato: sin desenfoque ni capas).
class _SombraPiso extends CustomPainter {
  const _SombraPiso();
  @override
  void paint(Canvas canvas, Size size) {
    final r = Offset.zero & size;
    canvas.drawOval(
      r,
      Paint()
        ..shader = const RadialGradient(colors: [Color(0x33000000), Color(0x00000000)]).createShader(r),
    );
  }

  @override
  bool shouldRepaint(_SombraPiso oldDelegate) => false;
}

class _Globo extends StatelessWidget {
  const _Globo({required this.texto});
  final String texto;
  @override
  Widget build(BuildContext context) => Container(
    margin: const EdgeInsets.only(top: 6),
    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(16),
      border: Border.all(color: const Color(0xFFCFE6CC)),
    ),
    child: Text(texto, textAlign: TextAlign.center, style: const TextStyle(fontWeight: FontWeight.w600, color: AppColors.primary)),
  );
}

/// Tres puntos mientras Anona prepara la respuesta. Solo existe mientras se espera; con «reducir animaciones» son fijos.
class PuntosEscribiendo extends StatefulWidget {
  const PuntosEscribiendo({super.key});
  @override
  State<PuntosEscribiendo> createState() => _PuntosEscribiendoState();
}

class _PuntosEscribiendoState extends State<PuntosEscribiendo> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1100));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _c.stop();
    } else if (!_c.isAnimating) {
      _c.repeat();
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => RepaintBoundary(
    child: SizedBox(
      width: 30,
      height: 12,
      child: AnimatedBuilder(
        animation: _c,
        builder: (_, _) => CustomPaint(painter: _Puntos(_c.value)),
      ),
    ),
  );
}

class _Puntos extends CustomPainter {
  _Puntos(this.v);
  final double v;
  @override
  void paint(Canvas canvas, Size size) {
    for (var i = 0; i < 3; i++) {
      final fase = (v - i * 0.18) % 1.0;
      final sube = fase < 0.5 ? math.sin(fase * 2 * math.pi) * 3 : 0.0;
      canvas.drawCircle(Offset(5 + i * 10.0, size.height / 2 - sube), 3, Paint()..color = AppColors.secondaryDark);
    }
  }

  @override
  bool shouldRepaint(_Puntos old) => old.v != v;
}
