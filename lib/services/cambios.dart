import 'package:flutter/foundation.dart';

/// Aviso de "algo cambió en los datos" (se registró una afectación, se creó/editó/eliminó
/// una ficha del catálogo…). Las pantallas que muestran contadores o listas lo escuchan y
/// se actualizan al instante, sin tener que salir y volver a entrar.
final ValueNotifier<int> cambiosDeDatos = ValueNotifier<int>(0);

void avisarCambioDeDatos() => cambiosDeDatos.value++;
