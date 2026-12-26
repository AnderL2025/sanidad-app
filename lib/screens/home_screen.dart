import 'dart:async';
import '../theme/app_theme.dart';
import '../config/asistente.dart';
import 'package:material_ui/material_ui.dart';
import 'chatbot_screen.dart';
import 'mis_tareas_screen.dart';
import 'seleccionar_lote_screen.dart';
import '../widgets/anona_mascota.dart';
import '../widgets/catalogo_resumen_card.dart';
import '../services/cambios.dart';
import '../services/erp_service.dart';
import '../services/precarga.dart';
import '../services/sanidad_service.dart';
import 'pendientes_screen.dart';
import 'sincronizacion_screen.dart';
import '../models/usuario_sesion.dart';
import '../services/api_client.dart';
import '../services/auth_service.dart';
import '../services/cola_sincronizacion.dart';
import '../services/fotos_evidencia.dart';
import '../widgets/indicador_sincronizacion.dart';
import 'perfil_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> with WidgetsBindingObserver {
  int _selectedTab = 0;
  final _sanidad = SanidadService();
  final _erp = ErpService();
  final _cola = ColaSincronizacion();
  final _api = ApiClient();
  Timer? _revision;
  int _pendientes = 0;
  bool _sincronizando = false;
  bool _sinConexion = false;
  UsuarioSesion? _usuario;

  @override
  void initState() {
    super.initState();
    _revisarConexion();
    _sincronizar().then((_) => _precargar()); // al abrir: envía lo guardado y refresca lo local
    WidgetsBinding.instance.addObserver(this);
    // Imagen de Anona decodificada antes de abrir el chat (después del primer cuadro, sin retrasar el inicio).
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) AnonaImagenes.precargar(context);
    });
    // Sin conexión se revisa cada 10 s para recuperarse pronto; con conexión, cada 30 s.
    _revision = Timer.periodic(const Duration(seconds: 10), (t) {
      if (_sinConexion || t.tick % 3 == 0) _revisarConexion();
    });
    sanidadSinConexion.addListener(_alCambiarConexion);
    AuthService.instance.obtenerUsuarioActual().then((u) {
      if (mounted) setState(() => _usuario = u);
    });
    cambiosDeDatos.addListener(_recontarPendientes);
    FotosEvidencia.instance.ultimoRechazo.addListener(_avisarFotoRechazada);
  }

  /// El ERP rechazó una foto (403, 409, 422…): se avisa en español; la foto queda en Sincronización con el motivo.
  void _avisarFotoRechazada() {
    final m = FotosEvidencia.instance.ultimoRechazo.value;
    if (m == null || !mounted) return;
    FotosEvidencia.instance.ultimoRechazo.value = null;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m), duration: const Duration(seconds: 8)));
    _recontarPendientes();
  }

  @override
  void dispose() {
    cambiosDeDatos.removeListener(_recontarPendientes);
    FotosEvidencia.instance.ultimoRechazo.removeListener(_avisarFotoRechazada);
    WidgetsBinding.instance.removeObserver(this);
    _revision?.cancel();
    sanidadSinConexion.removeListener(_alCambiarConexion);
    super.dispose();
  }

  Future<void> _recontarPendientes() async {
    final n = await _sanidad.contarPendientes();
    if (mounted) setState(() => _pendientes = n);
  }

  void _alCambiarConexion() {
    if (mounted && _sinConexion != sanidadSinConexion.value) setState(() => _sinConexion = sanidadSinConexion.value);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState estado) {
    if (estado == AppLifecycleState.resumed) _revisarConexion();
  }

  /// Cada cierto tiempo y al volver a la app: si regresó la conexión, envía lo pendiente.
  Future<void> _revisarConexion() async {
    final volvio = _sinConexion;
    final hayRed = await _api.alcanzable();
    if (!mounted) return;
    if (!hayRed) {
      if (!_sinConexion) setState(() => _sinConexion = true);
      return;
    }
    if (!volvio && _pendientes == 0) return;
    setState(() => _sinConexion = false);
    await _sincronizar(reintentarErrores: false, forzarFotos: volvio); // al volver la conexión, las fotos sin esperar
    if (volvio) await _precargar();
    avisarCambioDeDatos();
  }

  Future<void> _sincronizar({bool reintentarErrores = true, bool? forzarFotos}) async {
    if (_sincronizando) return;
    _sincronizando = true;
    ResumenSync? r;
    try {
      r = await _cola.sincronizar(reintentarErrores: reintentarErrores, forzarFotos: forzarFotos);
    } catch (e) {
      if (mounted && ApiClient.esErrorDeRed(e)) setState(() => _sinConexion = true);
    }
    final n = await _sanidad.contarPendientes();
    _sincronizando = false;
    if (!mounted) return;
    setState(() {
      _pendientes = n;
      if (r != null) _sinConexion = r.sinConexion;
    });
  }

  /// Guarda en el teléfono lo necesario para trabajar sin conexión.
  Future<void> _precargar() async {
    try {
      await precargarDatos(_sanidad, _erp);
    } catch (_) {}
  }

  /// Deslizar hacia abajo: envía lo pendiente y refresca los datos.
  Future<void> _actualizar() async {
    await _sincronizar();
    await _precargar();
    avisarCambioDeDatos();
  }

  Future<void> _abrirPendientes() async {
    await Navigator.push(context, MaterialPageRoute(builder: (_) => const SincronizacionScreen()));
    final n = await _sanidad.contarPendientes();
    if (mounted) setState(() => _pendientes = n);
  }

  @override
  Widget build(BuildContext context) {
    // Con la letra grande del sistema las dos líneas del título no caben en los 56 de la barra: crece con ellas.
    final escala = MediaQuery.textScalerOf(context).scale(1);
    return Scaffold(
      appBar: AppBar(
        toolbarHeight: escala > 1 ? kToolbarHeight + (escala - 1) * 40 : kToolbarHeight,
        // Marca única «AgroGestión · Sanidad»: el logo del inicio de sesión, la plataforma arriba y el módulo abajo.
        title: Semantics(
          header: true,
          label: 'AgroGestión · Sanidad',
          excludeSemantics: true,
          child: Row(children: [
            // Solo el símbolo, sin recuadro. El Logo.png es verde sobre blanco y sobre la barra verde no se veía
            // (1,05:1 el verde oscuro): aquí va su versión clara, blanca con transparencia (11,08:1 y 7,71:1).
            SizedBox(
              width: 36,
              height: 36,
              child: Image.asset('assets/logo_claro.png', fit: BoxFit.contain),
            ),
            const SizedBox(width: 10),
            const Flexible(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text('AgroGestión', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12)),
                  Text('Sanidad', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
                ],
              ),
            ),
          ]),
        ),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: Semantics(
              button: true,
              label: 'Abrir perfil',
              child: InkWell(
                customBorder: const CircleBorder(),
                onTap: _abrirPerfil,
                // Zona tocable de 48 × 48 (recomendación de accesibilidad); el círculo sigue siendo de 40.
                child: Container(
                  width: 48,
                  height: 48,
                  alignment: Alignment.center,
                  child: CircleAvatar(
                  backgroundColor: Colors.white,
                  child: Text(_usuario?.iniciales ?? '', style: const TextStyle(color: AppColors.primary, fontWeight: FontWeight.bold)),
                ),
                ),
              ),
            ),
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _actualizar,
        child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(16),
        children: [
          Row(
            children: [
              _chip(Icons.circle, 'Granja Experimental El Carmen', AppColors.primarySoft, AppColors.primary),
              const SizedBox(width: 8),
              IndicadorSincronizacion(pendientes: _pendientes, sinConexion: _sinConexion, onTap: _abrirPendientes),
            ],
          ),
          const SizedBox(height: 20),

          // Encabezado general de la pantalla (ya no es un saludo personal,
          // es el título del módulo, visible para cualquier rol).
          Text(
            'GESTIÓN FITOSANITARIA',
            style: TextStyle(
              color: AppColors.primary,
              fontSize: 12,
              fontWeight: FontWeight.w700,
              letterSpacing: 1.2,
            ),
          ),
          const SizedBox(height: 4),
          Text('Sanidad vegetal', style: Theme.of(context).textTheme.headlineSmall),
          const SizedBox(height: 4),
          // La granja ya está en el chip de arriba: aquí solo el cultivo.
          Text(
            'Annona muricata (guanábana)',
            style: TextStyle(color: AppColors.textMuted),
          ),
          const SizedBox(height: 20),

            const CatalogoResumenCard(),

          const SizedBox(height: 24),
          Text('Acciones de Campo', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 12),
          _accionPrimaria(
            icon: Icons.add_circle_outline,
            titulo: 'Registrar afectación',
            subtitulo: 'Nuevo reporte de enfermedad o plaga por lote y planta',
            onTap: () => Navigator.push(
              context,
              MaterialPageRoute(
                builder: (_) => const SeleccionarLoteScreen(modo: ModoSeleccionLote.registrar),
              ),
            ),
          ),
          const SizedBox(height: 12),
          _accionSecundaria(
            icon: Icons.assignment_outlined,
            titulo: 'Labores fitosanitarias',
            subtitulo: 'Inspecciones, tratamientos y reinspecciones asignados',
            onTap: () => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => const MisTareasScreen()),
            ),
          ),
          const SizedBox(height: 12),
          _accionSecundaria(
            icon: Icons.history,
            titulo: 'Historial',
            subtitulo: 'Qué pasó en cada lote y planta',
            onTap: () => Navigator.push(
              context,
              MaterialPageRoute(
                builder: (_) => const SeleccionarLoteScreen(modo: ModoSeleccionLote.historial),
              ),
            ),
          ),
        ],
      ),
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _selectedTab,
        onDestinationSelected: _onTabSelected,
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.eco_outlined),
            selectedIcon: Icon(Icons.eco),
            label: 'Inicio',
          ),
          NavigationDestination(
            icon: Icon(Icons.pending_actions_outlined),
            selectedIcon: Icon(Icons.pending_actions),
            label: 'Pendientes',
          ),
          NavigationDestination(
            icon: Icon(Icons.smart_toy_outlined),
            selectedIcon: Icon(Icons.smart_toy),
            label: AsistenteConfig.nombre,
          ),
          NavigationDestination(
            icon: Icon(Icons.person_outline),
            selectedIcon: Icon(Icons.person),
            label: 'Perfil',
          ),
        ],
      ),
    );
  }

  void _abrirPerfil() => Navigator.push(context, MaterialPageRoute(builder: (_) => const PerfilScreen()));

  void _onTabSelected(int i) {
    switch (i) {
      case 0:
        setState(() => _selectedTab = 0);
        break;
      case 1:
        Navigator.push(context, MaterialPageRoute(builder: (_) => const PendientesScreen()));
        break;
      case 2: // Asistente fitosanitario (chatbot del backend de Sanidad)
        Navigator.push(context, MaterialPageRoute(builder: (_) => const ChatbotScreen()));
        break;
      case 3:
        _abrirPerfil();
        break;
    }
  }

  Widget _chip(IconData icon, String label, Color bg, Color fg) {
    return Expanded(
        child: Container(
        constraints: const BoxConstraints(minHeight: 48), // misma altura que el indicador de envío, que se toca
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(24)),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 12, color: fg),
            const SizedBox(width: 6),
            Flexible(
              child: Text(label,
                  style: TextStyle(fontSize: 11, color: fg, fontWeight: FontWeight.w600),
                  overflow: TextOverflow.ellipsis),
            ),
          ],
        ),
        ),
    );
  }

  Widget _accionPrimaria({
    required IconData icon,
    required String titulo,
    required String subtitulo,
    required VoidCallback onTap,
  }) {
    return DecoratedBox(
      decoration: BoxDecoration(borderRadius: BorderRadius.circular(AppForma.tarjeta), boxShadow: AppForma.sombra),
      child: Material(
      color: AppColors.primary,
      borderRadius: BorderRadius.circular(AppForma.tarjeta),
      child: InkWell(
        borderRadius: BorderRadius.circular(AppForma.tarjeta),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.14), borderRadius: BorderRadius.circular(AppForma.casilla)),
                child: Icon(icon, color: Colors.white, size: 26),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(titulo,
                        style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 16)),
                    const SizedBox(height: 2),
                    Text(subtitulo, style: const TextStyle(color: Colors.white70, fontSize: 12.5)),
                  ],
                ),
              ),
              const Icon(Icons.chevron_right, color: Colors.white),
            ],
          ),
        ),
      ),
      ),
    );
  }

  Widget _accionSecundaria({
    required IconData icon,
    required String titulo,
    required String subtitulo,
    required VoidCallback onTap,
  }) {
    return DecoratedBox(
      decoration: BoxDecoration(borderRadius: BorderRadius.circular(AppForma.tarjeta), boxShadow: AppForma.sombra),
      child: Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(AppForma.tarjeta),
      child: InkWell(
        borderRadius: BorderRadius.circular(AppForma.tarjeta),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(AppForma.tarjeta),
            border: Border.all(color: AppColors.border),
          ),
          child: Row(
            children: [
              Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(color: AppColors.primarySoft, borderRadius: BorderRadius.circular(AppForma.casilla)),
                child: Icon(icon, color: AppColors.primary),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(titulo, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15.5)),
                    const SizedBox(height: 2),
                    Text(subtitulo, style: TextStyle(fontSize: 12.5, color: AppColors.textMuted)),
                  ],
                ),
              ),
              const Icon(Icons.chevron_right, color: AppColors.textMuted),
            ],
          ),
        ),
      ),
      ),
    );
  }
}
