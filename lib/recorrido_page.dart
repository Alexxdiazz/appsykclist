// lib/recorrido_page.dart
// Pantalla de recorrido en vivo (RF02, RF03, RF04, RF05, RF06):
//   1. "Comenzar"  → crea el recorrido en la base de datos (vía API) y empieza a leer el GPS
//   2. Mientras anda → dibuja la ruta en el mapa y cuenta tiempo, distancia y velocidad
//   3. "Finalizar" → guarda los puntos de GPS y cierra el recorrido (vía API)
import 'dart:async';

import 'dart:math' as math;

import 'package:flutter/foundation.dart' show TargetPlatform, defaultTargetPlatform, kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';
import 'package:sensors_plus/sensors_plus.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import 'alerta_caida_page.dart';
import 'api_service.dart';
import 'ciclista_page.dart' show AppColors;
import 'detector_caidas.dart';
import 'models.dart';
import 'notificaciones.dart';

/// Aviso para el usuario (GPS apagado, permiso denegado...).
class _Aviso implements Exception {
  final String mensaje;
  const _Aviso(this.mensaje);
}

/// Estado local de una alerta: se muestra y se resuelve SIN depender de la red.
/// Se sincroniza con el servidor cuando hay conexión (ver _sincronizarAlerta).
class _AlertaLocal {
  _AlertaLocal({this.lat, this.lng});

  final double? lat;
  final double? lng;
  String? id; // id en la base, cuando ya se creó allá
  String estado = 'pendiente';
  String? estadoEnServidor; // último estado que el servidor confirmó
  bool sincronizando = false;

  bool get pendienteDeEnvio => estadoEnServidor != estado;
}

enum _EstadoSensor { buscando, activo, sinSensor }

class RecorridoPage extends StatefulWidget {
  const RecorridoPage({super.key});

  @override
  State<RecorridoPage> createState() => _RecorridoPageState();
}

class _RecorridoPageState extends State<RecorridoPage> with WidgetsBindingObserver {
  static const LatLng _centroPorDefecto = LatLng(-34.9011, -56.1645);

  final MapController _mapController = MapController();
  final Distance _calculadora = const Distance();

  final List<LatLng> _puntos = [];
  final List<DateTime> _momentos = [];

  StreamSubscription<Position>? _suscripcion;
  StreamSubscription<AccelerometerEvent>? _acelerometro;
  Timer? _timer;
  Timer? _vigiaSensor;
  final DetectorCaidas _detector = DetectorCaidas();

  bool _mapaListo = false;
  bool _enCurso = false;
  bool _ocupado = false;
  bool _puntosEnviados = false;
  bool _alertaActiva = false;
  final List<_AlertaLocal> _alertas = [];
  Timer? _timerSync;

  // Diagnóstico del segundo plano: ¿el sensor siguió leyendo con la pantalla apagada?
  bool _enSegundoPlano = false;
  int _lecturasSegundoPlano = 0;
  DateTime? _inicioSegundoPlano;
  String? _diagnosticoSegundoPlano;
  _EstadoSensor _estadoSensor = _EstadoSensor.buscando;

  String? _recorridoId;
  DateTime? _inicio;
  int _segundos = 0;
  double _distanciaM = 0;
  LatLng? _actual;
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _ubicarme();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState estado) {
    if (!_enCurso) return;
    if (estado == AppLifecycleState.resumed) {
      if (_enSegundoPlano) {
        final segundos = DateTime.now().difference(_inicioSegundoPlano ?? DateTime.now()).inSeconds;
        setState(() {
          _enSegundoPlano = false;
          _diagnosticoSegundoPlano = _lecturasSegundoPlano > 0
              ? 'Segundo plano ($segundos s): el sensor siguió leyendo ($_lecturasSegundoPlano lecturas)'
              : 'Segundo plano ($segundos s): el sensor NO envió lecturas';
        });
      }
    } else if ((estado == AppLifecycleState.paused || estado == AppLifecycleState.hidden) && !_enSegundoPlano) {
      _enSegundoPlano = true;
      _inicioSegundoPlano = DateTime.now();
      _lecturasSegundoPlano = 0;
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _timerSync?.cancel();
    _suscripcion?.cancel();
    _acelerometro?.cancel();
    _vigiaSensor?.cancel();
    if (kIsWeb) WakelockPlus.disable().catchError((_) {});
    _timer?.cancel();
    _mapController.dispose();
    super.dispose();
  }

  // --------------------------------------------------------------------------
  // GPS
  // --------------------------------------------------------------------------
  Future<void> _verificarPermiso() async {
    final servicioActivo = await Geolocator.isLocationServiceEnabled();
    if (!servicioActivo) {
      throw const _Aviso('Activá la ubicación (GPS) del dispositivo.');
    }

    var permiso = await Geolocator.checkPermission();
    if (permiso == LocationPermission.denied) {
      permiso = await Geolocator.requestPermission();
    }
    if (permiso == LocationPermission.denied || permiso == LocationPermission.deniedForever) {
      throw const _Aviso('Necesitamos el permiso de ubicación para registrar el recorrido.');
    }
  }

  /// Muestra dónde estás apenas se abre la pantalla (si el permiso lo permite).
  Future<void> _ubicarme() async {
    try {
      await _verificarPermiso();
      final posicion = await Geolocator.getCurrentPosition();
      if (!mounted) return;
      final p = LatLng(posicion.latitude, posicion.longitude);
      setState(() => _actual = p);
      _moverMapa(p);
    } catch (_) {
      // Si falla, el botón "Comenzar" vuelve a pedir el permiso y muestra el motivo.
    }
  }

  void _moverMapa(LatLng p) {
    if (_mapaListo) _mapController.move(p, 16);
  }

  void _alNuevaPosicion(Position posicion) {
    if (!mounted) return;
    final p = LatLng(posicion.latitude, posicion.longitude);
    setState(() {
      if (_puntos.isNotEmpty) {
        _distanciaM += _calculadora.as(LengthUnit.Meter, _puntos.last, p);
      }
      _puntos.add(p);
      _momentos.add(DateTime.now());
      _actual = p;
    });
    _moverMapa(p);
  }

  // --------------------------------------------------------------------------
  // Comenzar / Finalizar
  // --------------------------------------------------------------------------
  String _tituloSegunHora() {
    final hora = DateTime.now().hour;
    if (hora < 12) return 'Recorrido de la mañana';
    if (hora < 19) return 'Recorrido de la tarde';
    return 'Recorrido de la noche';
  }

  Future<void> _comenzar() async {
    setState(() {
      _ocupado = true;
      _error = null;
    });

    try {
      await _verificarPermiso();

      // Android 13+: sin este permiso no se ve el aviso fijo de "grabando" ni las alertas de caída.
      final puedeNotificar = await NotificacionesService.instance.pedirPermiso();
      if (puedeNotificar == false && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Activá las notificaciones de Syklist en Ajustes para ver el aviso de grabación y las alertas de caída.'),
          ),
        );
      }

      final id = await ApiService.instance.iniciarRecorrido(_tituloSegunHora());
      if (!mounted) return;

      _recorridoId = id;
      _inicio = DateTime.now();
      _puntos.clear();
      _momentos.clear();
      _distanciaM = 0;
      _segundos = 0;
      _puntosEnviados = false;

      _suscripcion = Geolocator.getPositionStream(
        locationSettings: _ajustesUbicacion(), // en Android e iOS sigue en segundo plano
      ).listen(
        _alNuevaPosicion,
        onError: (_) {
          if (mounted) setState(() => _error = 'No se pudo leer el GPS.');
        },
      );

      _timer = Timer.periodic(const Duration(seconds: 1), (_) {
        final inicio = _inicio;
        if (!mounted || inicio == null) return;
        setState(() => _segundos = DateTime.now().difference(inicio).inSeconds);
      });

      _iniciarSensor();
      _timerSync?.cancel();
      _timerSync = Timer.periodic(const Duration(seconds: 10), (_) => _reintentarAlertas());
      // En el navegador, mantiene la pantalla encendida para que el GPS no se pause.
      if (kIsWeb) WakelockPlus.enable().catchError((_) {});

      setState(() {
        _enCurso = true;
        _ocupado = false;
      });
    } on SesionExpirada {
      _irALogin();
    } on ApiException catch (e) {
      _mostrarError(e.mensaje);
    } on _Aviso catch (e) {
      _mostrarError(e.mensaje);
    } catch (_) {
      _mostrarError('No se pudo iniciar el recorrido.');
    }
  }

  Future<void> _finalizar() async {
    final id = _recorridoId;
    if (id == null) return;

    setState(() {
      _ocupado = true;
      _error = null;
    });

    _suscripcion?.cancel();
    _suscripcion = null;
    _timer?.cancel();
    _timer = null;
    _acelerometro?.cancel();
    _acelerometro = null;
    _vigiaSensor?.cancel();
    _timerSync?.cancel();
    if (kIsWeb) WakelockPlus.disable().catchError((_) {});

    final inicio = _inicio;
    if (inicio != null) _segundos = DateTime.now().difference(inicio).inSeconds;

    try {
      if (!_puntosEnviados && _puntos.isNotEmpty) {
        final List<Map<String, dynamic>> lista = [
          for (var i = 0; i < _puntos.length; i++)
            {
              'lat': _puntos[i].latitude,
              'lng': _puntos[i].longitude,
              'registrado_en': _momentos[i].toUtc().toIso8601String(),
            },
        ];
        await ApiService.instance.enviarPuntos(id, lista);
        _puntosEnviados = true;
      }

      await ApiService.instance.finalizarRecorrido(
        id,
        distanciaM: _distanciaM,
        duracionS: _segundos,
      );
      // Último intento de guardar las alertas que hayan quedado sin enviar.
      await Future.wait(_alertas.where((a) => a.pendienteDeEnvio).map(_sincronizarAlerta));
      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Recorrido guardado')),
      );
      Navigator.of(context).pop(true); // la Home se actualiza al recibir "true"
    } on SesionExpirada {
      _irALogin();
    } on ApiException catch (e) {
      _mostrarError(e.mensaje); // se puede volver a tocar "Finalizar" para reintentar
    } catch (_) {
      _mostrarError('No se pudo guardar el recorrido.');
    }
  }

  // --------------------------------------------------------------------------
  // Detección de caídas (acelerómetro)
  // --------------------------------------------------------------------------
  void _iniciarSensor() {
    _detector.reiniciar();
    _acelerometro?.cancel();
    _vigiaSensor?.cancel();
    _estadoSensor = _EstadoSensor.buscando;

    try {
      _acelerometro = accelerometerEventStream(samplingPeriod: SensorInterval.gameInterval).listen(
        _alLeerAcelerometro,
        onError: (_) {
          if (mounted) setState(() => _estadoSensor = _EstadoSensor.sinSensor);
        },
      );
    } catch (_) {
      _estadoSensor = _EstadoSensor.sinSensor;
    }

    // Si en 4 segundos no llega ninguna lectura (por ejemplo, una computadora), se avisa.
    _vigiaSensor = Timer(const Duration(seconds: 4), () {
      if (mounted && _estadoSensor == _EstadoSensor.buscando) {
        setState(() => _estadoSensor = _EstadoSensor.sinSensor);
      }
    });
  }

  void _alLeerAcelerometro(AccelerometerEvent evento) {
    if (_estadoSensor != _EstadoSensor.activo && mounted) {
      setState(() => _estadoSensor = _EstadoSensor.activo);
    }
    if (_enSegundoPlano) _lecturasSegundoPlano++;
    if (_alertaActiva) return;

    // Aceleración total en g (1,0 = teléfono quieto, solo la gravedad).
    final g = math.sqrt(evento.x * evento.x + evento.y * evento.y + evento.z * evento.z) / 9.80665;
    if (_detector.procesar(g, DateTime.now())) _dispararAlerta();
  }

  /// Se llama cuando el sensor detecta una posible caída, o con el botón "Simular caída".
  ///
  /// El orden importa para que funcione con la pantalla bloqueada:
  ///  1) PRIMERO el aviso en la barra (sonido y vibración): no necesita red ni pantalla.
  ///  2) La cuenta regresiva corre acá, con un Timer; no depende de que la pantalla se dibuje
  ///     (con la app en segundo plano Flutter no dibuja nada hasta que se vuelve a abrir).
  ///  3) El guardado en la base va aparte y se reintenta si no hay conexión.
  Future<void> _dispararAlerta() async {
    if (_alertaActiva || !_enCurso || !mounted) return;
    _alertaActiva = true;

    final alerta = _AlertaLocal(lat: _actual?.latitude, lng: _actual?.longitude);
    _alertas.add(alerta);
    final limite = DateTime.now().add(const Duration(seconds: segundosEsperaAlerta));

    // 1) Aviso inmediato en la barra.
    NotificacionesService.instance.mostrarAlertaCaida(segundos: segundosEsperaAlerta);

    // 2) Se intenta guardar como "pendiente" ya mismo, sin esperar la respuesta.
    _sincronizarAlerta(alerta);

    // 3) Pantalla de confirmación + cuenta regresiva que no depende de la pantalla.
    final respuesta = Completer<ResultadoAlerta>();
    final ruta = MaterialPageRoute<ResultadoAlerta>(
      fullscreenDialog: true,
      builder: (_) => AlertaCaidaPage(limite: limite),
    );
    final temporizador = Timer(const Duration(seconds: segundosEsperaAlerta), () {
      if (!respuesta.isCompleted) respuesta.complete(ResultadoAlerta.sinRespuesta);
    });
    Navigator.of(context).push<ResultadoAlerta>(ruta).then((r) {
      if (!respuesta.isCompleted) respuesta.complete(r ?? ResultadoAlerta.estoyBien);
    });

    final resultado = await respuesta.future;
    temporizador.cancel();
    // Si se resolvió por tiempo y la pantalla todavía no se había dibujado, se la quita.
    if (ruta.isActive && mounted) Navigator.of(context).removeRoute(ruta);

    // 4) Ya se resolvió: se saca el aviso urgente. Si nadie respondió, queda constancia en la barra.
    await NotificacionesService.instance.cancelarAlertaCaida();
    if (resultado == ResultadoAlerta.sinRespuesta) {
      NotificacionesService.instance.mostrarAlertaRegistrada();
    }

    // 5) Se guarda cómo terminó (con reintentos si no hay red).
    final confirmada = resultado != ResultadoAlerta.estoyBien;
    alerta.estado = confirmada ? 'confirmada' : 'falsa_alarma';
    _sincronizarAlerta(alerta);

    _detector.reiniciar();
    _alertaActiva = false;
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            confirmada
                ? 'Alerta de caída registrada. Si necesitás ayuda, llamá a emergencias.'
                : 'Marcada como falsa alarma. ¡Qué bueno que estás bien!',
          ),
        ),
      );
    }
  }

  /// Envía la alerta al servidor: la crea si todavía no existe, o actualiza su estado.
  /// Nunca lanza errores: si no hay red o la sesión venció, queda en la cola y se reintenta.
  Future<void> _sincronizarAlerta(_AlertaLocal alerta) async {
    if (alerta.sincronizando) return;
    alerta.sincronizando = true;
    try {
      final estadoAEnviar = alerta.estado;
      if (alerta.id == null) {
        alerta.id = await ApiService.instance.registrarAlerta(
          lat: alerta.lat,
          lng: alerta.lng,
          recorridoId: _recorridoId,
          estado: estadoAEnviar,
        );
      } else {
        await ApiService.instance.actualizarAlerta(alerta.id!, estadoAEnviar);
      }
      if (alerta.id != null) alerta.estadoEnServidor = estadoAEnviar;
    } catch (_) {
      // Se reintenta en _reintentarAlertas.
    } finally {
      alerta.sincronizando = false;
    }
  }

  void _reintentarAlertas() {
    for (final alerta in _alertas.where((a) => a.pendienteDeEnvio)) {
      _sincronizarAlerta(alerta);
    }
  }

  // --------------------------------------------------------------------------
  // Segundo plano (RF07)
  // --------------------------------------------------------------------------
  /// Configuración del GPS según la plataforma:
  ///  - Android: servicio en primer plano con una notificación fija. Así el sistema no
  ///    detiene el registro cuando se minimiza la app o se bloquea la pantalla.
  ///  - iOS: permite actualizaciones en segundo plano y muestra el indicador azul del sistema.
  ///  - Navegador: no hay segundo plano posible; se usa la configuración común.
  LocationSettings _ajustesUbicacion() {
    if (kIsWeb) {
      return const LocationSettings(accuracy: LocationAccuracy.high, distanceFilter: 3);
    }
    switch (defaultTargetPlatform) {
      case TargetPlatform.android:
        return AndroidSettings(
          accuracy: LocationAccuracy.high,
          distanceFilter: 3,
          intervalDuration: const Duration(seconds: 2),
          foregroundNotificationConfig: const ForegroundNotificationConfig(
            notificationTitle: 'Syklist · Grabando recorrido',
            notificationText: 'Tocá para volver a la aplicación',
            enableWakeLock: true,
            setOngoing: true,
          ),
        );
      case TargetPlatform.iOS:
      case TargetPlatform.macOS:
        return AppleSettings(
          accuracy: LocationAccuracy.high,
          activityType: ActivityType.fitness,
          distanceFilter: 3,
          pauseLocationUpdatesAutomatically: false,
          showBackgroundLocationIndicator: true,
          allowBackgroundLocationUpdates: true,
        );
      default:
        return const LocationSettings(accuracy: LocationAccuracy.high, distanceFilter: 3);
    }
  }

  Widget _avisoSegundoPlano() {
    final nativo = !kIsWeb;
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Icon(
          nativo ? Icons.lock_clock : Icons.info_outline,
          size: 16,
          color: nativo ? AppColors.accent : AppColors.textOnDark,
        ),
        const SizedBox(width: 6),
        Flexible(
          child: Text(
            nativo
                ? 'Sigue registrando con la pantalla bloqueada'
                : 'En el navegador no se registra con la pantalla bloqueada: usá la app de Android o iOS',
            style: TextStyle(fontSize: 12, color: AppColors.textOnDark.withOpacity(0.85)),
          ),
        ),
      ],
    );
  }

  /// Resultado de la última vez que la app estuvo en segundo plano (sirve para probar).
  Widget _avisoDiagnostico() {
    final errorAviso = NotificacionesService.instance.ultimoError;
    final texto = errorAviso == null
        ? _diagnosticoSegundoPlano!
        : '$_diagnosticoSegundoPlano · Aviso en la barra: error ($errorAviso)';
    return Text(
      texto,
      textAlign: TextAlign.center,
      style: TextStyle(fontSize: 11, color: AppColors.textOnDark.withOpacity(0.7)),
    );
  }

  Widget _indicadorSensor() {
    final (icono, texto, color) = switch (_estadoSensor) {
      _EstadoSensor.activo => (Icons.shield_outlined, 'Detección de caídas activa', AppColors.accent),
      _EstadoSensor.buscando => (Icons.sensors, 'Buscando sensor de movimiento…', AppColors.textOnDark),
      _EstadoSensor.sinSensor => (
          Icons.sensors_off,
          'Sin sensor de movimiento: usá "Simular caída"',
          AppColors.textOnDark,
        ),
    };
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Icon(icono, size: 16, color: color),
        const SizedBox(width: 6),
        Flexible(
          child: Text(
            texto,
            style: TextStyle(fontSize: 12, color: AppColors.textOnDark.withOpacity(0.85)),
          ),
        ),
      ],
    );
  }

  void _mostrarError(String mensaje) {
    if (!mounted) return;
    setState(() {
      _error = mensaje;
      _ocupado = false;
    });
  }

  void _irALogin() {
    if (!mounted) return;
    Navigator.of(context).pushNamedAndRemoveUntil('/login', (r) => false);
  }

  // --------------------------------------------------------------------------
  // Pantalla
  // --------------------------------------------------------------------------
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: AppColors.primary,
        foregroundColor: AppColors.textOnDark,
        // Mientras graba no se muestra la flecha de volver, para no perder el recorrido sin querer.
        automaticallyImplyLeading: !_enCurso,
        title: const Text('Recorrido', style: TextStyle(fontWeight: FontWeight.bold)),
        actions: [
          if (_enCurso)
            PopupMenuButton<String>(
              icon: const Icon(Icons.warning_amber_rounded),
              tooltip: 'Simular caída (demo)',
              onSelected: (opcion) {
                if (opcion == 'ahora') {
                  _dispararAlerta();
                } else {
                  // Da tiempo a bloquear la pantalla para probar el aviso en segundo plano.
                  Timer(const Duration(seconds: 10), _dispararAlerta);
                }
              },
              itemBuilder: (_) => const [
                PopupMenuItem<String>(value: 'ahora', child: Text('Simular caída ahora')),
                PopupMenuItem<String>(value: 'en10', child: Text('Simular caída en 10 s (bloqueá la pantalla)')),
              ],
            ),
        ],
      ),
      body: Column(
        children: [
          Expanded(child: _buildMapa()),
          _buildPanel(),
        ],
      ),
    );
  }

  Widget _buildMapa() {
    return FlutterMap(
      mapController: _mapController,
      options: MapOptions(
        initialCenter: _actual ?? _centroPorDefecto,
        initialZoom: 15,
        onMapReady: () {
          _mapaListo = true;
          final p = _actual;
          if (p != null) _mapController.move(p, 16);
        },
      ),
      children: [
        TileLayer(
          urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
          userAgentPackageName: 'com.example.ciclista_app',
        ),
        if (_puntos.length > 1)
          PolylineLayer(
            polylines: [
              Polyline(
                points: List<LatLng>.of(_puntos),
                color: AppColors.secondary,
                strokeWidth: 5,
              ),
            ],
          ),
        if (_actual != null)
          MarkerLayer(
            markers: [
              Marker(
                point: _actual!,
                width: 24,
                height: 24,
                child: Container(
                  decoration: BoxDecoration(
                    color: AppColors.accent,
                    shape: BoxShape.circle,
                    border: Border.all(color: Colors.white, width: 3),
                  ),
                ),
              ),
            ],
          ),
      ],
    );
  }

  Widget _buildPanel() {
    final km = _distanciaM / 1000;
    final velocidadMedia = _segundos > 0 ? km / (_segundos / 3600) : 0.0;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(20, 18, 20, 20),
      decoration: const BoxDecoration(
        color: AppColors.primary,
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Expanded(child: _stat(formatearDuracion(_segundos), 'Tiempo')),
                Expanded(child: _stat('${km.toStringAsFixed(2)} km', 'Distancia')),
                Expanded(child: _stat('${velocidadMedia.toStringAsFixed(1)} km/h', 'Vel. media')),
              ],
            ),
            if (_enCurso) ...[
              const SizedBox(height: 12),
              _indicadorSensor(),
              const SizedBox(height: 6),
              _avisoSegundoPlano(),
              if (_diagnosticoSegundoPlano != null) ...[
                const SizedBox(height: 6),
                _avisoDiagnostico(),
              ],
            ],
            if (_error != null) ...[
              const SizedBox(height: 12),
              Text(
                _error!,
                textAlign: TextAlign.center,
                style: const TextStyle(color: AppColors.accent, fontSize: 13),
              ),
            ],
            const SizedBox(height: 16),
            SizedBox(
              width: double.infinity,
              child: _enCurso ? _botonFinalizar() : _botonComenzar(),
            ),
          ],
        ),
      ),
    );
  }

  Widget _stat(String valor, String etiqueta) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text(
            valor,
            style: const TextStyle(color: AppColors.textOnDark, fontSize: 20, fontWeight: FontWeight.bold),
          ),
        ),
        const SizedBox(height: 2),
        Text(
          etiqueta,
          style: TextStyle(color: AppColors.textOnDark.withOpacity(0.7), fontSize: 12),
        ),
      ],
    );
  }

  Widget _botonComenzar() {
    return ElevatedButton.icon(
      onPressed: _ocupado ? null : _comenzar,
      style: ElevatedButton.styleFrom(
        backgroundColor: AppColors.accent,
        foregroundColor: AppColors.primary,
        padding: const EdgeInsets.symmetric(vertical: 16),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        elevation: 0,
      ),
      icon: _ocupado
          ? const SizedBox(
              width: 18,
              height: 18,
              child: CircularProgressIndicator(strokeWidth: 2, color: AppColors.primary),
            )
          : const Icon(Icons.play_arrow),
      label: Text(
        _ocupado ? 'Iniciando...' : 'Comenzar recorrido',
        style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
      ),
    );
  }

  Widget _botonFinalizar() {
    return ElevatedButton.icon(
      onPressed: _ocupado ? null : _finalizar,
      style: ElevatedButton.styleFrom(
        backgroundColor: AppColors.error,
        foregroundColor: Colors.white,
        padding: const EdgeInsets.symmetric(vertical: 16),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        elevation: 0,
      ),
      icon: _ocupado
          ? const SizedBox(
              width: 18,
              height: 18,
              child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
            )
          : const Icon(Icons.stop),
      label: Text(
        _ocupado ? 'Guardando...' : 'Finalizar y guardar',
        style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
      ),
    );
  }
}