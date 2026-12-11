import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';

import '../../domain/entities/exercise.dart';
import '../../repositories/exercise_repository.dart';

Exercise _fromDoc(DocumentSnapshot<Map<String, dynamic>> doc) {
  final data = doc.data()!;
  return Exercise(
    id: doc.id,
    name: data['name'] as String? ?? '',
    description: data['description'] as String? ?? '',
    category: data['category'] as String? ?? '',
    videoPath: data['videoPath'] as String?,
  );
}

class FirebaseExerciseRepository implements ExerciseRepository {
  FirebaseExerciseRepository(this._firestore, this._tenantId);

  final FirebaseFirestore _firestore;
  final String _tenantId;

  CollectionReference<Map<String, dynamic>> get _exercises =>
      _firestore.collection('tenants').doc(_tenantId).collection('exercises');

  @override
  Stream<List<Exercise>> watchExercises() {
    return _exercises
        .orderBy('name')
        .snapshots()
        .map((snapshot) => snapshot.docs.map(_fromDoc).toList());
  }

  @override
  Stream<List<Exercise>> watchExercisesByIds(Set<String> ids) {
    if (ids.isEmpty) return Stream.value(const []);

    final ordered = ids.toList();
    final chunks = [
      for (var i = 0; i < ordered.length; i += 30)
        ordered.skip(i).take(30).toList(),
    ];

    // Um listener por bloco, e a junção do que cada um já trouxe.
    final latest = List<List<Exercise>?>.filled(chunks.length, null);
    final subscriptions = <StreamSubscription<void>>[];
    late final StreamController<List<Exercise>> controller;
    controller = StreamController<List<Exercise>>(
      onListen: () {
        for (final (index, chunk) in chunks.indexed) {
          subscriptions.add(
            _exercises
                .where(FieldPath.documentId, whereIn: chunk)
                .snapshots()
                .listen((snapshot) {
              latest[index] = snapshot.docs.map(_fromDoc).toList();
              controller.add([for (final part in latest) ...?part]);
            }, onError: controller.addError),
          );
        }
      },
      onCancel: () => Future.wait([
        for (final subscription in subscriptions) subscription.cancel(),
      ]),
    );
    return controller.stream;
  }

  @override
  Future<String> createExercise({
    required String name,
    required String description,
    required String category,
  }) async {
    final ref = await _exercises.add({
      'name': name,
      'description': description,
      'category': category,
      'videoPath': null,
      'createdAt': FieldValue.serverTimestamp(),
    });
    return ref.id;
  }

  @override
  Future<void> updateExercise({
    required String exerciseId,
    required String name,
    required String description,
    required String category,
  }) async {
    await _exercises.doc(exerciseId).update({
      'name': name,
      'description': description,
      'category': category,
    });
  }

  @override
  Future<void> setVideoPath({
    required String exerciseId,
    required String? videoPath,
  }) async {
    await _exercises.doc(exerciseId).update({'videoPath': videoPath});
  }
}
