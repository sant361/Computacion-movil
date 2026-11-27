import '../../l10n/app_text.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import '../../utils/auth_input_policy.dart';
import '../../widgets/primary_button.dart';

/// Req. 5: recuperación de contraseña real con Firebase Authentication.
class ForgotPasswordScreen extends StatefulWidget {
  const ForgotPasswordScreen({super.key});

  @override
  State<ForgotPasswordScreen> createState() => _ForgotPasswordScreenState();
}

class _ForgotPasswordScreenState extends State<ForgotPasswordScreen> {
  final _formKey = GlobalKey<FormState>();
  final _emailController = TextEditingController();
  bool _loading = false;
  bool _emailCharactersRejected = false;

  @override
  void dispose() {
    _emailController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final formIsValid = _formKey.currentState!.validate();
    _emailCharactersRejected = false;
    if (!formIsValid) return;

    setState(() => _loading = true);
    try {
      await FirebaseAuth.instance
          .sendPasswordResetEmail(email: _emailController.text.trim());
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: AppText('Enlace enviado a ${_emailController.text}')),
      );
      Navigator.pop(context);
    } on FirebaseAuthException catch (e) {
      if (!mounted) return;
      final mensaje = e.code == 'user-not-found'
          ? 'No existe una cuenta con ese correo.'
          : 'No se pudo enviar el enlace (${e.code}).';
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: AppText(mensaje)));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const AppText('Recuperar cuenta')),
      body: Padding(
        padding: const EdgeInsets.all(24),
        child: Form(
          key: _formKey,
          child: ListView(
            shrinkWrap: true,
            children: [
              TextFormField(
                controller: _emailController,
                inputFormatters: [
                  emailCharactersFormatter(
                    onRejected: () => _emailCharactersRejected = true,
                  ),
                ],
                decoration: InputDecoration(
                    labelText: tr(context, 'Correo electrónico')),
                keyboardType: TextInputType.emailAddress,
                validator: (v) {
                  final error = validateEmailAddress(v,
                      invalidCharactersAttempted: _emailCharactersRejected);
                  return error == null ? null : tr(context, error);
                },
              ),
              const SizedBox(height: 16),
              _loading
                  ? const Center(child: CircularProgressIndicator())
                  : PrimaryButton(label: 'ENVIAR ENLACE', onPressed: _submit),
            ],
          ),
        ),
      ),
    );
  }
}
