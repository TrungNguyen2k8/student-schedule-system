import 'package:flutter/material.dart';

import 'package:student_schedule_app/data/models/user_session.dart';
import 'package:student_schedule_app/data/remote/api_client.dart';
import 'package:student_schedule_app/l10n/app_localizations.dart';
import 'package:student_schedule_app/presentation/widgets/user_avatar.dart';
import 'package:student_schedule_app/services/auth_service.dart';

enum _LoginAuthMode { hcmut, sso }

class LoginScreen extends StatefulWidget {
  final AuthService authService;
  final ValueChanged<UserSession> onAuthenticated;
  final String? initialBannerMessage;

  const LoginScreen({
    super.key,
    required this.authService,
    required this.onAuthenticated,
    this.initialBannerMessage,
  });

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _formKey = GlobalKey<FormState>();
  final _onboardingFormKey = GlobalKey<FormState>();
  final _identifierController = TextEditingController();
  final _passwordController = TextEditingController();
  final _googleFullNameController = TextEditingController();

  _LoginAuthMode _authMode = _LoginAuthMode.hcmut;
  bool _obscurePassword = true;
  bool _isSubmitting = false;
  bool _isGoogleLoading = false;
  bool _isPasskeyLoading = false;
  int _devTapCount = 0;
  String? _errorMessage;
  String? _bannerMessage;
  GoogleOAuthResult? _googleOnboarding;

  @override
  void initState() {
    super.initState();
    _bannerMessage = widget.initialBannerMessage;
    _googleFullNameController.addListener(_onGoogleNameChanged);
  }

  void _onGoogleNameChanged() {
    if (_googleOnboarding != null && mounted) {
      setState(() {});
    }
  }

  @override
  void dispose() {
    _googleFullNameController.removeListener(_onGoogleNameChanged);
    _identifierController.dispose();
    _passwordController.dispose();
    _googleFullNameController.dispose();
    super.dispose();
  }

  bool get _busy => _isSubmitting || _isGoogleLoading || _isPasskeyLoading;

  void _switchMode(_LoginAuthMode mode) {
    if (_busy || _authMode == mode) return;
    setState(() {
      _authMode = mode;
      _errorMessage = null;
      _formKey.currentState?.reset();
    });
  }

  Future<void> _submitCredentials() async {
    if (_busy) return;
    if (!_formKey.currentState!.validate()) return;
    FocusScope.of(context).unfocus();

    setState(() {
      _isSubmitting = true;
      _errorMessage = null;
    });

    final l10n = AppLocalizations.of(context)!;

    try {
      final UserSession session;
      if (_authMode == _LoginAuthMode.hcmut) {
        session = await widget.authService.loginWithHcmut(
          email: _identifierController.text.trim().toLowerCase(),
          password: _passwordController.text,
        );
      } else {
        session = await widget.authService.login(
          identifier: _identifierController.text.trim(),
          password: _passwordController.text,
        );
      }
      if (!mounted) return;
      widget.onAuthenticated(session);
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        if (_authMode == _LoginAuthMode.sso && e.statusCode == 403) {
          _errorMessage = l10n.ssoRestrictedError;
        } else if (e.isUnauthorized) {
          _errorMessage =
              _authMode == _LoginAuthMode.hcmut && e.message.trim().isNotEmpty
              ? e.message
              : l10n.loginFailed;
        } else if (e.isNetworkError) {
          _errorMessage = l10n.networkError;
        } else {
          _errorMessage = e.message;
        }
      });
    } catch (e) {
      if (!mounted) return;
      final msg = e.toString().replaceFirst('Exception: ', '').trim();
      setState(() {
        _errorMessage = msg.isNotEmpty ? msg : l10n.networkError;
      });
    } finally {
      if (mounted) {
        setState(() {
          _isSubmitting = false;
        });
      }
    }
  }

  Future<void> _startGoogleLogin() async {
    if (_busy) return;
    FocusScope.of(context).unfocus();

    setState(() {
      _isGoogleLoading = true;
      _errorMessage = null;
    });

    final l10n = AppLocalizations.of(context)!;

    try {
      final result = await widget.authService.startGoogleLogin();
      if (!mounted) return;
      if (!result.isOnboarding) {
        if (result.session != null) {
          widget.onAuthenticated(result.session!);
        }
        return;
      }

      _googleFullNameController.text = result.defaultName ?? '';
      setState(() {
        _googleOnboarding = result;
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _errorMessage = e.isNetworkError ? l10n.networkError : e.message;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _errorMessage = e.toString().replaceFirst('Exception: ', '').trim();
      });
    } finally {
      if (mounted) {
        setState(() {
          _isGoogleLoading = false;
        });
      }
    }
  }

  Future<void> _submitPasskey() async {
    if (_busy) return;
    FocusScope.of(context).unfocus();

    setState(() {
      _isSubmitting = true;
      _isPasskeyLoading = true;
      _errorMessage = null;
    });

    final l10n = AppLocalizations.of(context)!;

    try {
      final session = await widget.authService.loginWithPasskey();
      if (!mounted) return;
      widget.onAuthenticated(session);
    } on ApiException catch (e) {
      if (!mounted) return;
      if (e.message == 'PASSKEY_CANCELLED') {
        return;
      }
      setState(() {
        if (e.message == 'PASSKEY_NO_CREDENTIAL') {
          _errorMessage = l10n.passkeyNoCredential;
        } else if (e.isNetworkError) {
          _errorMessage = l10n.networkError;
        } else {
          final msg = e.message.trim();
          _errorMessage = msg.isNotEmpty
              ? l10n.passkeyFailed(msg)
              : l10n.passkeyFailed(l10n.networkError);
        }
      });
    } catch (e) {
      if (!mounted) return;
      final msg = e.toString().replaceFirst('Exception: ', '').trim();
      setState(() {
        _errorMessage = msg.isNotEmpty
            ? l10n.passkeyFailed(msg)
            : l10n.passkeyFailed(l10n.networkError);
      });
    } finally {
      if (mounted) {
        setState(() {
          _isSubmitting = false;
          _isPasskeyLoading = false;
        });
      }
    }
  }

  Future<void> _submitGoogleOnboarding() async {
    final onboarding = _googleOnboarding;
    if (onboarding == null || _busy) return;
    if (!_onboardingFormKey.currentState!.validate()) return;
    FocusScope.of(context).unfocus();

    setState(() {
      _isGoogleLoading = true;
      _errorMessage = null;
    });

    final l10n = AppLocalizations.of(context)!;

    try {
      final session = await widget.authService.completeGoogleLogin(
        pendingToken: onboarding.pendingToken ?? '',
        fullName: _googleFullNameController.text.trim(),
      );
      if (!mounted) return;
      widget.onAuthenticated(session);
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _errorMessage = e.isNetworkError ? l10n.networkError : e.message;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _errorMessage = e.toString().replaceFirst('Exception: ', '').trim();
      });
    } finally {
      if (mounted) {
        setState(() {
          _isGoogleLoading = false;
        });
      }
    }
  }

  Future<void> _openDeveloperServerDialog() async {
    final l10n = AppLocalizations.of(context)!;
    final messenger = ScaffoldMessenger.of(context);
    final currentUrl = await widget.authService.resolveServerUrl();
    final isManual = await widget.authService.hasCustomServerOverride();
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
      final autoUrl = await widget.authService.resetToAutoServerUrl();
      if (!mounted) return;
      messenger.showSnackBar(
        SnackBar(content: Text('${l10n.autoServerModeActive}: $autoUrl')),
      );
    } else if (result.url != null && result.url!.isNotEmpty) {
      await widget.authService.setServerUrl(result.url!);
      final normalized = await widget.authService.getServerUrl();
      if (!mounted) return;
      messenger.showSnackBar(
        SnackBar(content: Text('${l10n.serverUrl}: $normalized')),
      );
    }
  }

  Widget _buildModeSelector(BuildContext context, AppLocalizations l10n) {
    final scheme = Theme.of(context).colorScheme;
    final theme = Theme.of(context);

    Widget buildTab({
      required Key key,
      required _LoginAuthMode mode,
      required IconData icon,
      required String label,
    }) {
      final selected = _authMode == mode;
      return Expanded(
        child: Material(
          color: selected ? scheme.primaryContainer : Colors.transparent,
          borderRadius: BorderRadius.circular(10),
          child: InkWell(
            key: key,
            borderRadius: BorderRadius.circular(10),
            onTap: _busy ? null : () => _switchMode(mode),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 8),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(
                    icon,
                    size: 18,
                    color: selected
                        ? scheme.onPrimaryContainer
                        : scheme.onSurfaceVariant,
                  ),
                  const SizedBox(width: 6),
                  Flexible(
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.labelLarge?.copyWith(
                        fontWeight: selected
                            ? FontWeight.bold
                            : FontWeight.w500,
                        color: selected
                            ? scheme.onPrimaryContainer
                            : scheme.onSurfaceVariant,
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

    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest.withValues(alpha: 0.6),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: scheme.outlineVariant),
      ),
      child: Row(
        children: [
          buildTab(
            key: const Key('login_mode_hcmut'),
            mode: _LoginAuthMode.hcmut,
            icon: Icons.school_outlined,
            label: l10n.loginMethodHcmut,
          ),
          const SizedBox(width: 4),
          buildTab(
            key: const Key('login_mode_sso'),
            mode: _LoginAuthMode.sso,
            icon: Icons.admin_panel_settings_outlined,
            label: l10n.loginMethodSso,
          ),
        ],
      ),
    );
  }

  Widget _buildOnboardingStep(
    BuildContext context,
    AppLocalizations l10n,
    GoogleOAuthResult onboarding,
  ) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final previewName = _googleFullNameController.text.trim().isNotEmpty
        ? _googleFullNameController.text.trim()
        : (onboarding.email ?? l10n.loginMethodGoogle);

    return Form(
      key: _onboardingFormKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Center(
            child: UserAvatar(
              avatarUrl: onboarding.avatarUrl ?? '',
              displayName: previewName,
              radius: 38,
            ),
          ),
          const SizedBox(height: 12),
          if (onboarding.email != null && onboarding.email!.isNotEmpty)
            Text(
              onboarding.email!,
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: scheme.primary,
                fontWeight: FontWeight.w600,
              ),
            ),
          const SizedBox(height: 10),
          Text(
            l10n.googleOnboardingTitle,
            textAlign: TextAlign.center,
            style: theme.textTheme.titleLarge?.copyWith(
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            l10n.googleOnboardingSubtitle,
            textAlign: TextAlign.center,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 20),
          if (_errorMessage != null)
            Container(
              margin: const EdgeInsets.only(bottom: 16),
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
          TextFormField(
            key: const Key('google_full_name_field'),
            controller: _googleFullNameController,
            enabled: !_busy,
            textInputAction: TextInputAction.done,
            maxLength: 120,
            onFieldSubmitted: (_) => _submitGoogleOnboarding(),
            decoration: InputDecoration(
              labelText: l10n.fullName,
              hintText: l10n.fullNameHint,
              prefixIcon: const Icon(Icons.badge_outlined),
              counterText: '',
            ),
            validator: (v) {
              if ((v ?? '').trim().isEmpty) {
                return l10n.requiredField;
              }
              return null;
            },
          ),
          const SizedBox(height: 18),
          FilledButton(
            key: const Key('google_onboarding_submit_button'),
            onPressed: _busy ? null : _submitGoogleOnboarding,
            style: FilledButton.styleFrom(
              padding: const EdgeInsets.symmetric(vertical: 14),
            ),
            child: _isGoogleLoading
                ? const SizedBox(
                    height: 20,
                    width: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : Text(l10n.continueAction),
          ),
          const SizedBox(height: 8),
          TextButton(
            key: const Key('google_onboarding_back_button'),
            onPressed: _busy
                ? null
                : () {
                    setState(() {
                      _googleOnboarding = null;
                      _errorMessage = null;
                    });
                  },
            child: Text(l10n.backToSignIn),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final isHcmut = _authMode == _LoginAuthMode.hcmut;

    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  GestureDetector(
                    onTap: () {
                      _devTapCount += 1;
                      if (_devTapCount >= 5) {
                        _devTapCount = 0;
                        _openDeveloperServerDialog();
                      }
                    },
                    child: Icon(
                      Icons.calendar_month_rounded,
                      size: 56,
                      color: scheme.primary,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    l10n.appTitle,
                    textAlign: TextAlign.center,
                    style: theme.textTheme.headlineSmall?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    l10n.loginTitle,
                    textAlign: TextAlign.center,
                    style: theme.textTheme.titleMedium?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 22),
                  if (_googleOnboarding != null)
                    _buildOnboardingStep(context, l10n, _googleOnboarding!)
                  else
                    Form(
                      key: _formKey,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (_bannerMessage != null &&
                              _bannerMessage!.isNotEmpty)
                            Container(
                              margin: const EdgeInsets.only(bottom: 16),
                              padding: const EdgeInsets.all(12),
                              decoration: BoxDecoration(
                                color: scheme.errorContainer,
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(
                                  color: scheme.error.withValues(alpha: 0.4),
                                ),
                              ),
                              child: Row(
                                children: [
                                  Icon(
                                    Icons.warning_amber_rounded,
                                    color: scheme.onErrorContainer,
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Text(
                                      _bannerMessage!,
                                      style: TextStyle(
                                        color: scheme.onErrorContainer,
                                        fontWeight: FontWeight.w500,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          _buildModeSelector(context, l10n),
                          const SizedBox(height: 16),
                          if (!isHcmut)
                            Container(
                              key: const Key('sso_restricted_caption'),
                              margin: const EdgeInsets.only(bottom: 14),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 10,
                              ),
                              decoration: BoxDecoration(
                                color: scheme.secondaryContainer.withValues(
                                  alpha: 0.55,
                                ),
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: Row(
                                children: [
                                  Icon(
                                    Icons.info_outline,
                                    size: 18,
                                    color: scheme.onSecondaryContainer,
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      l10n.ssoRestrictedCaption,
                                      style: theme.textTheme.bodySmall
                                          ?.copyWith(
                                            color: scheme.onSecondaryContainer,
                                            fontWeight: FontWeight.w600,
                                          ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          if (_errorMessage != null)
                            Container(
                              margin: const EdgeInsets.only(bottom: 16),
                              padding: const EdgeInsets.all(12),
                              decoration: BoxDecoration(
                                color: scheme.errorContainer,
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: Text(
                                _errorMessage!,
                                style: TextStyle(
                                  color: scheme.onErrorContainer,
                                ),
                              ),
                            ),
                          TextFormField(
                            key: const Key('login_identifier_field'),
                            controller: _identifierController,
                            enabled: !_busy,
                            textInputAction: TextInputAction.next,
                            keyboardType: TextInputType.emailAddress,
                            decoration: InputDecoration(
                              labelText: isHcmut
                                  ? l10n.hcmutEmailLabel
                                  : l10n.emailOrUsername,
                              hintText: isHcmut ? l10n.hcmutEmailHint : null,
                              prefixIcon: Icon(
                                isHcmut
                                    ? Icons.school_outlined
                                    : Icons.person_outline,
                              ),
                            ),
                            validator: (v) {
                              final trimmed = (v ?? '').trim();
                              if (trimmed.isEmpty) {
                                return l10n.requiredField;
                              }
                              if (isHcmut) {
                                final lower = trimmed.toLowerCase();
                                if (!lower.endsWith('@hcmut.edu.vn') ||
                                    lower == '@hcmut.edu.vn' ||
                                    lower.contains(' ')) {
                                  return l10n.hcmutInvalidDomainError;
                                }
                              }
                              return null;
                            },
                          ),
                          const SizedBox(height: 14),
                          TextFormField(
                            key: const Key('login_password_field'),
                            controller: _passwordController,
                            enabled: !_busy,
                            obscureText: _obscurePassword,
                            textInputAction: TextInputAction.done,
                            onFieldSubmitted: (_) => _submitCredentials(),
                            decoration: InputDecoration(
                              labelText: l10n.password,
                              prefixIcon: const Icon(Icons.lock_outline),
                              suffixIcon: IconButton(
                                icon: Icon(
                                  _obscurePassword
                                      ? Icons.visibility_outlined
                                      : Icons.visibility_off_outlined,
                                ),
                                onPressed: () {
                                  setState(() {
                                    _obscurePassword = !_obscurePassword;
                                  });
                                },
                              ),
                            ),
                            validator: (v) => (v == null || v.isEmpty)
                                ? l10n.requiredField
                                : null,
                          ),
                          if (isHcmut &&
                              _isSubmitting &&
                              !_isPasskeyLoading) ...[
                            const SizedBox(height: 12),
                            Text(
                              l10n.hcmutAuthenticatingMyBk,
                              textAlign: TextAlign.center,
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: scheme.primary,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ],
                          const SizedBox(height: 20),
                          FilledButton(
                            key: const Key('login_submit_button'),
                            onPressed: _busy ? null : _submitCredentials,
                            style: FilledButton.styleFrom(
                              padding: const EdgeInsets.symmetric(vertical: 14),
                            ),
                            child: (_isSubmitting && !_isPasskeyLoading)
                                ? const SizedBox(
                                    height: 20,
                                    width: 20,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                    ),
                                  )
                                : Text(
                                    isHcmut
                                        ? l10n.signInWithHcmut
                                        : l10n.signIn,
                                  ),
                          ),
                          const SizedBox(height: 18),
                          Row(
                            children: [
                              const Expanded(child: Divider()),
                              Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                ),
                                child: Text(
                                  l10n.orContinueWith,
                                  style: theme.textTheme.bodySmall?.copyWith(
                                    color: scheme.onSurfaceVariant,
                                  ),
                                ),
                              ),
                              const Expanded(child: Divider()),
                            ],
                          ),
                          const SizedBox(height: 18),
                          OutlinedButton.icon(
                            key: const Key('login_google_button'),
                            onPressed: _busy ? null : _startGoogleLogin,
                            style: OutlinedButton.styleFrom(
                              padding: const EdgeInsets.symmetric(vertical: 13),
                              side: BorderSide(color: scheme.outlineVariant),
                            ),
                            icon: _isGoogleLoading
                                ? const SizedBox(
                                    height: 18,
                                    width: 18,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                    ),
                                  )
                                : const Icon(
                                    Icons.g_mobiledata_rounded,
                                    size: 24,
                                  ),
                            label: Text(l10n.signInWithGoogle),
                          ),
                          const SizedBox(height: 12),
                          OutlinedButton.icon(
                            key: const Key('login_passkey_button'),
                            onPressed: _busy ? null : _submitPasskey,
                            style: OutlinedButton.styleFrom(
                              padding: const EdgeInsets.symmetric(vertical: 13),
                              side: BorderSide(color: scheme.outlineVariant),
                            ),
                            icon: _isPasskeyLoading
                                ? const SizedBox(
                                    height: 18,
                                    width: 18,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                    ),
                                  )
                                : const Icon(Icons.fingerprint),
                            label: Text(l10n.signInWithPasskey),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
