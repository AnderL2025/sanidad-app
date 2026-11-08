import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:sanidad_uleam/models/estado_sanidad.dart';
import 'package:sanidad_uleam/models/usuario_sesion.dart';
import 'package:sanidad_uleam/utils/fecha.dart';
import 'package:sanidad_uleam/utils/planta.dart';
import 'package:sanidad_uleam/utils/validaciones.dart';

void main() {
  group('leerDecimal y validarCantidad', () {
    test('acepta coma o punto decimal', () {
      expect(leerDecimal('2,5'), 2.5);
      expect(leerDecimal(' 0.2 '), 0.2);
      expect(validarCantidad('2,5'), isNull);
    });

    test('rechaza vacío, texto, cero, negativos y demasiados decimales', () {
      expect(validarCantidad(''), 'Obligatorio');
      expect(validarCantidad('abc'), 'Escribe un número');
      expect(validarCantidad('0'), 'Debe ser mayor que 0');
      expect(validarCantidad('-1'), 'Debe ser mayor que 0');
      expect(validarCantidad('1,234'), 'Máximo 2 decimales');
      expect(validarCantidad('1,234', decimales: 3), isNull);
      expect(validarCantidad('100000000'), 'Es demasiado grande');
    });
  });

  group('validarClaveNueva (mismas reglas que el login)', () {
    test('exige largo, número, mayúscula y carácter especial', () {
      expect(validarClaveNueva('Ab1!'), 'Mínimo 8 caracteres');
      expect(validarClaveNueva('Abcdefg!'), 'Debe tener al menos un número');
      expect(validarClaveNueva('abcdefg1!'), 'Debe tener al menos una mayúscula');
      expect(validarClaveNueva('Abcdefg12'), 'Debe tener al menos un carácter especial');
      expect(validarClaveNueva('Abcdefg1!'), isNull);
    });
  });

  test('ningún setState devuelve un Future: en modo debug Flutter lo rechaza y la pantalla no se actualiza', () {
    final malos = <String>[];
    for (final f in Directory('lib').listSync(recursive: true).whereType<File>().where((f) => f.path.endsWith('.dart'))) {
      if (RegExp(r'setState\(\(\) => \w*[fF]uture\w* = ').hasMatch(f.readAsStringSync())) malos.add(f.path);
    }
    expect(malos, isEmpty);
  });

  group('nombre de la planta', () {
    test('largo para el detalle y corto para listas, sin ceros', () {
      expect(etiquetaPlanta('T001-L1-F03C04'), 'Fila 3 · Columna 4');
      expect(etiquetaPlantaCorta('T001-L1-F03C04'), 'F3 · C4');
      expect(etiquetaPlantaCorta('F12C10'), 'F12 · C10');
      expect(etiquetaPlanta('t001-l1-f03c04'), 'Fila 3 · Columna 4');
    });

    test('un código con otro formato se muestra tal cual', () {
      expect(etiquetaPlanta('P001'), 'P001');
      expect(etiquetaPlantaCorta('F03-C04'), 'F03-C04');
      expect(etiquetaPlanta(null), '—');
      expect(etiquetaPlantaCorta(''), '—');
    });
  });

  group('estado de la planta', () {
    test('sigue la regla del plan', () {
      expect(estadoDesdeAfectaciones(const []), EstadoSanidad.sana);
      expect(estadoDesdeAfectaciones(const ['ABIERTA']), EstadoSanidad.porTratar);
      expect(estadoDesdeAfectaciones(const ['EN_SEGUIMIENTO', 'ABIERTA', 'RESUELTA']), EstadoSanidad.porTratar);
      expect(estadoDesdeAfectaciones(const ['EN_SEGUIMIENTO', 'RESUELTA']), EstadoSanidad.enSeguimiento);
      expect(estadoDesdeAfectaciones(const ['RESUELTA', 'RESUELTA']), EstadoSanidad.resuelta);
    });

    test('los conteos del servidor dan lo mismo', () {
      expect(estadoSanidad(abiertas: 0, enSeguimiento: 0, total: 0), EstadoSanidad.sana);
      expect(estadoSanidad(abiertas: 0, enSeguimiento: 0, total: 2), EstadoSanidad.resuelta);
    });
  });

  test('el perfil muestra rol legible e iniciales', () {
    final u = UsuarioSesion.fromJson({'id': 1, 'nombres': 'Ana María', 'apellidos': 'Pérez Gómez', 'rol': 'DOCENTE'});
    expect(u.rolLegible, 'Docente');
    expect(u.iniciales, 'AP');
  });

  group('fechas en hora de Ecuador', () {
    test('un registro de la noche no salta al día siguiente', () {
      expect(fechaEcuador('2026-10-15T03:00:00.000Z'), '2026-10-14');
      expect(fechaEcuador('2026-10-15T05:00:00.000Z'), '2026-10-15');
      expect(fechaEcuador('2026-10-14'), '2026-10-14');
    });

    test('un día pasado se envía a mediodía de Ecuador', () {
      expect(instanteParaServidor(DateTime(2026, 1, 10)), '2026-01-10T17:00:00.000Z');
    });

    test('formatoNumero usa coma y quita ceros', () {
      expect(formatoNumero(2.5), '2,5');
      expect(formatoNumero(3), '3');
      expect(formatoNumero(100), '100');
      expect(formatoNumero(0.125), '0,125');
    });
  });
}
