// Decides what to keep when the same preset or playlist changed on two
// devices before either synced.

enum ConflictChoice { keepLocal, keepRemote }

class SyncConflictResolver {
  const SyncConflictResolver();

  /// The most recent change wins. A tie goes to the cloud copy, because
  /// other devices already have it.
  ConflictChoice resolve({
    required DateTime localUpdatedAt,
    required DateTime remoteUpdatedAt,
  }) => localUpdatedAt.isAfter(remoteUpdatedAt)
      ? ConflictChoice.keepLocal
      : ConflictChoice.keepRemote;

  /// Deleted here, edited elsewhere: whichever happened later wins.
  ConflictChoice resolveDeletion({
    required DateTime deletedAt,
    required DateTime remoteUpdatedAt,
  }) => deletedAt.isAfter(remoteUpdatedAt)
      ? ConflictChoice.keepLocal
      : ConflictChoice.keepRemote;
}
