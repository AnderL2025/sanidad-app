import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sanidad_uleam/main.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// A11Y-02 (prueba F9 en teléfono, 06/12): MaterialApp no declaraba idioma y TalkBack alternaba entre voz española e
/// inglesa. La app debe declararse en español, con los textos de Material (botones, calendario) en español.
void main() {
  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    SharedPreferences.setMockInitialValues({});
  });

  testWidgets('A11Y-02: la app se declara en español y Material habla español', (t) async {
    await t.pumpWidget(const SanidadApp());
    await t.pumpAndSettle();
    final contexto = t.element(find.byType(Scaffold).first);
    expect(Localizations.localeOf(contexto).languageCode, 'es');
    expect(MaterialLocalizations.of(contexto).okButtonLabel.toLowerCase(), 'aceptar');
    expect(MaterialLocalizations.of(contexto).cancelButtonLabel.toLowerCase(), 'cancelar');
  });
}
