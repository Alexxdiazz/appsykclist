// lib/perfil_page.dart
// Perfil del usuario (versión simple): nombre, plan, alertas, textos legales y cerrar sesión.
import 'package:flutter/material.dart';

import 'alertas_page.dart';
import 'api_service.dart';
import 'ciclista_page.dart' show AppColors;
import 'legal_content.dart';
import 'legal_page.dart';
import 'models.dart';
import 'paywall_page.dart';

class PerfilPage extends StatefulWidget {
  const PerfilPage({super.key});

  @override
  State<PerfilPage> createState() => _PerfilPageState();
}

class _PerfilPageState extends State<PerfilPage> {
  Perfil? _perfil;
  String? _error;

  @override
  void initState() {
    super.initState();
    _cargar();
  }

  Future<void> _cargar() async {
    try {
      final perfil = await ApiService.instance.obtenerPerfil();
      if (!mounted) return;
      setState(() {
        _perfil = perfil;
        _error = null;
      });
    } on SesionExpirada {
      _irALogin();
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.mensaje);
    }
  }

  void _irALogin() {
    if (!mounted) return;
    Navigator.of(context).pushNamedAndRemoveUntil('/login', (r) => false);
  }

  Future<void> _verPlan() async {
    final cambio = await Navigator.of(context).push<bool>(
      MaterialPageRoute(builder: (_) => const PaywallPage()),
    );
    if (cambio == true && mounted) _cargar();
  }

  void _abrirLegal(String titulo, List<SeccionLegal> secciones) {
    Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => LegalPage(titulo: titulo, secciones: secciones)),
    );
  }

  Future<void> _cerrarSesion() async {
    await ApiService.instance.cerrarSesion();
    _irALogin();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: AppColors.primary,
        foregroundColor: AppColors.textOnDark,
        title: const Text('Perfil', style: TextStyle(fontWeight: FontWeight.bold)),
      ),
      body: SafeArea(child: _cuerpo()),
    );
  }

  Widget _cuerpo() {
    final perfil = _perfil;
    if (perfil == null) {
      if (_error == null) {
        return const Center(child: CircularProgressIndicator(color: AppColors.primary));
      }
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.cloud_off, size: 48, color: AppColors.primary),
              const SizedBox(height: 12),
              Text(_error!, textAlign: TextAlign.center, style: const TextStyle(color: AppColors.textOnLight)),
              const SizedBox(height: 16),
              ElevatedButton(
                onPressed: () {
                  setState(() => _error = null);
                  _cargar();
                },
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.primary,
                  foregroundColor: AppColors.textOnDark,
                ),
                child: const Text('Reintentar'),
              ),
            ],
          ),
        ),
      );
    }

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
      children: [
        _cabecera(perfil),
        _titulo('MI CUENTA'),
        _fila(Icons.workspace_premium_outlined, 'Mi plan', perfil.esPremium ? 'Premium' : 'Gratis', _verPlan),
        _fila(
          Icons.warning_amber_rounded,
          'Mis alertas',
          'Alertas de caída detectadas',
          () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const AlertasPage())),
        ),
        _titulo('INFORMACIÓN LEGAL'),
        _fila(Icons.description_outlined, 'Términos de uso', '', () => _abrirLegal('Términos de uso', terminosDeUso)),
        _fila(
          Icons.privacy_tip_outlined,
          'Política de privacidad',
          '',
          () => _abrirLegal('Política de privacidad', politicaDePrivacidad),
        ),
        const SizedBox(height: 24),
        OutlinedButton.icon(
          onPressed: _cerrarSesion,
          style: OutlinedButton.styleFrom(
            foregroundColor: AppColors.primary,
            side: const BorderSide(color: AppColors.primary, width: 2),
            padding: const EdgeInsets.symmetric(vertical: 14),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          ),
          icon: const Icon(Icons.logout),
          label: const Text('Cerrar sesión', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
        ),
        const SizedBox(height: 16),
        Text(
          'Syklist · textos legales versión $versionTerminos',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 12, color: AppColors.textOnLight.withOpacity(0.5)),
        ),
      ],
    );
  }

  Widget _cabecera(Perfil perfil) {
    final inicial = perfil.nombre.isNotEmpty ? perfil.nombre[0].toUpperCase() : '?';
    final premium = perfil.esPremium;
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(color: AppColors.primary, borderRadius: BorderRadius.circular(16)),
      child: Row(
        children: [
          CircleAvatar(
            radius: 30,
            backgroundColor: AppColors.accent,
            child: Text(
              inicial,
              style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w800, color: AppColors.primary),
            ),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  perfil.nombre,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold, color: AppColors.textOnDark),
                ),
                const SizedBox(height: 8),
                InkWell(
                  onTap: _verPlan,
                  borderRadius: BorderRadius.circular(20),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    decoration: BoxDecoration(
                      color: premium ? AppColors.accent : Colors.white.withOpacity(0.15),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.workspace_premium,
                          size: 14,
                          color: premium ? AppColors.primary : AppColors.accent,
                        ),
                        const SizedBox(width: 4),
                        Text(
                          premium ? 'PREMIUM' : 'Plan gratis · Mejorar',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: premium ? AppColors.primary : AppColors.textOnDark,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _titulo(String texto) {
    return Padding(
      padding: const EdgeInsets.only(top: 20, bottom: 8, left: 4),
      child: Text(
        texto,
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w800,
          letterSpacing: 1,
          color: AppColors.textOnLight.withOpacity(0.6),
        ),
      ),
    );
  }

  Widget _fila(IconData icono, String titulo, String valor, VoidCallback alTocar) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: Colors.white,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: const BorderSide(color: Color(0xFFD5DDF2)),
        ),
        child: ListTile(
          onTap: alTocar,
          leading: Icon(icono, color: AppColors.primary),
          title: Text(titulo, style: const TextStyle(fontWeight: FontWeight.w600, color: AppColors.textOnLight)),
          subtitle: valor.isEmpty
              ? null
              : Text(valor, style: TextStyle(color: AppColors.textOnLight.withOpacity(0.7))),
          trailing: Icon(Icons.chevron_right, color: AppColors.textOnLight.withOpacity(0.4)),
        ),
      ),
    );
  }
}