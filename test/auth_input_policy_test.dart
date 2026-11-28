import 'package:flutter_test/flutter_test.dart';
import 'package:streaming_app/utils/auth_input_policy.dart';

void main() {
  test('accepts only supported email providers and local-part characters', () {
    expect(isAllowedEmailAddress('maria.lopez_2@gmail.com'), isTrue);
    expect(isAllowedEmailAddress('user_7@HOTMAIL.COM'), isTrue);
    expect(isAllowedEmailAddress('name@outlook.com'), isTrue);
    expect(isAllowedEmailAddress('ana@icloud.com'), isTrue);
    expect(validateEmailAddress('ana@ICLOUD.COM'), isNull);
    expect(isAllowedEmailAddress('ana@icloud.com.ejemplo.com'), isFalse);

    expect(isAllowedEmailAddress('user+tag@gmail.com'), isFalse);
    expect(isAllowedEmailAddress('name@proton.me'), isFalse);
    expect(isAllowedEmailAddress(' name@gmail.com '), isFalse);
    expect(isAllowedEmailAddress('two..dots@gmail.com'), isFalse);
  });

  test('accepts alphabetic names up to 30 characters only', () {
    expect(isValidAlphabeticName('María'), isTrue);
    expect(isValidAlphabeticName('Ana María López'), isTrue);
    expect(isValidAlphabeticName('a' * 30), isTrue);
    expect(isValidAlphabeticName('a' * 31), isFalse);
    expect(isValidAlphabeticName('Ana2'), isFalse);
  });

  test('email validation distinguishes bad characters from bad domains', () {
    expect(
      validateEmailAddress('ana@x.com'),
      'El correo debe terminar en @gmail.com, @hotmail.com, @outlook.com o @icloud.com.',
    );
    expect(
      validateEmailAddress("ana'@gmail.com"),
      'Antes de @, solo usa letras, números, punto (.) y guion bajo (_).',
    );
    expect(validateEmailAddress('ana.lopez_2@outlook.com'), isNull);
  });

  test('formatters allow name spaces and reject unsupported characters', () {
    var emailRejected = false;
    final emailFormatter = emailCharactersFormatter(
      onRejected: () => emailRejected = true,
    );
    final blockedEmail = emailFormatter.formatEditUpdate(
      TextEditingValue.empty,
      const TextEditingValue(text: 'user+ tag@gmail.com'),
    );
    var nameRejected = false;
    final nameFormatter = alphabeticNameFormatter(
      onRejected: () => nameRejected = true,
    );
    final acceptedName = nameFormatter.formatEditUpdate(
      TextEditingValue.empty,
      const TextEditingValue(text: 'María López'),
    );
    final blockedName = nameFormatter.formatEditUpdate(
      acceptedName,
      const TextEditingValue(text: 'María López_2'),
    );

    expect(blockedEmail.text, isEmpty);
    expect(acceptedName.text, 'María López');
    expect(blockedName.text, 'María López');
    expect(emailRejected, isTrue);
    expect(nameRejected, isTrue);
  });

  test('password formatter rejects spaces rather than silently removing them',
      () {
    var rejected = false;
    final formatter = noWhitespaceFormatter(onRejected: () => rejected = true);
    final result = formatter.formatEditUpdate(
      const TextEditingValue(text: 'clave'),
      const TextEditingValue(text: 'clave segura'),
    );

    expect(result.text, 'clave');
    expect(rejected, isTrue);
    expect(hasWhitespace('clave segura'), isTrue);
    expect(hasWhitespace('clavesegura'), isFalse);
  });
}
