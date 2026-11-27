import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

/// Guarda el documento `users/{uid}` de cada cuenta en Firestore.
class UserStore {
  const UserStore._();

  static Future<void> saveOnRegister(User user, String name) =>
      _save(user, name);

  static Future<void> touchOnLogin(User user) =>
      _save(user, user.displayName ?? '');

  static Future<void> _save(User user, String name) async {
    final db = FirebaseFirestore.instance;
    final plan = db.collection('accountPlans').doc(user.uid);
    await db.runTransaction((tx) async {
      if (!(await tx.get(plan)).exists) {
        tx.set(plan, {'plan': 'Free', 'status': 'Acceso gratuito'});
      }
    });
    final created = user.metadata.creationTime;
    await FirebaseFirestore.instance.collection('users').doc(user.uid).set({
      'name': name,
      'email': user.email,
      if (created != null) 'createdAt': Timestamp.fromDate(created),
      'lastLoginAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true)).timeout(const Duration(seconds: 10));
  }
}
