enum SyncStatus { pending, uploading, synced, failed, conflict }

enum SyncOperationType {
  create,
  update,
  archive,
  reserve,
  cancelReservation,
  sell,
  correctSale,
  uploadImage,
}

abstract interface class SyncOperationQueue {
  Future<void> enqueue({
    required String entityType,
    required String entityId,
    required SyncOperationType operationType,
    required Map<String, Object?> payload,
  });

  Future<void> synchronize();
}
