# Nekora Social para Android

Segunda etapa de la adaptación de Suy a Nekora. El código original de Fluxer se conserva en la rama canary como referencia (AGPLv3); **este cliente se compila aparte** para que no incluya ni inicialice los SDK, servidores, gateway, telemetría, pagos, credenciales o marca de Fluxer.

## Funciones de esta etapa

- Inicio de sesión con el usuario de Nekora y cookie de sesión guardada de forma segura.
- Lista nativa de chats, grupos, contadores de no leídos, búsqueda y actualización.
- Mensajes y respuestas, emojis, archivos propios de hasta 300 MB (imágenes de hasta 5 MB).
- Menú del bot por categorías y botones; envía comandos al servidor Nekora existente.
- Imágenes, GIFs de reacción, acceso autenticado a archivos recibidos.
- Social nativo con publicaciones, comentarios, likes e historias; perfil editable, decoraciones, amigos, creación y unión a grupos.
- Botones de reacciones, edición y eliminación de mensajes, fijar y guardar stickers; creador de stickers de imagen y vídeo con audio; grabación de notas de voz.
- Notificaciones Android opcionales mientras la app está abierta; no se muestran textos privados en las notificaciones.
- Estudio de bots nativo: creación, configuración, categorías, instalación en grupos y renovación de token. Clips y opciones avanzadas todavía disponibles mediante la interfaz web autenticada de Nekora.
- Tema claro/oscuro, interfaz Material y color rosa de Nekora.

No se conecta a APIs de Fluxer. Las pantallas nativas consultan únicamente el servidor Nekora que escriba el usuario. La URL debe usar HTTPS (es posible preconfigurarla al compilar). No hay claves privadas dentro del cliente.

## Pendiente

La UI completa de Fluxer no es directamente compatible con el backend de Nekora: sus modelos de datos, gateway y voz son distintos. La migración de las opciones avanzadas de administración, llamadas de voz/vídeo y push en segundo plano está pendiente. No se muestran acciones ficticias de llamada ni se incluyen sus SDK originales. Los contadores en la app se actualizan cada 2–3 segundos; esto no equivale a push si la app está cerrada.

## Compilar un APK de prueba

En el repositorio, usa la rama de integración y abre **Actions → Nekora Android preview → Run workflow** si el workflow está disponible. Descarga el artefacto `nekora-android-preview`.

También se puede compilar con Flutter 3.35+ / Dart 3.9+, Android SDK, Java 17 y Python 3:

```sh
cd nekora_mobile
bash tool/build_android.sh
```

APK de prueba: `build/app/outputs/flutter-apk/app-debug.apk`. Es un paquete distinto (`app.nekora.nekora_mobile`) y no sustituye Fluxer ni una APK Nekora anterior. Para una publicación real hace falta firma de producción propia y pruebas en Android. No se deben subir claves de firma o el servidor privado a este repositorio.

## Servidor

Utiliza el servidor Nekora Social existente, con el parche de chats y bot: /api/health, /api/login, /api/me, /api/state, /api/chat/list, /api/messages y /api/uploads. El cliente no incorpora el servidor ni su API key. Puedes introducir la URL HTTPS al arrancar o preconfigurarla con `NEKORA_URL=https://tu-servidor bash tool/build_android.sh`.

## Licencia

Este directorio usa AGPL-3.0-or-later, como el código original de referencia. Véase LICENSE en la raíz del repositorio. Se conservan sus créditos y avisos en el código original. Nekora no es una distribución oficial de Fluxer.
