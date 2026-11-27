import '../../l10n/app_text.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import '../../services/user_store.dart';
import '../../utils/auth_input_policy.dart';
import '../../widgets/primary_button.dart';
import 'email_verification_screen.dart';

/// Req. 1: registro de usuario real con Firebase Authentication.
class RegisterScreen extends StatefulWidget {
  const RegisterScreen({super.key});

  @override
  State<RegisterScreen> createState() => _RegisterScreenState();
}

class _RegisterScreenState extends State<RegisterScreen> {
  final _formKey = GlobalKey<FormState>();
  final _nameController = TextEditingController();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  final _confirmPasswordController = TextEditingController();
  bool _acceptedTerms = false;
  bool _loading = false;
  bool _hidePassword = true;
  bool _hideConfirmation = true;
  bool _nameCharactersRejected = false;
  bool _emailCharactersRejected = false;
  bool _passwordCharactersRejected = false;
  bool _confirmationCharactersRejected = false;
  String? _errorMessage;

  @override
  void dispose() {
    _nameController.dispose();
    _emailController.dispose();
    _passwordController.dispose();
    _confirmPasswordController.dispose();
    super.dispose();
  }

  String _mensajeDeError(FirebaseAuthException e) {
    switch (e.code) {
      case 'email-already-in-use':
        return tr(context, 'Ya existe una cuenta con ese correo.');
      case 'invalid-email':
        return tr(context, 'El correo no tiene un formato válido.');
      case 'weak-password':
        return tr(context, 'La contraseña es muy débil.');
      default:
        return tr(context, 'No se pudo crear la cuenta (${e.code}).');
    }
  }

  Future<void> _submit() async {
    final formIsValid = _formKey.currentState!.validate();
    _nameCharactersRejected = false;
    _emailCharactersRejected = false;
    _passwordCharactersRejected = false;
    _confirmationCharactersRejected = false;
    if (!formIsValid || !isAllowedEmailAddress(_emailController.text)) return;
    if (!_acceptedTerms) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
            content: AppText(
                'Debes autorizar el tratamiento de tus datos personales')),
      );
      return;
    }

    setState(() {
      _loading = true;
      _errorMessage = null;
    });

    bool accountCreated = false;
    try {
      final credential =
          await FirebaseAuth.instance.createUserWithEmailAndPassword(
        email: _emailController.text.trim(),
        password: _passwordController.text,
      );
      accountCreated = true;
      await credential.user?.updateDisplayName(_nameController.text.trim());
      final newUser = credential.user;
      if (newUser != null) {
        await UserStore.saveOnRegister(newUser, _nameController.text.trim());
      }
      // Firebase ya puede enviar un correo de verificación real:
      await credential.user?.sendEmailVerification();

      if (!mounted) return;
      Navigator.push(
        context,
        MaterialPageRoute(
            builder: (_) =>
                EmailVerificationScreen(email: _emailController.text.trim())),
      );
    } on FirebaseAuthException catch (e) {
      if (mounted)
        setState(() => _errorMessage = accountCreated
            ? 'La cuenta ya existe. Inicia sesión para continuar con la verificación.'
            : _mensajeDeError(e));
    } catch (_) {
      if (mounted)
        setState(() => _errorMessage = accountCreated
            ? 'Cuenta creada. Inicia sesión para reintentar el guardado de tus datos.'
            : 'No se pudo completar el registro. Inténtalo de nuevo.');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const AppText('Crear cuenta')),
      body: Padding(
        padding: const EdgeInsets.all(24),
        child: Form(
          key: _formKey,
          child: ListView(
            shrinkWrap: true,
            children: [
              TextFormField(
                controller: _nameController,
                maxLength: 30,
                inputFormatters: [
                  alphabeticNameFormatter(
                    onRejected: () => _nameCharactersRejected = true,
                  ),
                ],
                decoration: InputDecoration(labelText: tr(context, 'Nombre')),
                validator: (v) {
                  if (_nameCharactersRejected) {
                    return tr(context,
                        'Usa solo letras y espacios en el nombre (máximo 30 caracteres).');
                  }
                  if (v == null || v.trim().isEmpty) {
                    return tr(context, 'Ingresa tu nombre');
                  }
                  if (!isValidAlphabeticName(v)) {
                    return tr(context,
                        'Usa solo letras y espacios en el nombre (máximo 30 caracteres).');
                  }
                  return null;
                },
              ),
              const SizedBox(height: 12),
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
              const SizedBox(height: 12),
              TextFormField(
                controller: _passwordController,
                onChanged: (_) => setState(() {}),
                inputFormatters: [
                  noWhitespaceFormatter(
                    onRejected: () => _passwordCharactersRejected = true,
                  ),
                ],
                autofillHints: const [AutofillHints.newPassword],
                autocorrect: false,
                enableSuggestions: false,
                decoration: InputDecoration(
                  labelText: tr(context, 'Contraseña'),
                  helperText: tr(
                      context,
                      _passwordController.text.length >= 6
                          ? 'Longitud mínima cumplida'
                          : 'Usa al menos 6 caracteres'),
                  suffixIcon: IconButton(
                    tooltip: tr(
                        context,
                        _hidePassword
                            ? 'Mostrar contraseña'
                            : 'Ocultar contraseña'),
                    onPressed: () =>
                        setState(() => _hidePassword = !_hidePassword),
                    icon: Icon(_hidePassword
                        ? Icons.visibility_off
                        : Icons.visibility),
                  ),
                ),
                obscureText: _hidePassword,
                validator: (v) {
                  if (_passwordCharactersRejected ||
                      (v != null && hasWhitespace(v))) {
                    return tr(
                        context, 'La contraseña no debe contener espacios.');
                  }
                  if (v == null || v.isEmpty) {
                    return tr(context, 'Ingresa una contraseña');
                  }
                  if (v.length < 6) {
                    return tr(context, 'Debe tener al menos 6 caracteres');
                  }
                  return null;
                },
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _confirmPasswordController,
                inputFormatters: [
                  noWhitespaceFormatter(
                    onRejected: () => _confirmationCharactersRejected = true,
                  ),
                ],
                autocorrect: false,
                enableSuggestions: false,
                decoration: InputDecoration(
                  labelText: tr(context, 'Confirmar contraseña'),
                  suffixIcon: IconButton(
                    tooltip: tr(
                        context,
                        _hideConfirmation
                            ? 'Mostrar confirmación'
                            : 'Ocultar confirmación'),
                    onPressed: () =>
                        setState(() => _hideConfirmation = !_hideConfirmation),
                    icon: Icon(_hideConfirmation
                        ? Icons.visibility_off
                        : Icons.visibility),
                  ),
                ),
                obscureText: _hideConfirmation,
                validator: (v) {
                  if (_confirmationCharactersRejected ||
                      (v != null && hasWhitespace(v))) {
                    return tr(
                        context, 'La contraseña no debe contener espacios.');
                  }
                  return v != _passwordController.text
                      ? tr(context, 'Las contraseñas no coinciden')
                      : null;
                },
              ),
              if (_errorMessage != null) ...[
                const SizedBox(height: 8),
                AppText(_errorMessage!,
                    style: const TextStyle(color: Colors.red, fontSize: 13)),
              ],
              CheckboxListTile(
                value: _acceptedTerms,
                onChanged: (v) => setState(() => _acceptedTerms = v ?? false),
                title: const AppText(
                    'Autorizo el tratamiento de mis datos personales'),
                controlAffinity: ListTileControlAffinity.leading,
                contentPadding: EdgeInsets.zero,
              ),
              const SizedBox(height: 16),
              _loading
                  ? const Center(child: CircularProgressIndicator())
                  : PrimaryButton(label: 'REGISTRARME', onPressed: _submit),
            ],
          ),
        ),
      ),
    );
  }
}
