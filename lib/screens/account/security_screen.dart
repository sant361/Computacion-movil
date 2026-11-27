import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import 'password_change_dialog.dart';

class SecurityScreen extends StatelessWidget {
  const SecurityScreen({super.key});

  Future<void> _changePassword(BuildContext context) async {
    final changed = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => PasswordChangeDialog(onSave: _savePassword),
    );
    if (changed == true && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Contraseña actualizada.')),
      );
    }
  }

  Future<void> _savePassword(
    String currentPassword,
    String newPassword,
  ) async {
    final user = FirebaseAuth.instance.currentUser;
    final email = user?.email;
    if (user == null || email == null) {
      throw const PasswordChangeFailure(
        'failed-precondition',
        'Inicia sesión de nuevo para cambiar tu contraseña.',
      );
    }

    try {
      await user.reauthenticateWithCredential(
        EmailAuthProvider.credential(
          email: email,
          password: currentPassword,
        ),
      );
    } on FirebaseAuthException catch (error) {
      if (error.code == 'wrong-password' ||
          error.code == 'invalid-credential') {
        throw const PasswordChangeFailure('wrong-current-password');
      }
      rethrow;
    }

    await user.updatePassword(newPassword);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Seguridad')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const Text(
            'Contraseña',
            style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18),
          ),
          const SizedBox(height: 8),
          const Text(
            'Confirma tu contraseña actual para guardar una nueva.',
          ),
          const SizedBox(height: 16),
          OutlinedButton(
            onPressed: () => _changePassword(context),
            child: const Text('Cambiar contraseña'),
          ),
        ],
      ),
    );
  }
}
