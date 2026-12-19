/// Which account new local records belong to.
///
/// Records made while signed out stay unowned ("guest") and are only ever
/// linked to an account when the person explicitly chooses to. Records made
/// while signed in belong to that account, so they're never synced into a
/// different one.
class AccountScope {
  AccountScope([this._userId]);

  String? _userId;

  /// The signed-in account, or null for a guest.
  String? get userId => _userId;

  bool get isGuest => _userId == null;

  void signIn(String userId) => _userId = userId;
  void signOut() => _userId = null;

  /// The `origin` stored with a new listening session.
  String get origin => _userId == null ? 'guest' : 'signed_in';
}
