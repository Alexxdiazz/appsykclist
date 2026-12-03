-Syklist-
Es una aplicación de seguridad y monitoreo para ciclistas, donde podes registrar tus recorridos con GPS, seguír tu actividad y andar con una capa extra de seguridad: la app detecta posibles caídas y genera una alerta.

Syklist es una aplicación móvil que acompaña al ciclista durante sus trayectos con tres ejes: monitoreo, localización y seguridad.
Un ciclista comparte la calle con autos y, si se cae yendo solo, puede pasar un buen rato sin que nadie se entere. Además, muchas personas no tienen un registro simple de lo que recorrieron. Syklist resuelve ambas cosas, guarda cada recorrido (ruta, distancia, tiempo y velocidad) y vigila el acelerómetro del teléfono para detectar un posible golpe seguido de quietud, pidiendo confirmación antes de registrar la alerta.


Funcionalidades
Recorridos y mapa
Registro de recorridos con GPS: iniciar y finalizar una actividad, con la ruta dibujada en el mapa en tiempo real.
Métricas en vivo: tiempo, distancia y velocidad media.
Planificación de rutas: calcula la ruta hacia un destino y muestra tu ubicación actual.
Funcionamiento en segundo plano (Android): el registro continúa con la app minimizada o la pantalla bloqueada, con una notificación fija de "Grabando recorrido".
Historial de recorridos y resumen semanal (kilómetros, tiempo y cantidad de recorridos).

<img width="746" height="1600" alt="6fe8db58-523b-4b7d-b458-326e3b4785f0" src="https://github.com/user-attachments/assets/f771c1df-5170-4a75-b73a-789e82309b17" />   <img width="745" height="1600" alt="e246dcc0-eb61-4390-9422-8132f5f688d9" src="https://github.com/user-attachments/assets/401f7b18-f7a1-4577-97ac-6b5021b12ebf" />








 
--Seguridad: detección de caídas-

Lectura del acelerómetro durante el recorrido para detectar un golpe fuerte seguido de quietud.
Pantalla de confirmación "¿Te caíste?" con cuenta regresiva de 30 segundos: Estoy bien / Necesito ayuda.
Notificación urgente con sonido y vibración, visible con la pantalla bloqueada (Android).
Si nadie responde, la alerta se confirma automáticamente y queda registrada con fecha, hora y ubicación.
Historial de alertas con su estado: pendiente, confirmada o falsa_alarma.
Las alertas se guardan aunque no haya conexión: quedan en cola y se reenvían cuando vuelve la red.
Botón de simulación de caída para demostracion.

<img width="745" height="1600" alt="0901e068-62e7-4a47-be78-61c5d3372c83" src="https://github.com/user-attachments/assets/8973dd02-72f9-4c4a-ab8d-cca5764a902c" />


💎 Plan Gratis vs. Premium
Registro de recorridos con GPS
Mapa y ruta en vivo
Historial de recorridos --(Ultimos 5)-----(Ilimitado)
Estadísticas avanzadas ------(No)---------(si)
Publicidad ----- (Con anuncios) ----- (Sin anuncios)

Las estadísticas avanzadas incluyen distancia y tiempo totales, velocidad media, promedio por recorrido, recorrido más largo y un gráfico de kilómetros por semana. Los límites se aplican en el servidor, no solo en la pantalla. El pago es simulado (no se realiza ningún cobro).

👤 Cuenta y privacidad
Registro e inicio de sesión con email y contraseña.
Términos de uso y Política de privacidad con casilla de aceptación obligatoria al registrarse; el servidor guarda qué versión se aceptó y cuándo.
Pantalla de Perfil con plan, alertas, textos legales y cierre de sesión.

Tecnologias

App Flutter(Android · Web)------ HTTPS + token --------API en Vercel(Node.js)------clave de servicio----Supabase-PostgreSQL
OpenStreetMap--------Tiles
OSRM-----------------Rutas

Modelo de datos
Tabla	Campos principales
perfiles	id, nombre, plan, creado_en, token_FCM
recorridos	id, usuario_id, titulo, estado, iniciado_en, finalizado_en, distancia_m, duracion_s
puntos_ruta	id, recorrido_id, lat, lng, registrado_en
alertas_caida	id, usuario_id, recorrido_id, lat, lng, estado, detectada_en
Endpoints de la API
Método	Ruta	Descripción
POST	/api/auth/register · /api/auth/login	Crear cuenta e iniciar sesión
GET	/api/perfil	Datos y plan del usuario
GET	/api/resumen	Resumen semanal
GET · POST	/api/recorridos	Listar / iniciar un recorrido
PATCH	/api/recorridos/{id}	Finalizar un recorrido
POST	/api/puntos	Guardar los puntos de GPS
GET · POST · PATCH	/api/alertas	Listar, crear y actualizar alertas de caída
GET	/api/estadisticas	Estadísticas avanzadas (solo Premium)
POST	/api/suscripcion	Activar o cancelar el plan Premium (simulado)
GET	/api/health	Comprobación del despliegue

Instalación y ejecución
Requisitos
Flutter (canal estable)
Para compilar en Android: Android Studio (SDK) y Java 17
Una API publicada (ver más abajo)
App
bash
git clone https://github.com/Alexxdiazz/appsykclist.git
cd appsykclist
flutter pub get
En lib/api_service.dart, definí la dirección de tu API:
dart
const String apiBaseUrl = 'https://TU-API.vercel.app';
Ejecutá:
bash
flutter run -d chrome        # navegador
flutter run                  # celular conectado por USB
flutter build apk --release  # instalador de Android

API (Vercel + Supabase)
Creá un proyecto en Supabase con las tablas del modelo de datos.
Subí la carpeta de la API a un repositorio y publicala en Vercel (en Root Directory, elegí la carpeta que contiene api/, lib/ y package.json).
Cargá estas variables de entorno en Vercel:
Variable	Valor
SUPABASE_URL	URL del proyecto de Supabase
SUPABASE_ANON_KEY	Clave pública (publishable)
SUPABASE_SERVICE_ROLE_KEY	Clave secreta (nunca en la app ni en el repositorio)
Comprobá que responda: https://TU-API.vercel.app/api/health debe devolver ok: true.
Permisos de Android

Ubicación, servicio en primer plano, notificaciones, vibración e internet. La app los solicita al grabar un recorrido.
