// Account settings: personal information, password and security, connected
// devices, privacy and data, and deleting the account.

import 'dart:convert';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:moneybeats/core/constants/layout.dart';
import 'package:moneybeats/core/providers.dart';
import 'package:moneybeats/core/theme/app_colors.dart';
import 'package:moneybeats/features/account/account_controller.dart';
import 'package:moneybeats/features/account/account_validation.dart';
import 'package:moneybeats/features/account/account_widgets.dart';
import 'package:moneybeats/features/account/auth_screens.dart';
import 'package:moneybeats/services/cloud/cloud_models.dart';

class _SettingsPage extends ConsumerWidget {
  const _SettingsPage({required this.title, required this.children});

  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    listenForAccountNotices(context, ref);
    return Scaffold(
      appBar: AppBar(title: Text(title)),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 640),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.gutter,
                AppSpacing.md,
                AppSpacing.gutter,
                AppSpacing.xxl * 2,
              ),
              children: children,
            ),
          ),
        ),
      ),
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(
      AppSpacing.xs,
      AppSpacing.xl,
      AppSpacing.xs,
      AppSpacing.sm,
    ),
    child: Text(text, style: Theme.of(context).textTheme.titleMedium),
  );
}

String _date(DateTime? d) {
  if (d == null) return 'Unknown';
  const months = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];
  final l = d.toLocal();
  return '${months[l.month - 1]} ${l.day}, ${l.year}';
}

String _ago(DateTime d) {
  final diff = DateTime.now().difference(d);
  if (diff.inMinutes < 2) return 'just now';
  if (diff.inHours < 1) return '${diff.inMinutes} minutes ago';
  if (diff.inDays < 1) {
    return '${diff.inHours} ${diff.inHours == 1 ? 'hour' : 'hours'} ago';
  }
  if (diff.inDays < 30) {
    return '${diff.inDays} ${diff.inDays == 1 ? 'day' : 'days'} ago';
  }
  return 'on ${_date(d)}';
}

// --------------------------------------------------- personal information

class PersonalInfoScreen extends ConsumerStatefulWidget {
  const PersonalInfoScreen({super.key});

  @override
  ConsumerState<PersonalInfoScreen> createState() => _PersonalInfoScreenState();
}

class _PersonalInfoScreenState extends ConsumerState<PersonalInfoScreen> {
  final _form = GlobalKey<FormState>();
  late final _name = TextEditingController(
    text: ref.read(accountControllerProvider).profile?.displayName ?? '',
  );
  late final _username = TextEditingController(
    text: ref.read(accountControllerProvider).profile?.username ?? '',
  );

  @override
  void dispose() {
    _name.dispose();
    _username.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!(_form.currentState?.validate() ?? false)) return;
    final profile = ref.read(accountControllerProvider).profile;
    final name = _name.text.trim();
    final username = _username.text.trim().toLowerCase();
    await ref
        .read(accountControllerProvider.notifier)
        .updateProfile(
          displayName: name == profile?.displayName ? null : name,
          username: username == profile?.username ? null : username,
        );
  }

  Future<void> _pickPicture() async {
    final files = await FilePicker.pickFiles(
      dialogTitle: 'Choose a profile picture',
      type: FileType.custom,
      allowedExtensions: const ['png', 'jpg', 'jpeg', 'webp'],
    );
    if (files.isEmpty) return;
    final file = files.first;
    // Read at most just over the 2 MB limit; the upload says if it's too big.
    final bytes = BytesBuilder(copy: false);
    await for (final chunk in file.readAsByteStream()) {
      bytes.add(chunk);
      if (bytes.length > 2 * 1024 * 1024 + 1) break;
    }
    final name = file.name;
    final extension = name.contains('.') ? name.split('.').last : '';
    await ref
        .read(accountControllerProvider.notifier)
        .setAvatar(bytes.takeBytes(), extension);
  }

  Future<void> _changeEmail() async {
    final controller = TextEditingController();
    final email = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Change email'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text(
              'We\'ll send a confirmation link to both your current and your '
              'new address. The change happens once both are confirmed.',
            ),
            const SizedBox(height: AppSpacing.md),
            TextField(
              controller: controller,
              keyboardType: TextInputType.emailAddress,
              decoration: const InputDecoration(labelText: 'New email'),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () {
              if (AccountValidation.email(controller.text) == null) {
                Navigator.pop(context, controller.text.trim());
              }
            },
            child: const Text('Send links'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (email != null) {
      await ref.read(accountControllerProvider.notifier).changeEmail(email);
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(accountControllerProvider);
    final theme = Theme.of(context);
    return _SettingsPage(
      title: 'Personal information',
      children: [
        const AccountErrorMessage(),
        Center(
          child: Column(
            children: [
              const AccountAvatar(size: 96),
              const SizedBox(height: AppSpacing.md),
              Wrap(
                spacing: AppSpacing.sm,
                children: [
                  OutlinedButton.icon(
                    onPressed: state.busy ? null : _pickPicture,
                    icon: const Icon(Icons.photo_camera_outlined),
                    label: const Text('Change picture'),
                  ),
                  if (state.profile?.avatarPath != null)
                    TextButton(
                      onPressed: state.busy
                          ? null
                          : () => ref
                                .read(accountControllerProvider.notifier)
                                .removeAvatar(),
                      child: const Text('Remove'),
                    ),
                ],
              ),
              Text(
                'PNG, JPEG or WebP, up to 2 MB. Only you can see it.',
                style: theme.textTheme.bodySmall,
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.xl),
        Form(
          key: _form,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              AccountField(
                label: 'Display name',
                controller: _name,
                validator: AccountValidation.displayName,
              ),
              AccountField(
                label: 'Username',
                controller: _username,
                prefixText: '@',
                validator: AccountValidation.username,
                helper: 'Lowercase letters, numbers and underscores.',
                textInputAction: TextInputAction.done,
                onSubmitted: (_) => _save(),
              ),
            ],
          ),
        ),
        AccountButton(
          label: 'Save changes',
          busy: state.busy,
          onPressed: _save,
        ),
        const _SectionTitle('Account'),
        AccountPanel(
          padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
          child: Column(
            children: [
              AccountTile(
                icon: Icons.alternate_email_rounded,
                title: 'Email',
                subtitle:
                    '${state.user?.email ?? ''}\n'
                    '${(state.user?.emailConfirmed ?? false) ? 'Verified' : 'Not confirmed yet'}',
                trailing: TextButton(
                  onPressed: state.busy ? null : _changeEmail,
                  child: const Text('Change'),
                ),
              ),
              AccountTile(
                icon: Icons.event_outlined,
                title: 'Member since',
                subtitle: _date(
                  state.profile?.createdAt ?? state.user?.createdAt,
                ),
              ),
              const AccountTile(
                icon: Icons.check_circle_outline_rounded,
                title: 'Account status',
                subtitle: 'Active',
              ),
            ],
          ),
        ),
      ],
    );
  }
}

// --------------------------------------------------- password and security

class PasswordSecurityScreen extends ConsumerStatefulWidget {
  const PasswordSecurityScreen({super.key});

  @override
  ConsumerState<PasswordSecurityScreen> createState() =>
      _PasswordSecurityScreenState();
}

class _PasswordSecurityScreenState
    extends ConsumerState<PasswordSecurityScreen> {
  final _form = GlobalKey<FormState>();
  final _current = TextEditingController();
  final _next = TextEditingController();
  final _confirm = TextEditingController();

  @override
  void dispose() {
    _current.dispose();
    _next.dispose();
    _confirm.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!(_form.currentState?.validate() ?? false)) return;
    final ok = await ref
        .read(accountControllerProvider.notifier)
        .changePassword(
          currentPassword: _current.text,
          newPassword: _next.text,
        );
    if (ok) {
      _current.clear();
      _next.clear();
      _confirm.clear();
    }
  }

  @override
  Widget build(BuildContext context) {
    final busy = ref.watch(accountControllerProvider.select((s) => s.busy));
    return _SettingsPage(
      title: 'Password and security',
      children: [
        const AccountErrorMessage(),
        const _SectionTitle('Change password'),
        Form(
          key: _form,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              AccountField(
                label: 'Current password',
                controller: _current,
                password: true,
                validator: AccountValidation.existingPassword,
                autofillHints: const [AutofillHints.password],
              ),
              AccountField(
                label: 'New password',
                controller: _next,
                password: true,
                validator: AccountValidation.password,
                helper: 'At least 8 characters, with letters and numbers.',
                autofillHints: const [AutofillHints.newPassword],
              ),
              AccountField(
                label: 'Confirm new password',
                controller: _confirm,
                password: true,
                validator: (v) => AccountValidation.confirmation(v, _next.text),
                textInputAction: TextInputAction.done,
                onSubmitted: (_) => _save(),
              ),
            ],
          ),
        ),
        AccountButton(label: 'Change password', busy: busy, onPressed: _save),
        const _SectionTitle('Signing in'),
        const AccountPanel(
          padding: EdgeInsets.symmetric(vertical: AppSpacing.sm),
          child: Column(
            children: [
              AccountTile(
                icon: Icons.mail_outline_rounded,
                title: 'Email and password',
                subtitle: 'How you sign in today',
              ),
              AccountTile(
                icon: Icons.g_mobiledata_rounded,
                title: 'Google and Apple sign-in',
                subtitle: 'Coming in a future update',
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.md),
        Text(
          'Your password is never stored on this device. Your sign-in is kept '
          'in the system\'s secure storage, and you can end it on any device '
          'from Connected devices.',
          style: Theme.of(context).textTheme.bodySmall,
        ),
      ],
    );
  }
}

// -------------------------------------------------------- connected devices

class ConnectedDevicesScreen extends ConsumerWidget {
  const ConnectedDevicesScreen({super.key});

  IconData _icon(String platform) => switch (platform) {
    'android' || 'ios' => Icons.smartphone_rounded,
    'web' => Icons.language_rounded,
    _ => Icons.computer_rounded,
  };

  Future<void> _remove(
    BuildContext context,
    WidgetRef ref,
    CloudDevice d,
  ) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Remove ${d.deviceName}?'),
        content: const Text(
          'It stops syncing right away and its sign-in ends, so it will need '
          'your password to connect again. Its music stays on that device.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Keep it'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Remove'),
          ),
        ],
      ),
    );
    if (ok == true) {
      await ref
          .read(accountControllerProvider.notifier)
          .revokeDevice(d.deviceId);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final devices = ref.watch(connectedDevicesProvider);
    final current = ref.watch(currentDeviceIdProvider).value;
    final theme = Theme.of(context);
    return _SettingsPage(
      title: 'Connected devices',
      children: [
        const AccountErrorMessage(),
        Text(
          'Every device where you\'re signed in to MoneyBeats. Remove any you '
          'don\'t recognise or don\'t use any more.',
          style: theme.textTheme.bodyMedium,
        ),
        const SizedBox(height: AppSpacing.lg),
        devices.when(
          loading: () => const Padding(
            padding: EdgeInsets.all(AppSpacing.xl),
            child: Center(child: CircularProgressIndicator()),
          ),
          error: (e, _) => AccountMessage(
            e is CloudFailure ? e.message : CloudFailureCode.unknown.message,
          ),
          data: (list) => Column(
            children: [
              for (final d in list)
                Padding(
                  padding: const EdgeInsets.only(bottom: AppSpacing.sm),
                  child: AccountPanel(
                    padding: const EdgeInsets.all(AppSpacing.md),
                    child: Row(
                      children: [
                        Icon(
                          _icon(d.platform),
                          color: d.isRevoked
                              ? AppColors.textMuted
                              : AppColors.ice,
                        ),
                        const SizedBox(width: AppSpacing.md),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Flexible(
                                    child: Text(
                                      d.deviceName,
                                      overflow: TextOverflow.ellipsis,
                                      style: theme.textTheme.titleSmall
                                          ?.copyWith(
                                            color: AppColors.textPrimary,
                                          ),
                                    ),
                                  ),
                                  if (d.deviceId == current) ...[
                                    const SizedBox(width: AppSpacing.sm),
                                    const _Chip('This device'),
                                  ],
                                  if (d.isRevoked) ...[
                                    const SizedBox(width: AppSpacing.sm),
                                    const _Chip('Removed', muted: true),
                                  ],
                                ],
                              ),
                              const SizedBox(height: 2),
                              Text(
                                'First connected ${_date(d.firstSeenAt)} · '
                                'Active ${_ago(d.lastSeenAt)}',
                                style: theme.textTheme.bodySmall,
                              ),
                            ],
                          ),
                        ),
                        if (!d.isRevoked && d.deviceId != current)
                          TextButton(
                            onPressed: () => _remove(context, ref, d),
                            child: const Text('Remove'),
                          ),
                      ],
                    ),
                  ),
                ),
              if (list.isEmpty)
                const AccountMessage(
                  'This device will appear here after its first sync.',
                  positive: true,
                ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.md),
        Text(
          'A removed device can\'t sync or renew its sign-in. Anything it has '
          'already downloaded stays on it.',
          style: theme.textTheme.bodySmall,
        ),
      ],
    );
  }
}

class _Chip extends StatelessWidget {
  const _Chip(this.text, {this.muted = false});

  final String text;
  final bool muted;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
    decoration: BoxDecoration(
      color: (muted ? AppColors.textMuted : AppColors.primary).withValues(
        alpha: 0.18,
      ),
      borderRadius: BorderRadius.circular(20),
    ),
    child: Text(
      text,
      style: TextStyle(
        fontSize: 11,
        color: muted ? AppColors.textSecondary : AppColors.ice,
      ),
    ),
  );
}

// ---------------------------------------------------------- privacy & data

class PrivacyDataScreen extends ConsumerWidget {
  const PrivacyDataScreen({super.key});

  Future<void> _export(BuildContext context, WidgetRef ref) async {
    final data = await ref
        .read(accountControllerProvider.notifier)
        .exportData();
    if (data == null) return;
    final bytes = utf8.encode(const JsonEncoder.withIndent('  ').convert(data));
    await FilePicker.saveFile(
      fileName: 'moneybeats-export.json',
      bytes: bytes,
      mimeType: 'application/json',
      dialogTitle: 'Save your MoneyBeats data',
    );
  }

  Future<void> _clearCloudHistory(BuildContext context, WidgetRef ref) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Remove your cloud listening history?'),
        content: const Text(
          'Your listening history is removed from your account. Older '
          'sessions won\'t be uploaded again from any device. Your stats on '
          'this device stay as they are.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Keep it'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Remove'),
          ),
        ],
      ),
    );
    if (ok == true) {
      await ref
          .read(accountControllerProvider.notifier)
          .clearCloudListeningHistory();
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(accountControllerProvider);
    final controller = ref.read(accountControllerProvider.notifier);
    final activity = ref.watch(listeningActivityServiceProvider);
    final theme = Theme.of(context);
    final signedIn = state.isSignedIn;

    return _SettingsPage(
      title: 'Privacy and data',
      children: [
        const AccountErrorMessage(),
        AccountPanel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('What MoneyBeats keeps', style: theme.textTheme.titleSmall),
              const SizedBox(height: AppSpacing.sm),
              Text(
                'Your music files never leave your device. With an account, '
                'the cloud keeps your email, profile, preferences, connected '
                'devices, synced presets and playlists (song names only), and '
                'listening summaries: when a song played and for how long. '
                'MoneyBeats measures playback, not attention, and never uses '
                'your microphone, camera, location or contacts.',
                style: theme.textTheme.bodyMedium,
              ),
            ],
          ),
        ),
        const _SectionTitle('Cloud sync'),
        SwitchListTile(
          value: signedIn && state.cloudSyncEnabled,
          onChanged: signedIn && !state.busy ? controller.setCloudSync : null,
          title: const Text('Sync with my account'),
          subtitle: Text(
            signedIn
                ? 'Presets, playlists and listening summaries.'
                : 'Sign in to sync across your devices.',
          ),
        ),
        SwitchListTile(
          value: signedIn && state.listeningSyncEnabled,
          onChanged: signedIn && state.cloudSyncEnabled && !state.busy
              ? controller.setListeningSync
              : null,
          title: const Text('Back up listening history'),
          subtitle: const Text(
            'Upload finished listening sessions. Turn this off to keep them '
            'on this device only.',
          ),
        ),
        const _SectionTitle('On this device'),
        SwitchListTile(
          value: activity.historyEnabled,
          onChanged: (on) async {
            await activity.setHistoryEnabled(on);
            ref.invalidate(listeningActivityServiceProvider);
          },
          title: const Text('Record listening history'),
          subtitle: const Text(
            'Powers your Activity stats. When it\'s off, nothing new is '
            'recorded at all.',
          ),
        ),
        if (signedIn) ...[
          const _SectionTitle('Research'),
          SwitchListTile(
            value: state.researchConsent,
            onChanged: state.busy ? null : controller.setResearchConsent,
            title: const Text('Help improve MoneyBeats'),
            subtitle: const Text(
              'Optional. Lets us study anonymous, combined listening trends. '
              'You can change your mind any time.',
            ),
          ),
          const _SectionTitle('Your data'),
          AccountPanel(
            padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
            child: Column(
              children: [
                AccountTile(
                  icon: Icons.download_rounded,
                  title: 'Download my data',
                  subtitle: 'Everything your account holds, as a file.',
                  onTap: state.busy ? null : () => _export(context, ref),
                ),
                AccountTile(
                  icon: Icons.cloud_off_rounded,
                  title: 'Remove my cloud listening history',
                  onTap: state.busy
                      ? null
                      : () => _clearCloudHistory(context, ref),
                ),
                if (state.profile?.avatarPath != null)
                  AccountTile(
                    icon: Icons.hide_image_outlined,
                    title: 'Remove my profile picture',
                    onTap: state.busy ? null : controller.removeAvatar,
                  ),
                AccountTile(
                  icon: Icons.delete_forever_outlined,
                  title: 'Delete my account',
                  destructive: true,
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => const DeleteAccountScreen(),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ] else if (state.isAvailable) ...[
          const SizedBox(height: AppSpacing.lg),
          OutlinedButton(
            onPressed: () => openAuthFlow(context, signIn: true),
            child: const Text('Sign in to manage your account data'),
          ),
        ],
        const SizedBox(height: AppSpacing.lg),
        Text(
          'You can also delete your account from the MoneyBeats web app: sign '
          'in, open Profile, then Privacy and data.',
          style: theme.textTheme.bodySmall,
        ),
      ],
    );
  }
}

// ----------------------------------------------------------- delete account

class DeleteAccountScreen extends ConsumerStatefulWidget {
  const DeleteAccountScreen({super.key});

  @override
  ConsumerState<DeleteAccountScreen> createState() =>
      _DeleteAccountScreenState();
}

class _DeleteAccountScreenState extends ConsumerState<DeleteAccountScreen> {
  final _password = TextEditingController();
  final _form = GlobalKey<FormState>();
  bool _keepMusic = true;
  bool _understood = false;

  @override
  void dispose() {
    _password.dispose();
    super.dispose();
  }

  Future<void> _delete() async {
    if (!(_form.currentState?.validate() ?? false) || !_understood) return;
    final ok = await ref
        .read(accountControllerProvider.notifier)
        .deleteAccount(password: _password.text, keepLocalMusic: _keepMusic);
    if (ok && mounted) {
      Navigator.of(context).popUntil((r) => r.isFirst);
    }
  }

  @override
  Widget build(BuildContext context) {
    final busy = ref.watch(accountControllerProvider.select((s) => s.busy));
    final theme = Theme.of(context);
    return _SettingsPage(
      title: 'Delete account',
      children: [
        const AccountErrorMessage(),
        Text(
          'Deleting your account permanently removes everything it holds in '
          'the cloud: your profile, picture, preferences, devices, synced '
          'presets and playlists, and listening history. This can\'t be '
          'undone.',
          style: theme.textTheme.bodyLarge,
        ),
        const _SectionTitle('This device'),
        RadioGroup<bool>(
          groupValue: _keepMusic,
          onChanged: (v) => setState(() => _keepMusic = v ?? true),
          child: const Column(
            children: [
              RadioListTile<bool>(
                value: true,
                title: Text('Keep my music here'),
                subtitle: Text(
                  'Your songs, playlists, presets and stats stay on this '
                  'device and keep working offline.',
                ),
              ),
              RadioListTile<bool>(
                value: false,
                title: Text('Remove my music from this device too'),
                subtitle: Text(
                  'Imported songs, playlists, presets and listening history '
                  'on this device are deleted as well.',
                ),
              ),
            ],
          ),
        ),
        const _SectionTitle('Confirm it\'s you'),
        Form(
          key: _form,
          child: AccountField(
            label: 'Password',
            controller: _password,
            password: true,
            validator: AccountValidation.existingPassword,
            textInputAction: TextInputAction.done,
          ),
        ),
        CheckboxListTile(
          value: _understood,
          onChanged: (v) => setState(() => _understood = v ?? false),
          title: const Text('I understand this can\'t be undone'),
          controlAffinity: ListTileControlAffinity.leading,
        ),
        const SizedBox(height: AppSpacing.md),
        SizedBox(
          height: 52,
          child: FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AppColors.danger),
            onPressed: busy || !_understood ? null : _delete,
            child: busy
                ? const SizedBox(
                    width: 22,
                    height: 22,
                    child: CircularProgressIndicator(strokeWidth: 2.4),
                  )
                : const Text('Delete my account'),
          ),
        ),
      ],
    );
  }
}
