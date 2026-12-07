# Sanidad — app móvil del módulo fitosanitario (guanábana, ULEAM El Carmen)

App Flutter del módulo de **Sanidad**. El estudiante o el docente recibe sus «Labores fitosanitarias» del ERP
(inspecciones, tratamientos y reinspecciones), registra en cada planta lo que encuentra (enfermedad o plaga, severidad,
fotos), el tratamiento aplicado con su insumo y dosis, y el resultado de la reinspección; consulta el historial y el
catálogo, y le pregunta a **Anona**, la asistente del cultivo. Funciona sin conexión: guarda localmente y sincroniza
después. Su servidor es el backend de Sanidad (repositorio `sanidad-backend`).

## Requisitos

- Flutter 3.x estable (probado con 3.50; Dart 3.12) con el SDK de Android (`flutter doctor` sin errores).
- Los tres servidores corriendo y alcanzables desde el teléfono:

| Servidor | Puerto | Para qué |
|---|---|---|
| `backend-login` | 3001 | inicio de sesión |
| ERP de agronomía | 3006 (`/agronomia`) | labores, lotes, plantas, insumos y fotos de evidencia |
| Backend de Sanidad | **3010** (`/api/v1`) | bitácora fitosanitaria, catálogo y Anona |

Para levantar el backend de Sanidad (Node, Yarn, PostgreSQL, `.env`), ver su README.

## Ejecutar en desarrollo

```bash
flutter pub get
flutter run -d <id> --dart-define=API_HOST=<IP de la PC>
```

Con el teléfono por USB se puede usar `localhost` reenviando los puertos:

```bash
adb reverse tcp:3001 tcp:3001
adb reverse tcp:3006 tcp:3006
adb reverse tcp:3010 tcp:3010
flutter run -d <id> --dart-define=API_HOST=localhost
```

## Compilar el APK

```bash
flutter build apk --release --dart-define=API_HOST=<IP del servidor> --dart-define=LOTES_DE_SANIDAD=false
```

`API_HOST` es solo la IP o el nombre del servidor (sin `http://` ni puerto); la app arma las direcciones con los puertos
de la tabla. Si los servidores están detrás de un dominio con https o en puertos distintos, se dan completas:

```bash
flutter build apk --release --dart-define=SANIDAD_URL=https://.../api/v1 \
  --dart-define=LOGIN_URL=https://... --dart-define=ERP_URL=https://.../agronomia --dart-define=LOTES_DE_SANIDAD=false
```

El APK queda en `build/app/outputs/flutter-apk/app-release.apk`. Hoy se firma con la clave de depuración: sirve para
instalarlo a mano, no para una tienda.

## Pruebas

```bash
flutter analyze
flutter test
```
