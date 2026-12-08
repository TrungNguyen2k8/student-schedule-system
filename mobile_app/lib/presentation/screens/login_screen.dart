import 'package:flutter/material.dart';

import 'package:student_schedule_app/data/models/user_session.dart';
import 'package:student_schedule_app/data/remote/api_client.dart';
import 'package:student_schedule_app/l10n/app_localizations.dart';
import 'package:student_schedule_app/presentation/screens/register_screen.dart';
import 'package:student_schedule_app/services/auth_service.dart';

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
  final _identifierController = TextEditingController();
  final _passwordController = TextEditingController();
  final _serverUrlController = TextEditingController();

  bool _obscurePassword = true;
  bool _isSubmitting = false;
  bool _showServerField = false;
  String? _errorMessage;
  String? _bannerMessage;

  @override
  void initState() {
    super.initState();
    _bannerMessage = widget.initialBannerMessage;
    _loadServerUrl();
  }

  Future<void> _loadServerUrl() async {
    final url = await widget.authService.getServerUrl();
    if (!mounted) return;
    _serverUrlController.text = url;
  }

  @override
  void dispose() {
    _identifierController.dispose();
    _passwordController.dispose();
    _serverUrlController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    FocusScope.of(context).unfocus();

    setState(() {
      _isSubmitting = true;
      _errorMessage = null;
    });

    final l10n = AppLocalizations.of(context)!;

    try {
      final session = await widget.authService.login(
        identifier: _identifierController.text.trim(),
        password: _passwordController.text,
        serverUrl: _serverUrlController.text.trim(),
      );
      if (!mounted) return;
      widget.onAuthenticated(session);
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        if (e.isUnauthorized) {
          _errorMessage = l10n.loginFailed;
        } else if (e.isNetworkError) {
          _errorMessage = l10n.networkError;
        } else {
          _errorMessage = e.message;
        }
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _errorMessage = l10n.networkError;
      });
    } finally {
      if (mounted) {
        setState(() {
          _isSubmitting = false;
        });
      }
    }
  }

  Future<void> _openServerDialog() async {
    final l10n = AppLocalizations.of(context)!;
    final tempController = TextEditingController(
      text: _serverUrlController.text.trim(),
    );
    final updated = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(l10n.serverUrl),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextField(
              controller: tempController,
              keyboardType: TextInputType.url,
              decoration: InputDecoration(
                labelText: l10n.serverUrl,
                hintText: 'http://192.168.1.x:8000',
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'Emulator: http://10.0.2.2:8000\nLAN PC: http://192.168.1.x:8000',
              style: Theme.of(dialogContext).textTheme.bodySmall,
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: Text(l10n.cancel),
          ),
          FilledButton(
            onPressed: () =>
                Navigator.of(dialogContext).pop(tempController.text.trim()),
            child: Text(l10n.save),
          ),
        ],
      ),
    );
    tempController.dispose();
    if (updated != null && updated.isNotEmpty && mounted) {
      await widget.authService.setServerUrl(updated);
      final normalized = await widget.authService.getServerUrl();
      if (!mounted) return;
      setState(() {
        _serverUrlController.text = normalized;
      });
    }
  }

  void _openRegister() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (routeContext) => RegisterScreen(
          authService: widget.authService,
          onAuthenticated: (session) {
            Navigator.of(routeContext).pop();
            widget.onAuthenticated(session);
          },
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Form(
                key: _formKey,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Icon(
                      Icons.calendar_month_rounded,
                      size: 56,
                      color: scheme.primary,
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
                    const SizedBox(height: 24),
                    if (_bannerMessage != null && _bannerMessage!.isNotEmpty)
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
                      key: const Key('login_identifier_field'),
                      controller: _identifierController,
                      textInputAction: TextInputAction.next,
                      keyboardType: TextInputType.emailAddress,
                      decoration: InputDecoration(
                        labelText: l10n.emailOrUsername,
                        prefixIcon: const Icon(Icons.person_outline),
                      ),
                      validator: (v) => (v == null || v.trim().isEmpty)
                          ? l10n.requiredField
                          : null,
                    ),
                    const SizedBox(height: 14),
                    TextFormField(
                      key: const Key('login_password_field'),
                      controller: _passwordController,
                      obscureText: _obscurePassword,
                      textInputAction: TextInputAction.done,
                      onFieldSubmitted: (_) => _submit(),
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
                      validator: (v) =>
                          (v == null || v.isEmpty) ? l10n.requiredField : null,
                    ),
                    const SizedBox(height: 12),
                    if (_showServerField) ...[
                      TextFormField(
                        key: const Key('login_server_url_field'),
                        controller: _serverUrlController,
                        keyboardType: TextInputType.url,
                        decoration: InputDecoration(
                          labelText: l10n.serverUrl,
                          hintText: 'http://192.168.1.x:8000',
                          prefixIcon: const Icon(Icons.dns_outlined),
                        ),
                        validator: (v) => (v == null || v.trim().isEmpty)
                            ? l10n.requiredField
                            : null,
                      ),
                      const SizedBox(height: 12),
                    ],
                    Align(
                      alignment: Alignment.centerRight,
                      child: Wrap(
                        spacing: 8,
                        children: [
                          TextButton.icon(
                            onPressed: () {
                              setState(() {
                                _showServerField = !_showServerField;
                              });
                            },
                            icon: const Icon(Icons.tune, size: 18),
                            label: Text(l10n.serverUrl),
                          ),
                          IconButton(
                            tooltip: l10n.serverUrl,
                            onPressed: _openServerDialog,
                            icon: const Icon(Icons.edit_outlined, size: 18),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),
                    FilledButton(
                      key: const Key('login_submit_button'),
                      onPressed: _isSubmitting ? null : _submit,
                      style: FilledButton.styleFrom(
                        padding: const EdgeInsets.symmetric(vertical: 14),
                      ),
                      child: _isSubmitting
                          ? const SizedBox(
                              height: 20,
                              width: 20,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : Text(l10n.signIn),
                    ),
                    const SizedBox(height: 12),
                    TextButton(
                      key: const Key('goto_register_button'),
                      onPressed: _isSubmitting ? null : _openRegister,
                      child: Text(l10n.createAccountPrompt),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
