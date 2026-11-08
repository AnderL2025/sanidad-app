import 'package:flutter/foundation.dart';

/// Aviso de "algo cambió en los datos" (se registró una afectación, se creó/editó/eliminó
/// una ficha del catálogo…). Las pantallas que muestran contadores o listas lo escuchan y
/// se actualizan al instante, sin tener que salir y volver a entrar.
final ValueNotifier<int> cambiosDeDatos = ValueNotifier<int>(0);

void avisarCambioDeDatos() => cambiosDeDatos.value++;

/// Fecha de los datos guardados que se están mostrando porque no hubo respuesta del servidor.
/// Null cuando lo que se ve viene del servidor.
final ValueNotifier<DateTime?> datosLocalesDesde = ValueNotifier<DateTime?>(null);

/// true cuando el backend de Sanidad no respondió la última vez: las lecturas van directo a lo
/// guardado y los registros a la cola, sin esperar. Vuelve a false con la primera respuesta.
final ValueNotifier<bool> sanidadSinConexion = ValueNotifier<bool>(false);
