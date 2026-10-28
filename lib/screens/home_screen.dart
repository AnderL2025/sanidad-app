import '../theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'seleccionar_lote_screen.dart';
import 'catalogo_fitosanitario_screen.dart';
import '../widgets/catalogo_resumen_card.dart';
import '../services/cambios.dart';
import '../services/sanidad_service.dart';
import 'pendientes_screen.dart';
import '../services/auth_service.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  int _selectedTab = 0;
  final _sanidad = SanidadService();
  int _pendientes = 0;
  bool _sincronizando = false;

  @override
  void initState() {
    super.initState();
    _sincronizar(silencioso: true); // al abrir: intenta enviar lo guardado sin conexión
    cambiosDeDatos.addListener(_recontarPendientes);
  }

  @override
  void dispose() {
    cambiosDeDatos.removeListener(_recontarPendientes);
    super.dispose();
  }

  Future<void> _recontarPendientes() async {
    final n = await _sanidad.contarPendientes();
    if (mounted) setState(() => _pendientes = n);
  }

  Future<void> _sincronizar({bool silencioso = false}) async {
    if (_sincronizando) return;
    setState(() => _sincronizando = true);
    ResumenSync? r;
    try {
      r = await _sanidad.sincronizarPendientes();
    } catch (_) {}
    final n = await _sanidad.contarPendientes();
    if (!mounted) return;
    setState(() {
      _pendientes = n;
      _sincronizando = false;
    });
    if (!silencioso && r != null) {
      final msg = r.sinConexion
          ? 'Sin conexión con el servidor. Pendientes: $n.'
          : r.enviados > 0
              ? 'Se enviaron ${r.enviados} registros.'
              : 'Todo está sincronizado.';
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
    }
  }

  Future<void> _abrirPendientes() async {
    await Navigator.push(context, MaterialPageRoute(builder: (_) => const PendientesScreen()));
    final n = await _sanidad.contarPendientes();
    if (mounted) setState(() => _pendientes = n);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: const [
            Text('ULEAM EL CARMEN', style: TextStyle(fontSize: 12)),
            Text('Sanidad', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
          ],
        ),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 16),
            child: CircleAvatar(
              backgroundColor: Colors.white,
              child: const Text('?', style: TextStyle(color: AppColors.primary, fontWeight: FontWeight.bold)),
            ),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Row(
            children: [
              _chip(Icons.circle, 'Granja ULEAM · El Carmen', AppColors.primarySoft, AppColors.primary),
              const SizedBox(width: 8),
              _chip(Icons.sync, _sincronizando ? 'Sincronizando...' : 'Actualizar', AppColors.tertiarySoft, AppColors.tertiary,
                  onTap: () => _sincronizar()),
            ],
          ),
          if (_pendientes > 0) ...[
            const SizedBox(height: 12),
            Material(
              color: AppColors.tertiarySoft,
              borderRadius: BorderRadius.circular(12),
              child: InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: _abrirPendientes,
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Row(
                    children: [
                      const Icon(Icons.cloud_off, color: AppColors.tertiary),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          '$_pendientes registro(s) pendientes de envío. Toca para revisarlos.',
                          style: const TextStyle(color: AppColors.tertiary, fontWeight: FontWeight.w600),
                        ),
                      ),
                      const Icon(Icons.chevron_right, color: AppColors.tertiary),
                    ],
                  ),
                ),
              ),
            ),
          ],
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
          Text(
            'Annona muricata (Guanábana) · Granja experimental El Carmen',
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
            icon: Icons.history,
            titulo: 'Historial de registros',
            subtitulo: 'Enfermedades y plagas, por lote y planta',
            onTap: () => Navigator.push(
              context,
              MaterialPageRoute(
                builder: (_) => const SeleccionarLoteScreen(modo: ModoSeleccionLote.historial),
              ),
            ),
          ),

          const SizedBox(height: 12),
          _infoBanner(
            'Sprint 2: gestión de plagas, tratamientos y registro de seguimiento',
          ),
        ],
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
            icon: Icon(Icons.timeline_outlined),
            selectedIcon: Icon(Icons.timeline),
            label: 'Seguimiento',
          ),
          NavigationDestination(
            icon: Icon(Icons.smart_toy_outlined),
            selectedIcon: Icon(Icons.smart_toy),
            label: 'Asistente',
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

  Future<void> _mostrarPerfil() async {
    final u = await AuthService.instance.obtenerUsuarioActual();
    if (!mounted) return;
    final salir = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(u?.nombreCompleto ?? 'Perfil'),
        content: Text('${u?.correo ?? ''}\nRol: ${u?.rol ?? '-'}'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cerrar')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Cerrar sesión')),
        ],
      ),
    );
    if (salir == true) await AuthService.instance.cerrarSesionYVolverALogin();
  }

  void _onTabSelected(int i) {
    switch (i) {
      case 0:
        setState(() => _selectedTab = 0);
        break;
      case 1: // Seguimiento: plantas con reinspección pendiente, por lote
        Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => const SeleccionarLoteScreen(modo: ModoSeleccionLote.seguimiento),
          ),
        );
        break;
      case 2: // Asistente (chatbot): pendiente de construir
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('El asistente fitosanitario estará disponible próximamente.')),
        );
        break;
      case 3: // Perfil: pendiente de construir
        _mostrarPerfil();
        break;
    }
  }

  Widget _chip(IconData icon, String label, Color bg, Color fg, {VoidCallback? onTap}) {
    return Expanded(
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: onTap,
        child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(20)),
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
      ),
    );
  }

  Widget _catalogoFitosanitarioCard(BuildContext context) {
    // Datos de ejemplo. Reemplazar por GET /enfermedades, GET /plagas,
    // GET /tratamientos cuando conectemos el servicio real.
    const totalEnfermedades = 7;
    const totalPlagas = 4;
    const totalTratamientos = 6;
    const total = totalEnfermedades + totalPlagas + totalTratamientos;

    void abrirCatalogo() => Navigator.push(
          context,
          MaterialPageRoute(builder: (_) => const CatalogoFitosanitarioScreen()),
        );

    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: abrirCatalogo,
        child: Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(color: AppColors.primary, borderRadius: BorderRadius.circular(16)),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text('BASE DE CONOCIMIENTOS',
                      style: TextStyle(color: Colors.white70, fontSize: 11, letterSpacing: 1)),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    decoration: BoxDecoration(
                      color: Colors.white.withOpacity(0.15),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: const Text('$total registros',
                        style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              const Text('Catálogo fitosanitario',
                  style: TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.w700)),
              const SizedBox(height: 8),
              const Text(
                'Enfermedades, plagas y tratamientos validados para el '
                'cultivo de guanábana en El Carmen.',
                style: TextStyle(color: Colors.white70, fontSize: 13),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  _miniStat(Icons.coronavirus_outlined, '$totalEnfermedades', 'Enfermedades'),
                  const SizedBox(width: 10),
                  _miniStat(Icons.bug_report_outlined, '$totalPlagas', 'Plagas'),
                  const SizedBox(width: 10),
                  _miniStat(Icons.science_outlined, '$totalTratamientos', 'Tratamientos'),
                ],
              ),
              const SizedBox(height: 16),
              OutlinedButton.icon(
                onPressed: abrirCatalogo,
                style: OutlinedButton.styleFrom(
                  foregroundColor: Colors.white,
                  side: const BorderSide(color: Colors.white54),
                ),
                icon: const Icon(Icons.menu_book_outlined, size: 18),
                label: const Text('Explorar'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _miniStat(IconData icon, String numero, String label) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 8),
        decoration: BoxDecoration(
          color: Colors.white.withOpacity(0.08),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Column(
          children: [
            Icon(icon, color: Colors.white, size: 16),
            const SizedBox(height: 2),
            Text(numero, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
            Text(label, style: const TextStyle(color: Colors.white60, fontSize: 9)),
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
    return Material(
      color: AppColors.primary,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              Icon(icon, color: Colors.white, size: 28),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(titulo,
                        style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 16)),
                    const SizedBox(height: 2),
                    Text(subtitulo, style: const TextStyle(color: Colors.white70, fontSize: 12)),
                  ],
                ),
              ),
              const Icon(Icons.chevron_right, color: Colors.white),
            ],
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
    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: AppColors.border),
          ),
          child: Row(
            children: [
              Icon(icon, color: AppColors.primary),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(titulo, style: const TextStyle(fontWeight: FontWeight.w700)),
                    Text(subtitulo, style: TextStyle(fontSize: 12, color: AppColors.textMuted)),
                  ],
                ),
              ),
              const Icon(Icons.chevron_right),
            ],
          ),
        ),
      ),
    );
  }

  Widget _infoBanner(String texto) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(color: AppColors.primarySoft, borderRadius: BorderRadius.circular(12)),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(Icons.info_outline, color: AppColors.primary, size: 18),
          const SizedBox(width: 10),
          Expanded(child: Text(texto, style: const TextStyle(fontSize: 12, color: AppColors.primary))),
        ],
      ),
    );
  }
}