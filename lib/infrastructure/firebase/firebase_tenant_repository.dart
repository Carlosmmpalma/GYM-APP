import 'package:cloud_firestore/cloud_firestore.dart';

import '../../domain/entities/studio_policies.dart';
import '../../domain/entities/tenant.dart';
import '../../repositories/tenant_repository.dart';

class FirebaseTenantRepository implements TenantRepository {
  FirebaseTenantRepository(this._firestore);

  final FirebaseFirestore _firestore;

  @override
  Future<Tenant?> getTenant(String tenantId) async {
    final snapshot = await _firestore.collection('tenants').doc(tenantId).get();
    if (!snapshot.exists) return null;

    final data = snapshot.data()!;
    return Tenant(
      id: snapshot.id,
      name: data['name'] as String? ?? '',
      timezone: data['timezone'] as String? ?? 'Europe/Lisbon',
      status: (data['status'] as String? ?? 'active') == 'active'
          ? TenantStatus.active
          : TenantStatus.suspended,
    );
  }

  DocumentReference<Map<String, dynamic>> _bookingPolicyDoc(String tenantId) =>
      _firestore
          .collection('tenants')
          .doc(tenantId)
          .collection('config')
          .doc('bookingPolicy');

  @override
  Stream<BookingPolicy> watchBookingPolicy(String tenantId) {
    return _bookingPolicyDoc(tenantId).snapshots().map((snapshot) {
      final data = snapshot.data() ?? const <String, dynamic>{};
      int number(String field) => (data[field] as num? ?? 0).toInt();
      final freeTraining = data['freeTrainingServiceId'] as String?;
      return BookingPolicy(
        minCancellationNoticeHours: number('minCancellationNoticeHours'),
        minBookingNoticeMinutes: number('minBookingNoticeMinutes'),
        bookingHorizonDays: number('bookingHorizonDays'),
        // String vazia conta como não configurado — é o que fica se
        // alguém limpar o campo em vez de o apagar.
        freeTrainingServiceId: (freeTraining == null || freeTraining.isEmpty)
            ? null
            : freeTraining,
      );
    });
  }

  @override
  Future<void> setMinCancellationNoticeHours({
    required String tenantId,
    required int hours,
  }) async {
    await _bookingPolicyDoc(tenantId).set({
      'minCancellationNoticeHours': hours,
    }, SetOptions(merge: true));
  }

  @override
  Future<void> setMinBookingNoticeMinutes({
    required String tenantId,
    required int minutes,
  }) async {
    await _bookingPolicyDoc(tenantId).set({
      'minBookingNoticeMinutes': minutes,
    }, SetOptions(merge: true));
  }

  @override
  Future<void> setBookingHorizonDays({
    required String tenantId,
    required int days,
  }) async {
    await _bookingPolicyDoc(tenantId).set({
      'bookingHorizonDays': days,
    }, SetOptions(merge: true));
  }

  DocumentReference<Map<String, dynamic>> _notificationPolicyDoc(
    String tenantId,
  ) =>
      _firestore
          .collection('tenants')
          .doc(tenantId)
          .collection('config')
          .doc('notificationPolicy');

  @override
  Stream<int> watchSessionReminderHours(String tenantId) {
    return _notificationPolicyDoc(tenantId).snapshots().map((snapshot) {
      // Mesmo default que a Cloud Function usa quando não há documento
      // (`lib/reminders.ts`) — se divergissem, o ecrã mostrava um valor
      // e o servidor usava outro.
      if (!snapshot.exists) return 12;
      if (snapshot.data()?['sessionRemindersEnabled'] == false) return 0;
      return (snapshot.data()?['sessionReminderHours'] as num? ?? 12).toInt();
    });
  }

  @override
  Future<void> setSessionReminderHours({
    required String tenantId,
    required int hours,
  }) async {
    await _notificationPolicyDoc(tenantId).set({
      'sessionReminderHours': hours,
      // "0 horas" só pode querer dizer desligado — um lembrete a zero
      // horas de antecedência chegaria com a aula a começar.
      'sessionRemindersEnabled': hours > 0,
    }, SetOptions(merge: true));
  }

  @override
  Future<void> setFreeTrainingServiceId({
    required String tenantId,
    required String? serviceId,
  }) async {
    await _bookingPolicyDoc(tenantId).set({
      'freeTrainingServiceId': serviceId ?? '',
    }, SetOptions(merge: true));
  }
}
