// The sign-in flow: welcome, create an account, check your inbox, sign in,
// forgot password and choose a new password. Every screen keeps music
// playing and can be left at any time; an account is always optional.

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:moneybeats/core/constants/layout.dart';
import 'package:moneybeats/core/theme/app_colors.dart';
import 'package:moneybeats/features/account/account_controller.dart';
import 'package:moneybeats/features/account/account_validation.dart';
import 'package:moneybeats/features/account/account_widgets.dart';
import 'package:moneybeats/services/cloud/cloud_models.dart';

/// Opens the sign-in flow on top of everything (music keeps playing).
Future<void> openAuthFlow(BuildContext context, {bool signIn = false}) {
  return Navigator.of(context, rootNavigator: true).push(
    authRoute(
      signIn ? const LoginScreen() : const WelcomeScreen(),
      signIn ? 'auth/login' : 'auth/welcome',
    ),
  );
}

MaterialPageRoute<void> authRoute(Widget screen, String name) =>
    MaterialPageRoute<void>(
      builder: (_) => screen,
      settings: RouteSettings(name: name),
    );

/// Leaves the sign-in flow, back to where it was opened from.
void closeAuthFlow(BuildContext context) {
  Navigator.of(
    context,
    rootNavigator: true,
  ).popUntil((route) => !(route.settings.name?.startsWith('auth/') ?? false));
}

mixin _ClearsErrors<T extends ConsumerStatefulWidget> on ConsumerState<T> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) ref.read(accountControllerProvider.notifier).clearError();
    });
  }
}

// ------------------------------------------------------------- welcome

class WelcomeScreen extends ConsumerWidget {
  const WelcomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    return AuthScaffold(
      title: 'Your music, everywhere you are',
      subtitle:
          'A free MoneyBeats account keeps your sound presets, playlists and '
          'listening stats in step across your devices. Your songs always '
          'stay on your own device.',
      children: [
        const _Perk(
          icon: Icons.sync_rounded,
          text: 'Presets and playlists on all your devices',
        ),
        const _Perk(
          icon: Icons.insights_rounded,
          text: 'Listening stats backed up safely',
        ),
        const _Perk(
          icon: Icons.lock_outline_rounded,
          text: 'Private by default: only you can see your records',
        ),
        const SizedBox(height: AppSpacing.xl),
        AccountButton(
          label: 'Create account',
          onPressed: () =>
              Navigator.of(context)
                  .push(authRoute(const RegisterScreen(), 'auth/register')),
        ),
        const SizedBox(height: AppSpacing.md),
        SizedBox(
          height: 52,
          child: OutlinedButton(
            onPressed: () =>
                Navigator.of(context)
                    .push(authRoute(const LoginScreen(), 'auth/login')),
            style: OutlinedButton.styleFrom(
              side: const BorderSide(color: AppColors.outline),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(AppRadius.md),
              ),
            ),
            child: const Text(
              'Sign in',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
            ),
          ),
        ),
        const SizedBox(height: AppSpacing.md),
        TextButton(
          onPressed: () => closeAuthFlow(context),
          child: const Text('Keep listening without an account'),
        ),
        const SizedBox(height: AppSpacing.sm),
        Text(
          'Playing, importing, the Studio and your stats all work without '
          'an account.',
          textAlign: TextAlign.center,
          style: theme.textTheme.bodySmall,
        ),
      ],
    );
  }
}

class _Perk extends StatelessWidget {
  const _Perk({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
      child: Row(
        children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: AppColors.primary.withValues(alpha: 0.15),
              borderRadius: BorderRadius.circular(AppRadius.sm),
            ),
            child: Icon(icon, color: AppColors.ice, size: 20),
          ),
          const SizedBox(width: AppSpacing.md),
          Expanded(child: Text(text)),
        ],
      ),
    );
  }
}

// ------------------------------------------------------------ register

class RegisterScreen extends ConsumerStatefulWidget {
  const RegisterScreen({super.key});

  @override
  ConsumerState<RegisterScreen> createState() => _RegisterScreenState();
}

class _RegisterScreenState extends ConsumerState<RegisterScreen>
    with _ClearsErrors {
  final _form = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _username = TextEditingController();
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _confirm = TextEditingController();
  bool _usernameEdited = false;

  @override
  void initState() {
    super.initState();
    _name.addListener(() {
      if (!_usernameEdited && _name.text.trim().isNotEmpty) {
        _username.text = AccountValidation.suggestUsername(_name.text);
      }
    });
  }

  @override
  void dispose() {
    for (final c in [_name, _username, _email, _password, _confirm]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _submit() async {
    if (!(_form.currentState?.validate() ?? false)) return;
    final controller = ref.read(accountControllerProvider.notifier);
    final ok = await controller.register(
      email: _email.text,
      password: _password.text,
      displayName: _name.text,
      username: _username.text,
    );
    if (!ok || !mounted) return;
    if (ref.read(accountControllerProvider).isSignedIn) {
      closeAuthFlow(context);
    } else {
      await Navigator.of(context)
          .pushReplacement(authRoute(const VerifyEmailScreen(), 'auth/verify'));
    }
  }

  @override
  Widget build(BuildContext context) {
    final busy = ref.watch(accountControllerProvider.select((s) => s.busy));
    return AuthScaffold(
      title: 'Create your account',
      subtitle: 'It only takes a moment.',
      children: [
        const AccountErrorMessage(),
        Form(
          key: _form,
          child: AutofillGroup(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                AccountField(
                  label: 'Your name',
                  controller: _name,
                  validator: AccountValidation.displayName,
                  autofillHints: const [AutofillHints.name],
                ),
                Focus(
                  onFocusChange: (focused) {
                    if (focused) _usernameEdited = true;
                  },
                  child: AccountField(
                    label: 'Username',
                    controller: _username,
                    prefixText: '@',
                    validator: AccountValidation.username,
                    helper: 'Lowercase letters, numbers and underscores.',
                    autofillHints: const [AutofillHints.newUsername],
                  ),
                ),
                AccountField(
                  label: 'Email',
                  controller: _email,
                  validator: AccountValidation.email,
                  keyboardType: TextInputType.emailAddress,
                  autofillHints: const [AutofillHints.email],
                ),
                AccountField(
                  label: 'Password',
                  controller: _password,
                  password: true,
                  validator: AccountValidation.password,
                  helper: 'At least 8 characters, with letters and numbers.',
                  autofillHints: const [AutofillHints.newPassword],
                ),
                AccountField(
                  label: 'Confirm password',
                  controller: _confirm,
                  password: true,
                  validator: (v) =>
                      AccountValidation.confirmation(v, _password.text),
                  textInputAction: TextInputAction.done,
                  onSubmitted: (_) => _submit(),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: AppSpacing.sm),
        AccountButton(label: 'Create account', busy: busy, onPressed: _submit),
        const SizedBox(height: AppSpacing.md),
        TextButton(
          onPressed: () => Navigator.of(context)
              .pushReplacement(authRoute(const LoginScreen(), 'auth/login')),
          child: const Text('Already have an account? Sign in'),
        ),
      ],
    );
  }
}

// -------------------------------------------------------- verify email

class VerifyEmailScreen extends ConsumerWidget {
  const VerifyEmailScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    listenForAccountNotices(context, ref);
    // Opening the link on this device signs in: finish the flow.
    ref.listen(accountControllerProvider.select((s) => s.isSignedIn), (
      _,
      signedIn,
    ) {
      if (signedIn) closeAuthFlow(context);
    });
    final state = ref.watch(accountControllerProvider);
    final email = state.pendingConfirmationEmail ?? 'your email';
    return AuthScaffold(
      title: 'Check your inbox',
      subtitle:
          'We sent a confirmation link to $email. Open it to finish creating '
          'your account. It can take a minute to arrive.',
      children: [
        const Center(
          child: Icon(
            Icons.mark_email_unread_outlined,
            size: 56,
            color: AppColors.ice,
          ),
        ),
        const SizedBox(height: AppSpacing.xl),
        const AccountErrorMessage(),
        AccountButton(
          label: "I've confirmed, sign me in",
          onPressed: () => Navigator.of(context).pushReplacement(
            authRoute(
              LoginScreen(initialEmail: state.pendingConfirmationEmail),
              'auth/login',
            ),
          ),
        ),
        const SizedBox(height: AppSpacing.md),
        OutlinedButton.icon(
          onPressed: state.busy
              ? null
              : () => ref
                    .read(accountControllerProvider.notifier)
                    .resendConfirmation(),
          icon: const Icon(Icons.refresh_rounded),
          label: const Text('Send the link again'),
        ),
        const SizedBox(height: AppSpacing.sm),
        TextButton(
          onPressed: () {
            ref
                .read(accountControllerProvider.notifier)
                .forgetPendingConfirmation();
            Navigator.of(context).pushReplacement(
              authRoute(const RegisterScreen(), 'auth/register'),
            );
          },
          child: const Text('Use a different email'),
        ),
      ],
    );
  }
}

// --------------------------------------------------------------- login

class LoginScreen extends ConsumerStatefulWidget {
  const LoginScreen({super.key, this.initialEmail});

  final String? initialEmail;

  @override
  ConsumerState<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends ConsumerState<LoginScreen> with _ClearsErrors {
  final _form = GlobalKey<FormState>();
  late final _email = TextEditingController(text: widget.initialEmail ?? '');
  final _password = TextEditingController();

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!(_form.currentState?.validate() ?? false)) return;
    TextInput.finishAutofillContext();
    final ok = await ref
        .read(accountControllerProvider.notifier)
        .signIn(email: _email.text, password: _password.text);
    if (ok && mounted) closeAuthFlow(context);
  }

  @override
  Widget build(BuildContext context) {
    listenForAccountNotices(context, ref);
    final state = ref.watch(accountControllerProvider);
    final unconfirmed = state.error?.code == CloudFailureCode.emailNotConfirmed;
    return AuthScaffold(
      title: 'Welcome back',
      subtitle: 'Sign in to sync your music life.',
      children: [
        const AccountErrorMessage(),
        if (unconfirmed)
          Padding(
            padding: const EdgeInsets.only(bottom: AppSpacing.md),
            child: OutlinedButton.icon(
              onPressed: state.busy
                  ? null
                  : () => ref
                        .read(accountControllerProvider.notifier)
                        .resendConfirmation(_email.text),
              icon: const Icon(Icons.mark_email_unread_outlined),
              label: const Text('Send a new confirmation link'),
            ),
          ),
        Form(
          key: _form,
          child: AutofillGroup(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                AccountField(
                  label: 'Email',
                  controller: _email,
                  validator: AccountValidation.email,
                  keyboardType: TextInputType.emailAddress,
                  autofillHints: const [AutofillHints.email],
                ),
                AccountField(
                  label: 'Password',
                  controller: _password,
                  password: true,
                  validator: AccountValidation.existingPassword,
                  autofillHints: const [AutofillHints.password],
                  textInputAction: TextInputAction.done,
                  onSubmitted: (_) => _submit(),
                ),
              ],
            ),
          ),
        ),
        Align(
          alignment: Alignment.centerRight,
          child: TextButton(
            onPressed: () => Navigator.of(context).push(
              authRoute(
                ForgotPasswordScreen(initialEmail: _email.text),
                'auth/forgot',
              ),
            ),
            child: const Text('Forgot password?'),
          ),
        ),
        const SizedBox(height: AppSpacing.sm),
        AccountButton(label: 'Sign in', busy: state.busy, onPressed: _submit),
        const SizedBox(height: AppSpacing.md),
        TextButton(
          onPressed: () => Navigator.of(
            context,
          ).pushReplacement(authRoute(const RegisterScreen(), 'auth/register')),
          child: const Text('New here? Create an account'),
        ),
      ],
    );
  }
}

// ----------------------------------------------------- forgot password

class ForgotPasswordScreen extends ConsumerStatefulWidget {
  const ForgotPasswordScreen({super.key, this.initialEmail = ''});

  final String initialEmail;

  @override
  ConsumerState<ForgotPasswordScreen> createState() =>
      _ForgotPasswordScreenState();
}

class _ForgotPasswordScreenState extends ConsumerState<ForgotPasswordScreen>
    with _ClearsErrors {
  final _form = GlobalKey<FormState>();
  late final _email = TextEditingController(text: widget.initialEmail);
  bool _sent = false;

  @override
  void dispose() {
    _email.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!(_form.currentState?.validate() ?? false)) return;
    final ok = await ref
        .read(accountControllerProvider.notifier)
        .sendPasswordReset(_email.text);
    if (ok && mounted) {
      ref.read(accountControllerProvider.notifier).dismissNotice();
      setState(() => _sent = true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final busy = ref.watch(accountControllerProvider.select((s) => s.busy));
    return AuthScaffold(
      title: 'Reset your password',
      subtitle:
          "Enter your email and we'll send you a link to choose a new "
          'password.',
      children: [
        const AccountErrorMessage(),
        if (_sent)
          const AccountMessage(
            'If that email has an account, a reset link is on its way. Open '
            'it on this device to choose a new password.',
            positive: true,
          ),
        Form(
          key: _form,
          child: AccountField(
            label: 'Email',
            controller: _email,
            validator: AccountValidation.email,
            keyboardType: TextInputType.emailAddress,
            autofillHints: const [AutofillHints.email],
            textInputAction: TextInputAction.done,
            onSubmitted: (_) => _submit(),
          ),
        ),
        const SizedBox(height: AppSpacing.sm),
        AccountButton(
          label: _sent ? 'Send it again' : 'Send reset link',
          busy: busy,
          onPressed: _submit,
        ),
        const SizedBox(height: AppSpacing.md),
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Back to sign in'),
        ),
      ],
    );
  }
}

// ------------------------------------------------------ reset password

/// Shown when someone opens a password-reset link.
class ResetPasswordScreen extends ConsumerStatefulWidget {
  const ResetPasswordScreen({super.key});

  @override
  ConsumerState<ResetPasswordScreen> createState() =>
      _ResetPasswordScreenState();
}

class _ResetPasswordScreenState extends ConsumerState<ResetPasswordScreen>
    with _ClearsErrors {
  final _form = GlobalKey<FormState>();
  final _password = TextEditingController();
  final _confirm = TextEditingController();

  @override
  void dispose() {
    _password.dispose();
    _confirm.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!(_form.currentState?.validate() ?? false)) return;
    final ok = await ref
        .read(accountControllerProvider.notifier)
        .completePasswordReset(_password.text);
    if (ok && mounted) closeAuthFlow(context);
  }

  @override
  Widget build(BuildContext context) {
    final busy = ref.watch(accountControllerProvider.select((s) => s.busy));
    return AuthScaffold(
      title: 'Choose a new password',
      subtitle: "You're nearly there. Pick something you'll remember.",
      children: [
        const AccountErrorMessage(),
        Form(
          key: _form,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              AccountField(
                label: 'New password',
                controller: _password,
                password: true,
                validator: AccountValidation.password,
                helper: 'At least 8 characters, with letters and numbers.',
                autofillHints: const [AutofillHints.newPassword],
              ),
              AccountField(
                label: 'Confirm new password',
                controller: _confirm,
                password: true,
                validator: (v) =>
                    AccountValidation.confirmation(v, _password.text),
                textInputAction: TextInputAction.done,
                onSubmitted: (_) => _submit(),
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.sm),
        AccountButton(label: 'Save password', busy: busy, onPressed: _submit),
      ],
    );
  }
}
