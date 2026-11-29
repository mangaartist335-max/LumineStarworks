// Friendly input checks for the account screens. The server checks the same
// things again (it never trusts the app), these just give quick feedback.

abstract final class AccountValidation {
  static final _email = RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$');
  static final _username = RegExp(r'^[a-z0-9_]{3,24}$');
  static final _control = RegExp(r'[\u0000-\u001f\u007f]');

  static String? email(String? value) {
    final v = value?.trim() ?? '';
    if (v.isEmpty) return 'Please enter your email.';
    if (v.length > 254 || !_email.hasMatch(v)) {
      return 'That doesn\'t look like an email address.';
    }
    return null;
  }

  static String? password(String? value) {
    final v = value ?? '';
    if (v.isEmpty) return 'Please enter a password.';
    if (v.length < 8) return 'Use at least 8 characters.';
    if (v.length > 72) return 'Use 72 characters or fewer.';
    if (!RegExp('[A-Za-z]').hasMatch(v) || !RegExp('[0-9]').hasMatch(v)) {
      return 'Use both letters and numbers.';
    }
    return null;
  }

  /// For signing in: any non-empty password (the server decides).
  static String? existingPassword(String? value) =>
      (value ?? '').isEmpty ? 'Please enter your password.' : null;

  static String? confirmation(String? value, String password) =>
      value == password ? null : 'The passwords don\'t match.';

  static String? username(String? value) {
    final v = value?.trim().toLowerCase() ?? '';
    if (v.isEmpty) return 'Please choose a username.';
    if (!_username.hasMatch(v)) {
      return 'Use 3 to 24 lowercase letters, numbers or underscores.';
    }
    return null;
  }

  static String? displayName(String? value) {
    final v = value?.trim() ?? '';
    if (v.isEmpty) return 'Please enter a name.';
    if (v.length > 50) return 'Use 50 characters or fewer.';
    if (_control.hasMatch(v)) return 'Please remove the special characters.';
    return null;
  }

  /// A starting username from a display name ("Ana Beats" -> "ana_beats").
  static String suggestUsername(String displayName) {
    final base = displayName
        .trim()
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9]+'), '_')
        .replaceAll(RegExp(r'^_+|_+$'), '');
    if (base.length >= 3) return base.length > 24 ? base.substring(0, 24) : base;
    return 'listener';
  }
}
