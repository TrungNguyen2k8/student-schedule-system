import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import 'package:student_schedule_app/data/models/passkey_info.dart';
import 'package:student_schedule_app/data/remote/api_client.dart';
import 'package:student_schedule_app/l10n/app_localizations.dart';
import 'package:student_schedule_app/presentation/providers/schedule_provider.dart';
import 'package:student_schedule_app/presentation/widgets/user_avatar.dart';
import 'package:student_schedule_app/services/auth_service.dart';

class AccountProfileScreen extends StatefulWidget {
  final AuthService? authService;

  const AccountProfileScreen({super.key, this.authService});

  @override
  State<AccountProfileScreen> createState() => _AccountProfileScreenState();
}

class _AccountProfileScreenState extends State<AccountProfileScreen> {
  final _formKey = GlobalKey<FormState>();
  final _fullNameController = TextEditingController();

  late String _avatarUrl;
  bool _saving = false;
  bool _pickingAvatar = false;
  bool _generatingCode = false;
  String? _errorMessage;
  String? _webCode;
  int _remainingSeconds = 0;
  Timer? _codeTimer;
  int _devTapCount = 0;
  List<PasskeyInfo> _passkeys = const [];
  bool _loadingPasskeys = false;
  bool _registeringPasskey = false;
  String? _deletingPasskeyId;
  String? _passkeyError;

  @override
  void initState() {
    super.initState();
    final session = context.read<ScheduleProvider>().session;
    _fullNameController.text = session?.fullName ?? '';
    _avatarUrl = session?.avatarUrl ?? '';
    _fullNameController.addListener(_onNameChanged);
    if (widget.authService != null) {
      _loadPasskeys();
    }
  }

  void _onNameChanged() {
    if (mounted) {
      setState(() {});
    }
  }

  @override
  void dispose() {
    _codeTimer?.cancel();
    _fullNameController.removeListener(_onNameChanged);
    _fullNameController.dispose();
    super.dispose();
  }

  String _providerLabel(String? provider, AppLocalizations l10n) {
    switch ((provider ?? '').toLowerCase()) {
      case 'hcmut':
        return l10n.providerHcmut;
      case 'google':
        return l10n.providerGoogle;
      case 'sso':
      default:
        return l10n.providerSso;
    }
  }

  String _formatCountdown(int seconds) {
    final safe = seconds < 0 ? 0 : seconds;
    final mm = (safe ~/ 60).toString().padLeft(2, '0');
    final ss = (safe % 60).toString().padLeft(2, '0');
    return '$mm:$ss';
  }

  Future<void> _openDeveloperServerDialog() async {
    final auth = widget.authService;
    if (auth == null) return;
    final l10n = AppLocalizations.of(context)!;
    final messenger = ScaffoldMessenger.of(context);
    final currentUrl = await auth.resolveServerUrl();
    final isManual = await auth.hasCustomServerOverride();
    if (!mounted) return;

    final tempController = TextEditingController(text: currentUrl);
    final result = await showDialog<({bool reset, String? url})>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(l10n.developerServerSettings),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              isManual
                  ? l10n.customServerModeActive
                  : l10n.autoServerModeActive,
              style: Theme.of(dialogContext).textTheme.bodySmall,
            ),
            const SizedBox(height: 10),
            TextField(
              controller: tempController,
              keyboardType: TextInputType.url,
              decoration: InputDecoration(
                labelText: l10n.serverUrl,
                hintText: 'https://...',
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () =>
                Navigator.of(dialogContext).pop((reset: true, url: null)),
            child: Text(l10n.resetToAuto),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: Text(l10n.cancel),
          ),
          FilledButton(
            onPressed: () =>
                Navigator.of(dialogContext)
                    .pop((reset: false, url: tempController.text.trim())),
            child: Text(l10n.save),
          ),
        ],
      ),
    );
    tempController.dispose();
    if (!mounted || result == null) return;

    if (result.reset) {
      final autoUrl = await auth.resetToAutoServerUrl();
      if (!mounted) return;
      messenger.showSnackBar(
        SnackBar(content: Text('${l10n.autoServerModeActive}: $autoUrl')),
      );
    } else if (result.url != null && result.url!.isNotEmpty) {
      await auth.setServerUrl(result.url!);
      final normalized = await auth.getServerUrl();
      if (!mounted) return;
      messenger.showSnackBar(
        SnackBar(content: Text('${l10n.serverUrl}: $normalized')),
      );
    }
  }

  Future<void> _pickAvatar() async {
    final auth = widget.authService;
    if (auth == null || _pickingAvatar || _saving) return;
    setState(() {
      _pickingAvatar = true;
      _errorMessage = null;
    });
    try {
      final picked = await auth.pickAvatarImage();
      if (!mounted) return;
      if (picked != null && picked.trim().isNotEmpty) {
        setState(() => _avatarUrl = picked.trim());
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => _errorMessage = e.toString());
    } finally {
      if (mounted) {
        setState(() => _pickingAvatar = false);
      }
    }
  }

  void _removeAvatar() {
    if (widget.authService == null || _saving) return;
    setState(() {
      _avatarUrl = '';
      _errorMessage = null;
    });
  }

  Future<void> _saveProfile() async {
    final auth = widget.authService;
    if (auth == null || _saving) return;
    if (!_formKey.currentState!.validate()) return;
    FocusScope.of(context).unfocus();

    final l10n = AppLocalizations.of(context)!;
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    final provider = context.read<ScheduleProvider>();

    setState(() {
      _saving = true;
      _errorMessage = null;
    });

    try {
      final updated = await auth.updateProfile(
        fullName: _fullNameController.text.trim(),
        avatarUrl: _avatarUrl,
      );
      await provider.updateSession(updated);
      if (!mounted) return;
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(l10n.profileUpdated)));
      navigator.pop();
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _errorMessage = e.isNetworkError ? l10n.networkError : e.message;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _errorMessage = e.toString();
      });
    } finally {
      if (mounted) {
        setState(() => _saving = false);
      }
    }
  }

  Future<void> _generateWebCode() async {
    final auth = widget.authService;
    if (auth == null || _generatingCode) return;

    final l10n = AppLocalizations.of(context)!;
    setState(() {
      _generatingCode = true;
      _errorMessage = null;
    });

    try {
      final res = await auth.generateWebLoginCode();
      if (!mounted) return;
      _codeTimer?.cancel();
      setState(() {
        _webCode = res.code;
        _remainingSeconds = res.expiresInSeconds;
      });
      if (res.expiresInSeconds > 0) {
        _codeTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
          if (!mounted) {
            timer.cancel();
            return;
          }
          if (_remainingSeconds <= 1) {
            timer.cancel();
            setState(() => _remainingSeconds = 0);
          } else {
            setState(() => _remainingSeconds -= 1);
          }
        });
      }
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _errorMessage = e.isNetworkError ? l10n.networkError : e.message;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _errorMessage = e.toString();
      });
    } finally {
      if (mounted) {
        setState(() => _generatingCode = false);
      }
    }
  }

  Future<void> _copyWebCode() async {
    final code = _webCode;
    if (code == null || code.isEmpty) return;
    final l10n = AppLocalizations.of(context)!;
    final messenger = ScaffoldMessenger.of(context);
    await Clipboard.setData(ClipboardData(text: code));
    if (!mounted) return;
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(l10n.copiedToClipboard)));
  }

  Future<void> _loadPasskeys() async {
    final auth = widget.authService;
    if (auth == null) return;
    setState(() {
      _loadingPasskeys = true;
      _passkeyError = null;
    });

    try {
      final list = await auth.listPasskeys();
      if (!mounted) return;
      setState(() {
        _passkeys = list;
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      final l10n = AppLocalizations.of(context);
      setState(() {
        _passkeyError = e.isNetworkError
            ? (l10n?.networkError ?? e.message)
            : e.message;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _passkeyError = e.toString().replaceFirst('Exception: ', '').trim();
      });
    } finally {
      if (mounted) {
        setState(() => _loadingPasskeys = false);
      }
    }
  }

  Future<void> _registerPasskey() async {
    final auth = widget.authService;
    if (auth == null || _registeringPasskey || _deletingPasskeyId != null) {
      return;
    }
    final l10n = AppLocalizations.of(context)!;
    final messenger = ScaffoldMessenger.of(context);

    setState(() {
      _registeringPasskey = true;
      _passkeyError = null;
    });

    try {
      await auth.registerPasskey(deviceName: 'Android');
      if (!mounted) return;
      await _loadPasskeys();
      if (!mounted) return;
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(l10n.passkeyAddedSuccess)));
    } on ApiException catch (e) {
      if (!mounted) return;
      if (e.message == 'PASSKEY_CANCELLED') {
        return;
      }
      setState(() {
        _passkeyError = e.isNetworkError
            ? l10n.networkError
            : l10n.passkeyFailed(e.message);
      });
    } catch (e) {
      if (!mounted) return;
      final msg = e.toString().replaceFirst('Exception: ', '').trim();
      setState(() {
        _passkeyError = l10n.passkeyFailed(msg);
      });
    } finally {
      if (mounted) {
        setState(() => _registeringPasskey = false);
      }
    }
  }

  Future<void> _confirmDeletePasskey(PasskeyInfo passkey) async {
    final auth = widget.authService;
    if (auth == null || _deletingPasskeyId != null || _registeringPasskey) {
      return;
    }
    final l10n = AppLocalizations.of(context)!;
    final messenger = ScaffoldMessenger.of(context);

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        final dialogScheme = Theme.of(dialogContext).colorScheme;
        return AlertDialog(
          key: const Key('passkey_delete_confirm_dialog'),
          title: Text(l10n.areYouSure),
          content: Text(l10n.passkeyDeleteConfirm),
          actions: [
            TextButton(
              key: const Key('passkey_delete_cancel'),
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: Text(l10n.cancel),
            ),
            FilledButton(
              key: const Key('passkey_delete_confirm'),
              style: FilledButton.styleFrom(
                backgroundColor: dialogScheme.error,
                foregroundColor: dialogScheme.onError,
              ),
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: Text(l10n.delete),
            ),
          ],
        );
      },
    );
    if (confirmed != true || !mounted) return;

    setState(() {
      _deletingPasskeyId = passkey.id;
      _passkeyError = null;
    });

    try {
      await auth.deletePasskey(passkey.id);
      if (!mounted) return;
      await _loadPasskeys();
      if (!mounted) return;
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(l10n.passkeyDeletedSuccess)));
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _passkeyError = e.isNetworkError ? l10n.networkError : e.message;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _passkeyError = e.toString().replaceFirst('Exception: ', '').trim();
      });
    } finally {
      if (mounted) {
        setState(() => _deletingPasskeyId = null);
      }
    }
  }

  String _formatPasskeyDate(DateTime dt) {
    final local = dt.toLocal();
    final d = local.day.toString().padLeft(2, '0');
    final m = local.month.toString().padLeft(2, '0');
    final y = local.year.toString();
    return '$d/$m/$y';
  }

  String _passkeySubtitle(PasskeyInfo passkey) {
    final parts = <String>[];
    if (passkey.createdAt != null) {
      parts.add(_formatPasskeyDate(passkey.createdAt!));
    }
    if (passkey.lastUsedAt != null) {
      parts.add(_formatPasskeyDate(passkey.lastUsedAt!));
    }
    if (parts.isEmpty) {
      return passkey.deviceType;
    }
    return parts.join(' • ');
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final session = context.watch<ScheduleProvider>().session;
    final canInteract = widget.authService != null;

    final editedName = _fullNameController.text.trim();
    final avatarDisplayName = editedName.isNotEmpty
        ? editedName
        : (session?.displayName ?? l10n.accountTitle);
    final providerLabel = _providerLabel(session?.authProvider, l10n);

    return Scaffold(
      appBar: AppBar(title: Text(l10n.accountProfileTitle)),
      body: SafeArea(
        child: Form(
          key: _formKey,
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                GestureDetector(
                  key: const Key('profile_top_card'),
                  onTap: !canInteract
                      ? null
                      : () {
                          _devTapCount += 1;
                          if (_devTapCount >= 5) {
                            _devTapCount = 0;
                            _openDeveloperServerDialog();
                          }
                        },
                  child: Card(
                    child: Padding(
                      padding: const EdgeInsets.all(20),
                      child: Column(
                        children: [
                          UserAvatar(
                            avatarUrl: _avatarUrl,
                            displayName: avatarDisplayName,
                            radius: 44,
                          ),
                          const SizedBox(height: 12),
                          Text(
                            avatarDisplayName,
                            textAlign: TextAlign.center,
                            style: theme.textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          const SizedBox(height: 6),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              color: scheme.secondaryContainer,
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Text(
                              providerLabel,
                              style: theme.textTheme.labelMedium?.copyWith(
                                color: scheme.onSecondaryContainer,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          const SizedBox(height: 14),
                          Wrap(
                            spacing: 10,
                            runSpacing: 8,
                            alignment: WrapAlignment.center,
                            children: [
                              OutlinedButton.icon(
                                key: const Key('profile_change_avatar_button'),
                                onPressed:
                                    (!canInteract || _pickingAvatar || _saving)
                                    ? null
                                    : _pickAvatar,
                                icon: _pickingAvatar
                                    ? const SizedBox(
                                        width: 16,
                                        height: 16,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 2,
                                        ),
                                      )
                                    : const Icon(
                                        Icons.photo_camera_outlined,
                                        size: 18,
                                      ),
                                label: Text(l10n.changeAvatar),
                              ),
                              TextButton.icon(
                                key: const Key('profile_remove_avatar_button'),
                                onPressed:
                                    (!canInteract ||
                                        _avatarUrl.isEmpty ||
                                        _saving)
                                    ? null
                                    : _removeAvatar,
                                icon: const Icon(
                                  Icons.delete_outline,
                                  size: 18,
                                ),
                                label: Text(l10n.removeAvatar),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                if (_errorMessage != null) ...[
                  const SizedBox(height: 16),
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: scheme.errorContainer,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Text(
                      _errorMessage!,
                      style: TextStyle(color: scheme.onErrorContainer),
                    ),
                  ),
                ],
                const SizedBox(height: 16),
                TextFormField(
                  key: const Key('profile_full_name_field'),
                  controller: _fullNameController,
                  enabled: canInteract && !_saving,
                  textInputAction: TextInputAction.done,
                  maxLength: 120,
                  decoration: InputDecoration(
                    labelText: l10n.fullName,
                    hintText: l10n.fullNameHint,
                    prefixIcon: const Icon(Icons.badge_outlined),
                    counterText: '',
                  ),
                  validator: (value) {
                    final trimmed = value?.trim() ?? '';
                    if (trimmed.isEmpty) {
                      return l10n.requiredField;
                    }
                    return null;
                  },
                ),
                const SizedBox(height: 16),
                FilledButton.icon(
                  key: const Key('profile_save_button'),
                  onPressed: (!canInteract || _saving) ? null : _saveProfile,
                  style: FilledButton.styleFrom(
                    padding: const EdgeInsets.symmetric(vertical: 14),
                  ),
                  icon: _saving
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.save_outlined),
                  label: Text(l10n.save),
                ),
                const SizedBox(height: 16),
                Card(
                  child: Column(
                    children: [
                      ListTile(
                        leading: const Icon(Icons.email_outlined),
                        title: Text(l10n.email),
                        subtitle: Text(session?.email ?? ''),
                      ),
                      const Divider(height: 1),
                      ListTile(
                        leading: const Icon(Icons.alternate_email),
                        title: Text(l10n.username),
                        subtitle: Text(
                          (session?.username.isNotEmpty ?? false)
                              ? '@${session!.username}'
                              : '',
                        ),
                      ),
                      const Divider(height: 1),
                      ListTile(
                        leading: const Icon(Icons.verified_user_outlined),
                        title: Text(l10n.accountType),
                        subtitle: Text(providerLabel),
                      ),
                      const Divider(height: 1),
                      ListTile(
                        leading: const Icon(Icons.shield_outlined),
                        title: Text(l10n.roleLabel),
                        subtitle: Text(session?.role ?? ''),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            Icon(
                              Icons.qr_code_2_rounded,
                              color: scheme.primary,
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                l10n.webLoginCodeTitle,
                                style: theme.textTheme.titleMedium?.copyWith(
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Text(
                          l10n.webLoginCodeHint,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                        if (_webCode != null) ...[
                          const SizedBox(height: 14),
                          InkWell(
                            key: const Key('web_login_code_copy_area'),
                            onTap: _copyWebCode,
                            borderRadius: BorderRadius.circular(12),
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                vertical: 14,
                                horizontal: 16,
                              ),
                              decoration: BoxDecoration(
                                color: scheme.primaryContainer.withValues(
                                  alpha: 0.45,
                                ),
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(
                                  color: scheme.primary.withValues(alpha: 0.35),
                                ),
                              ),
                              child: Column(
                                children: [
                                  Row(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      Text(
                                        _webCode!,
                                        style: theme.textTheme.headlineMedium
                                            ?.copyWith(
                                              fontWeight: FontWeight.bold,
                                              letterSpacing: 6,
                                              color: scheme.primary,
                                            ),
                                      ),
                                      const SizedBox(width: 8),
                                      Icon(
                                        Icons.copy_rounded,
                                        size: 20,
                                        color: scheme.primary,
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 6),
                                  Text(
                                    _remainingSeconds > 0
                                        ? '${l10n.codeExpiresIn(_formatCountdown(_remainingSeconds))} • ${l10n.tapCodeToCopy}'
                                        : l10n.codeExpired,
                                    textAlign: TextAlign.center,
                                    style: theme.textTheme.bodySmall?.copyWith(
                                      color: _remainingSeconds > 0
                                          ? scheme.onSurfaceVariant
                                          : scheme.error,
                                      fontWeight: FontWeight.w500,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ],
                        const SizedBox(height: 14),
                        FilledButton.tonalIcon(
                          key: const Key('generate_web_code_button'),
                          onPressed: (!canInteract || _generatingCode)
                              ? null
                              : _generateWebCode,
                          icon: _generatingCode
                              ? const SizedBox(
                                  width: 18,
                                  height: 18,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                )
                              : const Icon(Icons.key_outlined),
                          label: Text(l10n.generateWebCode),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                Card(
                  key: const Key('profile_passkey_card'),
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            Icon(Icons.fingerprint, color: scheme.primary),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                l10n.passkeySectionTitle,
                                style: theme.textTheme.titleMedium?.copyWith(
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Text(
                          l10n.passkeySectionHint,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                        if (_passkeyError != null) ...[
                          const SizedBox(height: 12),
                          Container(
                            padding: const EdgeInsets.all(10),
                            decoration: BoxDecoration(
                              color: scheme.errorContainer,
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Text(
                              _passkeyError!,
                              style: TextStyle(color: scheme.onErrorContainer),
                            ),
                          ),
                        ],
                        if (_loadingPasskeys && _passkeys.isEmpty) ...[
                          const SizedBox(height: 14),
                          const Center(
                            child: SizedBox(
                              width: 22,
                              height: 22,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            ),
                          ),
                        ] else if (_passkeys.isEmpty) ...[
                          const SizedBox(height: 12),
                          Text(
                            l10n.passkeyEmpty,
                            style: theme.textTheme.bodyMedium?.copyWith(
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                        ] else ...[
                          const SizedBox(height: 12),
                          for (final passkey in _passkeys)
                            ListTile(
                              key: ValueKey('passkey_row_${passkey.id}'),
                              contentPadding: EdgeInsets.zero,
                              leading: const Icon(Icons.key_outlined),
                              title: Text(
                                passkey.deviceName.trim().isNotEmpty
                                    ? passkey.deviceName
                                    : l10n.passkeyDeviceLabel,
                              ),
                              subtitle: Text(_passkeySubtitle(passkey)),
                              trailing: IconButton(
                                key: ValueKey('delete_passkey_${passkey.id}'),
                                onPressed:
                                    (!canInteract ||
                                        _registeringPasskey ||
                                        _deletingPasskeyId != null)
                                    ? null
                                    : () => _confirmDeletePasskey(passkey),
                                icon: _deletingPasskeyId == passkey.id
                                    ? const SizedBox(
                                        width: 18,
                                        height: 18,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 2,
                                        ),
                                      )
                                    : const Icon(Icons.delete_outline),
                              ),
                            ),
                        ],
                        const SizedBox(height: 14),
                        FilledButton.tonalIcon(
                          key: const Key('register_passkey_button'),
                          onPressed:
                              (!canInteract ||
                                  _registeringPasskey ||
                                  _deletingPasskeyId != null)
                              ? null
                              : _registerPasskey,
                          icon: _registeringPasskey
                              ? const SizedBox(
                                  width: 18,
                                  height: 18,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                )
                              : const Icon(Icons.fingerprint),
                          label: Text(l10n.addPasskeyButton),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
