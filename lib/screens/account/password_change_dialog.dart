import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import '../../utils/auth_input_policy.dart';

class PasswordChangeFailure implements Exception {
  const PasswordChangeFailure(this.code, [this.message]);

  final String code;
  final String? message;
}

class PasswordChangeDialog extends StatefulWidget {
  const PasswordChangeDialog({
    super.key,
    required this.onSave,
  });

  final Future<void> Function(String currentPassword, String newPassword)
      onSave;

  @override
  State<PasswordChangeDialog> createState() => _PasswordChangeDialogState();
}

class _PasswordChangeDialogState extends State<PasswordChangeDialog> {
  final _formKey = GlobalKey<FormState>();
  final _currentController = TextEditingController();
  final _newController = TextEditingController();
  final _confirmController = TextEditingController();
  bool _saving = false;
  bool _currentSpaceRejected = false;
  bool _newSpaceRejected = false;
  bool _confirmSpaceRejected = false;
  String? _errorMessage;

  @override
  void dispose() {
    _currentController.dispose();
    _newController.dispose();
    _confirmController.dispose();
    super.dispose();
  }

  String _errorFor(Object error) {
    if (error is PasswordChangeFailure) {
      switch (error.code) {
        case 'wrong-current-password':
          return 'La contraseña actual no es correcta. Verifícala e inténtalo de nuevo.';
        case 'weak-password':
          return 'La nueva contraseña es muy débil.';
        case 'resource-exhausted':
          return error.message ??
              'Demasiados intentos. Espera un momento e intenta de nuevo.';
        case 'failed-precondition':
          return error.message ?? 'Vuelve a iniciar sesión e intenta de nuevo.';
        case 'network-request-failed':
        case 'unavailable':
          return error.message ??
              'No se pudo contactar al servicio. Intenta de nuevo.';
        default:
          return error.message ??
              'No se pudo cambiar la contraseña. Intenta de nuevo.';
      }
    }
    if (error is FirebaseAuthException) {
      switch (error.code) {
        case 'wrong-password':
        case 'invalid-credential':
          return 'La contraseña actual no es correcta. Verifícala e inténtalo de nuevo.';
        case 'weak-password':
          return 'La nueva contraseña es muy débil.';
        case 'requires-recent-login':
          return 'Vuelve a iniciar sesión e inténtalo de nuevo.';
        default:
          return error.message ??
              'No se pudo cambiar la contraseña. Intenta de nuevo.';
      }
    }
    return 'No se pudo cambiar la contraseña. Intenta de nuevo.';
  }

  Future<void> _save() async {
    final valid = _formKey.currentState!.validate();
    _currentSpaceRejected = false;
    _newSpaceRejected = false;
    _confirmSpaceRejected = false;
    if (!valid) return;
    setState(() {
      _saving = true;
      _errorMessage = null;
    });

    try {
      await widget.onSave(_currentController.text, _newController.text);
      if (mounted) Navigator.pop(context, true);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _errorMessage = _errorFor(error);
        _saving = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
        canPop: !_saving,
        child: AlertDialog(
          title: const Text('Cambiar contraseña'),
          content: Form(
            key: _formKey,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextFormField(
                    key: const ValueKey('current-password'),
                    controller: _currentController,
                    obscureText: true,
                    autocorrect: false,
                    enableSuggestions: false,
                    inputFormatters: [
                      noWhitespaceFormatter(
                        onRejected: () => _currentSpaceRejected = true,
                      ),
                    ],
                    decoration:
                        const InputDecoration(labelText: 'Contraseña actual'),
                    validator: (value) {
                      if (_currentSpaceRejected ||
                          (value != null && value.contains(RegExp(r'\s')))) {
                        return 'La contraseña no debe contener espacios.';
                      }
                      return value == null || value.isEmpty
                          ? 'Escribe tu contraseña actual'
                          : null;
                    },
                  ),
                  TextFormField(
                    key: const ValueKey('new-password'),
                    controller: _newController,
                    obscureText: true,
                    autocorrect: false,
                    enableSuggestions: false,
                    inputFormatters: [
                      noWhitespaceFormatter(
                        onRejected: () => _newSpaceRejected = true,
                      ),
                    ],
                    decoration:
                        const InputDecoration(labelText: 'Nueva contraseña'),
                    validator: (value) {
                      if (_newSpaceRejected ||
                          (value != null && value.contains(RegExp(r'\s')))) {
                        return 'La contraseña no debe contener espacios.';
                      }
                      return value == null || value.length < 6
                          ? 'Mínimo 6 caracteres'
                          : null;
                    },
                  ),
                  TextFormField(
                    key: const ValueKey('confirm-password'),
                    controller: _confirmController,
                    obscureText: true,
                    autocorrect: false,
                    enableSuggestions: false,
                    inputFormatters: [
                      noWhitespaceFormatter(
                        onRejected: () => _confirmSpaceRejected = true,
                      ),
                    ],
                    decoration: const InputDecoration(
                      labelText: 'Repite la nueva contraseña',
                    ),
                    validator: (value) {
                      if (_confirmSpaceRejected ||
                          (value != null && value.contains(RegExp(r'\s')))) {
                        return 'La contraseña no debe contener espacios.';
                      }
                      return value != _newController.text
                          ? 'Las contraseñas no coinciden'
                          : null;
                    },
                  ),
                  if (_errorMessage != null) ...[
                    const SizedBox(height: 12),
                    Text(
                      _errorMessage!,
                      style: const TextStyle(color: Colors.red),
                    ),
                  ],
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: _saving ? null : () => Navigator.pop(context, false),
              child: const Text('Cancelar'),
            ),
            FilledButton(
              onPressed: _saving ? null : _save,
              child: _saving
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Text('Guardar'),
            ),
          ],
        ),
      );
}
