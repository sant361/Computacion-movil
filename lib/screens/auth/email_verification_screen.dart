import '../../l10n/app_text.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import '../../services/user_store.dart';
import '../../state/app_state.dart';
import '../../utils/auth_input_policy.dart';
import '../../widgets/primary_button.dart';
import '../home_screen.dart';

/// Req. 6: verificación de correo.
///
/// Firebase no envía un código de 6 dígitos: envía un enlace al correo. La
/// persona abre el enlace (en cualquier dispositivo), vuelve a la app y toca
/// "YA VERIFIQUÉ MI CORREO"; aquí se consulta a Firebase si ya quedó verificado.
class EmailVerificationScreen extends StatefulWidget {
  final String email;
  const EmailVerificationScreen({super.key, required this.email});

  @override
  State<EmailVerificationScreen> createState() =>
      _EmailVerificationScreenState();
}

class _EmailVerificationScreenState extends State<EmailVerificationScreen> {
  bool _checking = false;
  bool _resending = false;
  bool _updatingEmail = false;
  late String _email;

  @override
  void initState() {
    super.initState();
    _email = widget.email;
  }

  User? get _user => FirebaseAuth.instance.currentUser;

  void _showMessage(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: AppText(text)));
  }

  void _returnToLogin() {
    Navigator.of(context).popUntil((route) => route.isFirst);
  }

  String _emailUpdateError(FirebaseAuthException error) {
    switch (error.code) {
      case 'email-already-in-use':
        return tr(context, 'Ese correo ya está asociado a otra cuenta.');
      case 'invalid-email':
        return tr(context, 'Escribe un correo válido.');
      case 'requires-recent-login':
        return tr(
            context, 'Vuelve a iniciar sesión e intenta corregir el correo.');
      case 'too-many-requests':
        return tr(context,
            'Demasiados intentos. Espera un momento e intenta de nuevo.');
      default:
        return '${tr(context, 'No se pudo actualizar el correo')} (${error.code}).';
    }
  }

  Future<void> _correctEmail() async {
    final formKey = GlobalKey<FormState>();
    final emailController = TextEditingController(text: _email);
    var emailCharactersRejected = false;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const AppText('Corregir correo'),
        content: Form(
          key: formKey,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextFormField(
                  controller: emailController,
                  inputFormatters: [
                    emailCharactersFormatter(
                      onRejected: () => emailCharactersRejected = true,
                    ),
                  ],
                  keyboardType: TextInputType.emailAddress,
                  autofillHints: const [AutofillHints.email],
                  decoration: InputDecoration(
                      labelText: tr(dialogContext, 'Correo electrónico')),
                  validator: (value) {
                    final error = validateEmailAddress(value,
                        invalidCharactersAttempted: emailCharactersRejected);
                    if (error != null) return tr(dialogContext, error);
                    final email = value!;
                    if (email.toLowerCase() == _email.toLowerCase()) {
                      return tr(dialogContext, 'Escribe un correo diferente.');
                    }
                    return null;
                  },
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const AppText('Cancelar'),
          ),
          FilledButton(
            onPressed: () {
              final formIsValid = formKey.currentState!.validate();
              emailCharactersRejected = false;
              if (formIsValid) {
                Navigator.pop(dialogContext, true);
              }
            },
            child: const AppText('Actualizar correo'),
          ),
        ],
      ),
    );

    final newEmail = emailController.text.trim();
    emailController.dispose();
    if (!mounted || confirmed != true) return;

    final user = _user;
    if (user == null || user.email == null) {
      _showMessage('No hay una sesión activa. Vuelve a iniciar sesión.');
      return;
    }

    setState(() => _updatingEmail = true);
    try {
      await user.verifyBeforeUpdateEmail(newEmail);
      if (!mounted) return;
      setState(() => _email = newEmail);
      _showMessage(
          'Enviamos un enlace para confirmar el nuevo correo. La cuenta se actualizará al abrirlo.');
    } on FirebaseAuthException catch (error) {
      _showMessage(_emailUpdateError(error));
    } catch (_) {
      _showMessage(
          'No se pudo actualizar el correo. Comprueba tu conexión e intenta de nuevo.');
    } finally {
      if (mounted) setState(() => _updatingEmail = false);
    }
  }

  Future<void> _checkVerified() async {
    final user = _user;
    if (user == null) {
      _showMessage('No hay una sesión activa. Vuelve a iniciar sesión.');
      return;
    }
    setState(() => _checking = true);
    try {
      await user.reload();
      final fresh = FirebaseAuth.instance.currentUser;
      if (fresh == null || !fresh.emailVerified) {
        _showMessage(
            'Todavía no vemos tu correo verificado. Abre el enlace del correo y vuelve a intentar.');
        return;
      }
      if (!mounted) return;
      await fresh.getIdToken(true);
      await UserStore.touchOnLogin(fresh);
      await appState.login();
      await appState.loadCatalogFromFirestore();
      await appState.loadProfiles(fresh.uid, seedSamples: false);
      await appState.loadParentalSettings(fresh.uid);
      await appState.loadAdminStatus(fresh.uid);
      await appState.syncAccountSettings(fresh.uid);
      if (!mounted) return;
      Navigator.pushAndRemoveUntil(
        context,
        MaterialPageRoute(builder: (_) => const HomeScreen()),
        (route) => false,
      );
    } on FirebaseAuthException {
      _showMessage('No se pudo comprobar la verificación. Intenta de nuevo.');
    } catch (_) {
      _showMessage(
          'No se pudo guardar tu perfil. Comprueba tu conexión y vuelve a intentarlo.');
    } finally {
      if (mounted) setState(() => _checking = false);
    }
  }

  Future<void> _resend() async {
    final user = _user;
    if (user == null) {
      _showMessage('No hay una sesión activa. Vuelve a iniciar sesión.');
      return;
    }
    setState(() => _resending = true);
    try {
      if (_email.toLowerCase() != user.email?.toLowerCase()) {
        await user.verifyBeforeUpdateEmail(_email);
      } else {
        await user.sendEmailVerification();
      }
      _showMessage('Te enviamos un nuevo enlace de verificación');
    } on FirebaseAuthException catch (e) {
      if (e.code == 'too-many-requests') {
        _showMessage('Espera un momento antes de pedir otro correo.');
      } else {
        _showMessage('No se pudo reenviar el correo. Intenta de nuevo.');
      }
    } finally {
      if (mounted) setState(() => _resending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          tooltip: tr(context, 'Volver al inicio'),
          onPressed: _returnToLogin,
          icon: const Icon(Icons.arrow_back),
        ),
        title: const AppText('Verifica tu correo'),
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: ListView(
              padding: const EdgeInsets.all(24),
              shrinkWrap: true,
              children: [
                const SizedBox(height: 16),
                const Icon(Icons.mark_email_unread_outlined, size: 48),
                const SizedBox(height: 16),
                AppText('Enviamos un enlace de verificación a $_email',
                    textAlign: TextAlign.center),
                const SizedBox(height: 8),
                const AppText(
                  'Abre el correo, toca el enlace y vuelve aquí; después confirma tu inicio de sesión con el código de seguridad. Si no lo ves, revisa la carpeta de spam.',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 12, color: Colors.grey),
                ),
                const SizedBox(height: 24),
                PrimaryButton(
                  label:
                      _checking ? 'COMPROBANDO...' : 'YA VERIFIQUÉ MI CORREO',
                  onPressed:
                      _checking || _updatingEmail ? null : _checkVerified,
                ),
                const SizedBox(height: 8),
                TextButton(
                  onPressed: _resending || _updatingEmail ? null : _resend,
                  child: AppText(_resending
                      ? 'Enviando...'
                      : '¿No llegó el correo? Reenviar enlace'),
                ),
                TextButton.icon(
                  onPressed: _updatingEmail || _checking ? null : _correctEmail,
                  icon: const Icon(Icons.edit_outlined),
                  label: AppText(_updatingEmail
                      ? 'Actualizando correo...'
                      : 'Corregir correo'),
                ),
                TextButton.icon(
                  onPressed: _returnToLogin,
                  icon: const Icon(Icons.home_outlined),
                  label: const AppText('Volver al inicio'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
