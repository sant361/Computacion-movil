import '../../theme/app_theme.dart';
import '../../l10n/app_text.dart';
import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../state/app_state.dart';
import '../account/devices_screen.dart';
import '../account/security_screen.dart';
import '../auth/login_screen.dart';

String subscriptionPlanFrom(Map<String, dynamic>? subscription) {
  final plan = subscription?['plan'];
  return plan is String && plan.trim().isNotEmpty ? plan : 'Free';
}

/// vistas cuenta, ajustes, suscripcion.
class SubscriptionScreen extends StatefulWidget {
  const SubscriptionScreen({super.key});

  @override
  State<SubscriptionScreen> createState() => _SubscriptionScreenState();
}

class _SubscriptionScreenState extends State<SubscriptionScreen> {
  static const _background = AppColors.background;
  static const _surface = AppColors.surface;
  static const _accent = AppColors.accent;
  static const _red = AppColors.brand;

  String _status = 'Acceso gratuito';
  bool _loadingSubscription = true;
  String? _subscriptionError;
  String _plan = 'Free';
  bool _savingName = false;
  Uint8List? _avatarBytes;

  User? get _user => FirebaseAuth.instance.currentUser;

  String get _photoKey =>
      'account_photo:${_user?.uid ?? 'local'}:${appState.activeProfile ?? 'account'}';

  String get _profileTitle {
    final profile = appState.activeProfile?.trim();
    return profile != null && profile.isNotEmpty ? profile : _displayEmail;
  }

  String get _displayEmail {
    final name = _user?.displayName?.trim();
    if (name != null && name.isNotEmpty) return name;
    final email = _user?.email?.trim();
    if (email != null && email.isNotEmpty) return email;
    return 'Correo no disponible';
  }

  Future<void> _editName() async {
    final user = _user;
    if (user == null || _savingName) return;
    var editedName = user.displayName ?? '';
    final formKey = GlobalKey<FormState>();
    final name = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const AppText('Editar nombre'),
        content: Form(
          key: formKey,
          child: TextFormField(
            initialValue: editedName,
            onChanged: (value) => editedName = value,
            autofocus: true,
            maxLength: 30,
            textCapitalization: TextCapitalization.words,
            inputFormatters: [
              FilteringTextInputFormatter.allow(
                  RegExp(r'[\p{L}\p{M} ]', unicode: true)),
            ],
            decoration: const InputDecoration(
              labelText: 'Nombre',
              helperText: 'Solo letras y espacios',
            ),
            validator: (value) {
              final name = value?.trim() ?? '';
              if (name.isEmpty) return 'Escribe un nombre';
              if (name.characters.length > 30 ||
                  !RegExp(r'^[\p{L}][\p{L}\p{M} ]*$', unicode: true)
                      .hasMatch(name)) {
                return 'Usa solo letras y espacios (máximo 30)';
              }
              return null;
            },
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const AppText('Cancelar'),
          ),
          TextButton(
            onPressed: () {
              if (formKey.currentState!.validate()) {
                Navigator.pop(dialogContext, editedName.trim());
              }
            },
            child: const AppText('Guardar'),
          ),
        ],
      ),
    );
    if (name == null || !mounted) return;
    setState(() => _savingName = true);
    try {
      await user.updateDisplayName(name);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: AppText('Nombre actualizado')),
      );
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
            content:
                AppText('No se pudo guardar el nombre. Intenta de nuevo.')),
      );
    } finally {
      if (mounted) setState(() => _savingName = false);
    }
  }

  @override
  void initState() {
    super.initState();
    _loadPhoto();
    _loadSubscription();
  }

  Future<void> _loadSubscription() async {
    final user = _user;
    if (user == null) {
      if (mounted) setState(() => _loadingSubscription = false);
      return;
    }

    try {
      final document = await FirebaseFirestore.instance
          .collection('accountPlans')
          .doc(user.uid)
          .get();
      final data = document.data();
      if (!mounted) return;
      setState(() {
        _plan = subscriptionPlanFrom(data);
        _status = data?['status'] as String? ?? (_plan == 'Free' ? 'Acceso gratuito' : 'Estado por confirmar');
        _subscriptionError = null;
        _loadingSubscription = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _subscriptionError = 'No se pudo cargar el plan. Intenta de nuevo.';
        _loadingSubscription = false;
      });
    }
  }

  Future<void> _loadPhoto() async {
    final key = _photoKey, doc = _photoDocument();
    final prefs = await SharedPreferences.getInstance();
    final saved = prefs.getString(key);
    try {
      if (mounted && key == _photoKey && saved != null) setState(() => _avatarBytes = base64Decode(saved));
      final revision = _photoRevision;
      if (doc == null) return;
      final snapshot = await doc.get();
      if (!mounted || key != _photoKey || revision != _photoRevision) return;
      final remote = snapshot.data()?['image'];
      if (remote is Blob) {
        setState(() => _avatarBytes = remote.bytes);
        await prefs.setString(key, base64Encode(remote.bytes));
      } else if (saved != null && _avatarBytes != null && _avatarBytes!.length <= 524288) {
        await doc.set({'image': Blob(_avatarBytes!)});
      }
    } catch (_) {
      // La copia local sigue disponible cuando no hay conexión.
    }
  }

  int _photoRevision = 0;
  DocumentReference<Map<String,dynamic>>? _photoDocument() {
    final user = _user;
    if (user == null) return null;
    final profile = Uri.encodeComponent(appState.activeProfile ?? 'account');
    return FirebaseFirestore.instance.collection('users').doc(user.uid).collection('photos').doc(profile);
  }

  Future<void> _pickPhoto() async {
    final key = _photoKey, doc = _photoDocument();
    try {
      final photo = await ImagePicker().pickImage(
        source: ImageSource.gallery,
        maxWidth: 512,
        maxHeight: 512,
        imageQuality: 80,
      );
      if (photo == null) return;
      final bytes = await photo.readAsBytes();
      if (bytes.isEmpty || !mounted || key != _photoKey) return;
      if (bytes.length > 524288) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Elige una foto más pequeña (máximo 512 KB).')));
        return;
      }
      _photoRevision++;
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(key, base64Encode(bytes));
      if (mounted && key == _photoKey) setState(() => _avatarBytes = bytes);
      await doc?.set({'image': Blob(bytes)});
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
            content: AppText('No se pudo cargar la foto. Intenta de nuevo.')),
      );
    }
  }

  void _open(Widget screen) => Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => screen),
      );

  Future<void> _signOut() async {
    await FirebaseAuth.instance.signOut();
    await appState.logout();
    if (!mounted) return;
    Navigator.pushAndRemoveUntil(
      context,
      MaterialPageRoute(builder: (_) => const LoginScreen()),
      (route) => false,
    );
  }

  Widget _sectionTitle(String title) => Padding(
        padding: const EdgeInsets.fromLTRB(4, 28, 4, 12),
        child: AppText(title,
            style: const TextStyle(
                color: Colors.white,
                fontSize: 17,
                fontWeight: FontWeight.w700)),
      );

  Widget _settingTile({
    required IconData icon,
    required String title,
    required VoidCallback onTap,
    String? subtitle,
    bool destructive = false,
  }) =>
      Material(
        color: _surface,
        borderRadius: BorderRadius.circular(14),
        child: ListTile(
          contentPadding:
              const EdgeInsets.symmetric(horizontal: 16, vertical: 3),
          leading: Icon(icon, color: destructive ? _red : _accent),
          title: AppText(title,
              style: TextStyle(
                  color: destructive ? _red : Colors.white,
                  fontWeight: FontWeight.w600)),
          subtitle: subtitle == null
              ? null
              : AppText(subtitle,
                  style: const TextStyle(color: Colors.white60, fontSize: 12)),
          trailing: destructive
              ? null
              : const Icon(Icons.chevron_right_rounded, color: Colors.white54),
          onTap: onTap,
        ),
      );

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: appState,
        builder: (context, _) => Scaffold(
          backgroundColor: _background,
          appBar: AppBar(
            backgroundColor: _background,
            foregroundColor: Colors.white,
            title: const AppText('Mi Perfil',
                style: TextStyle(fontWeight: FontWeight.w700)),
          ),
          body: SafeArea(
              child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
            children: [
              Container(
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(22),
                  gradient: const LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [
                      Color(0xFF267C83),
                      Color(0xFF173B54),
                      Color(0xFF101A31)
                    ],
                  ),
                ),
                child: Row(children: [
                  InkWell(
                    onTap: _pickPhoto,
                    borderRadius: BorderRadius.circular(48),
                    child: Stack(clipBehavior: Clip.none, children: [
                      CircleAvatar(
                        radius: 38,
                        backgroundColor: _surface,
                        backgroundImage: _avatarBytes == null
                            ? null
                            : MemoryImage(_avatarBytes!),
                        child: _avatarBytes == null
                            ? const Icon(Icons.person_rounded,
                                size: 40, color: Colors.white)
                            : null,
                      ),
                      const Positioned(
                        right: -3,
                        bottom: -3,
                        child: CircleAvatar(
                          radius: 13,
                          backgroundColor: _accent,
                          child: Icon(Icons.camera_alt_rounded,
                              size: 15, color: _background),
                        ),
                      ),
                    ]),
                  ),
                  const SizedBox(width: 18),
                  Expanded(
                      child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      AppText(_profileTitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                              color: Colors.white,
                              fontSize: 20,
                              fontWeight: FontWeight.w800)),
                      AppText(_displayEmail,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                              color: Colors.white60, fontSize: 12)),
                      TextButton.icon(
                        onPressed:
                            _savingName || _user == null ? null : _editName,
                        icon: const Icon(Icons.edit_outlined, size: 16),
                        label: AppText(
                            _savingName ? 'Guardando...' : 'Editar nombre de la cuenta'),
                        style: TextButton.styleFrom(foregroundColor: _accent),
                      ),
                      const SizedBox(height: 5),
                      AppText(
                          _subscriptionError != null
                              ? 'Plan no disponible'
                              : _loadingSubscription
                                  ? 'Cargando plan...'
                                  : 'Plan $_plan',
                          style: const TextStyle(
                              color: _accent, fontWeight: FontWeight.w700)),
                      const SizedBox(height: 3),
                      AppText(
                          _subscriptionError != null
                              ? _subscriptionError!
                              : _status,
                          style: const TextStyle(
                              color: Colors.white70, fontSize: 12)),
                    ],
                  )),
                ]),
              ),
              const SizedBox(height: 9),
              TextButton.icon(
                onPressed: _pickPhoto,
                icon: const Icon(Icons.add_a_photo_outlined, size: 18),
                label: const AppText('Cambiar foto de perfil'),
                style: TextButton.styleFrom(foregroundColor: _accent),
              ),
              _sectionTitle('Mi plan'),
              Container(
                decoration: BoxDecoration(
                    color: _surface, borderRadius: BorderRadius.circular(16)),
                padding: const EdgeInsets.all(16),
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      AppText(
                          _subscriptionError != null
                              ? 'Plan no disponible'
                              : _loadingSubscription
                                  ? 'Cargando...'
                                  : _plan,
                          style: const TextStyle(
                              color: Colors.white,
                              fontSize: 18,
                              fontWeight: FontWeight.w700)),
                      const SizedBox(height: 4),
                      AppText(
                          _subscriptionError != null
                              ? _subscriptionError!
                              : _status,
                          style: const TextStyle(color: Colors.white60)),
                      const SizedBox(height: 12),
                      if (_subscriptionError != null)
                        TextButton(
                          onPressed: () {
                            setState(() {
                              _loadingSubscription = true;
                              _subscriptionError = null;
                            });
                            _loadSubscription();
                          },
                          child: const AppText('Reintentar'),
                        ),
                      const SizedBox(height: 8),
                      OutlinedButton(
                        onPressed: () => Navigator.pushNamed(context, '/pagos'),
                        style: OutlinedButton.styleFrom(
                            foregroundColor: _accent,
                            side: const BorderSide(color: _accent)),
                        child: const AppText('Cambiar plan'),
                      ),
                    ]),
              ),
              _sectionTitle('Cuenta y seguridad'),
              _settingTile(
                  icon: Icons.shield_outlined,
                  title: 'Seguridad',
                  onTap: () => _open(const SecurityScreen())),
              const SizedBox(height: 8),
              _settingTile(
                  icon: Icons.devices_rounded,
                  title: 'Dispositivos',
                  onTap: () => _open(const DevicesScreen())),
              const SizedBox(height: 24),
              _settingTile(
                  icon: Icons.logout_rounded,
                  title: 'Cerrar sesión',
                  destructive: true,
                  onTap: _signOut),
            ],
          )),
        ),
      );
}
