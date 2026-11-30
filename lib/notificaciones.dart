// lib/notificaciones.dart
// Notificaciones del sistema (solo Android):
//   1) Permiso para notificar. En Android 13+ SIN este permiso el aviso fijo de "grabando
//      recorrido" no aparece en la barra, aunque la app siga registrando.
//   2) Alerta urgente de caída: aparece aunque la pantalla esté bloqueada, con sonido y
//      vibración, y se queda hasta que la persona responde.
//
// Está escrito para flutter_local_notifications 19.x:
//   flutter pub add flutter_local_notifications:^19.5.0
// (desde la 20 los métodos pasaron a usar parámetros con nombre).
//
// En el navegador y en iOS no hace nada: la app usa solo la pantalla de alerta.
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show TargetPlatform, defaultTargetPlatform, kIsWeb;
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

class NotificacionesService {
  NotificacionesService._();
  static final NotificacionesService instance = NotificacionesService._();

  static const int _idAlertaUrgente = 4001;
  static const int _idAlertaRegistrada = 4002;

  final FlutterLocalNotificationsPlugin _plugin = FlutterLocalNotificationsPlugin();
  bool _inicializado = false;

  /// Último error al mostrar una notificación (null si todo salió bien). Sirve para diagnosticar.
  String? ultimoError;

  bool get _soportado => !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  Future<void> _iniciar() async {
    if (!_soportado || _inicializado) return;
    const ajustes = InitializationSettings(
      android: AndroidInitializationSettings('@mipmap/ic_launcher'),
    );
    await _plugin.initialize(ajustes);
    _inicializado = true;
  }

  /// Pide el permiso de notificaciones (Android 13+; en versiones anteriores ya está dado).
  /// Devuelve true/false si se pudo saber, o null si en este dispositivo no aplica.
  Future<bool?> pedirPermiso() async {
    if (!_soportado) return null;
    try {
      await _iniciar();
      final android = _plugin
          .resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
      final concedido = await android?.requestNotificationsPermission();
      return concedido ?? true;
    } catch (_) {
      return null;
    }
  }

  /// Aviso urgente "¿Te caíste?": máxima prioridad, sonido de alarma y vibración.
  Future<void> mostrarAlertaCaida({required int segundos}) async {
    if (!_soportado) return;
    try {
      await _iniciar();
      final detalles = AndroidNotificationDetails(
        'alertas_caida_v1', // si cambiás la configuración del canal, cambiá también este id
        'Alertas de caída',
        channelDescription: 'Avisos urgentes cuando se detecta una posible caída',
        importance: Importance.max,
        priority: Priority.max,
        category: AndroidNotificationCategory.alarm,
        fullScreenIntent: true,
        ongoing: true,
        autoCancel: false,
        playSound: true,
        enableVibration: true,
        vibrationPattern: Int64List.fromList([0, 700, 300, 700, 300, 700, 300, 700]),
        audioAttributesUsage: AudioAttributesUsage.alarm,
        additionalFlags: Int32List.fromList(<int>[4]), // 4 = FLAG_INSISTENT: el sonido se repite hasta que se cancela
        visibility: NotificationVisibility.public,
        ticker: '¿Te caíste?',
      );
      await _plugin.show(
        _idAlertaUrgente,
        '¿Te caíste?',
        'Detectamos un golpe fuerte. Abrí Syklist y respondé en $segundos segundos.',
        NotificationDetails(android: detalles),
      );
      ultimoError = null;
    } catch (e) {
      // Si la notificación falla, igual queda la pantalla de alerta dentro de la app.
      ultimoError = '$e';
    }
  }

  /// Se llama cuando nadie respondió a tiempo: deja constancia en la barra.
  Future<void> mostrarAlertaRegistrada() async {
    if (!_soportado) return;
    try {
      await _iniciar();
      const detalles = AndroidNotificationDetails(
        'alertas_caida_resultado_v1',
        'Alertas registradas',
        channelDescription: 'Aviso de que se registró una alerta de caída',
        importance: Importance.high,
        priority: Priority.high,
        visibility: NotificationVisibility.public,
      );
      await _plugin.show(
        _idAlertaRegistrada,
        'Alerta de caída registrada',
        'No respondiste a tiempo. Si estás bien, ignorá este aviso; si no, pedí ayuda.',
        const NotificationDetails(android: detalles),
      );
    } catch (_) {}
  }

  /// Saca de la barra el aviso urgente (la persona ya respondió).
  Future<void> cancelarAlertaCaida() async {
    if (!_soportado) return;
    try {
      await _plugin.cancel(_idAlertaUrgente);
    } catch (_) {}
  }
}