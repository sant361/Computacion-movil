import 'package:flutter/services.dart';

final _emailCharactersPattern = RegExp(r'^[A-Za-z0-9._@]*$');
final _nameCharactersPattern = RegExp(r'^[A-Za-zÁÉÍÓÚÜÑáéíóúüñ ]*$');
final _whitespacePattern = RegExp(r'\s');
const _allowedEmailDomains = {'gmail.com', 'hotmail.com', 'outlook.com', 'icloud.com'};

class RestrictedCharactersFormatter extends TextInputFormatter {
  RestrictedCharactersFormatter(this.allowedText, {this.onRejected});

  final RegExp allowedText;
  final void Function()? onRejected;

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    if (allowedText.hasMatch(newValue.text)) return newValue;
    onRejected?.call();
    return oldValue;
  }
}

TextInputFormatter emailCharactersFormatter({void Function()? onRejected}) =>
    RestrictedCharactersFormatter(
      _emailCharactersPattern,
      onRejected: onRejected,
    );

TextInputFormatter alphabeticNameFormatter({void Function()? onRejected}) =>
    RestrictedCharactersFormatter(
      _nameCharactersPattern,
      onRejected: onRejected,
    );

TextInputFormatter noWhitespaceFormatter({void Function()? onRejected}) =>
    RestrictedCharactersFormatter(
      RegExp(r'^\S*$'),
      onRejected: onRejected,
    );

final _emailPattern = RegExp(
  r'^[A-Za-z0-9_]+(?:\.[A-Za-z0-9_]+)*@(gmail|hotmail|outlook|icloud)\.com$',
  caseSensitive: false,
);
final _namePattern = RegExp(r'^[A-Za-zÁÉÍÓÚÜÑáéíóúüñ ]{1,30}$');

bool isAllowedEmailAddress(String value) => _emailPattern.hasMatch(value);

bool hasAllowedEmailCharacters(String value) =>
    _emailCharactersPattern.hasMatch(value);

bool hasAllowedEmailDomain(String value) {
  final atIndex = value.indexOf('@');
  if (atIndex <= 0 || atIndex != value.lastIndexOf('@')) return false;
  return _allowedEmailDomains
      .contains(value.substring(atIndex + 1).toLowerCase());
}

String? validateEmailAddress(
  String? value, {
  bool invalidCharactersAttempted = false,
}) {
  if (invalidCharactersAttempted ||
      (value != null && !hasAllowedEmailCharacters(value))) {
    return 'Antes de @, solo usa letras, números, punto (.) y guion bajo (_).';
  }
  if (value == null || value.isEmpty) return 'Ingresa tu correo';
  if (!hasAllowedEmailDomain(value)) {
    return 'El correo debe terminar en @gmail.com, @hotmail.com, @outlook.com o @icloud.com.';
  }
  if (!isAllowedEmailAddress(value)) return 'Escribe un correo válido.';
  return null;
}

bool hasWhitespace(String value) => _whitespacePattern.hasMatch(value);

bool isValidAlphabeticName(String value) =>
    value.trim().isNotEmpty && _namePattern.hasMatch(value.trim());
