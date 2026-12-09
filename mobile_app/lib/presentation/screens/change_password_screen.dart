import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'package:student_schedule_app/data/remote/api_client.dart';
import 'package:student_schedule_app/l10n/app_localizations.dart';
import 'package:student_schedule_app/presentation/providers/schedule_provider.dart';
import 'package:student_schedule_app/services/auth_service.dart';

class ChangePasswordScreen extends StatefulWidget {
  final AuthService? authService;

  const ChangePasswordScreen({super.key, this.authService});

  @override
  State<ChangePasswordScreen> createState() => _ChangePasswordScreenState();
}

class _ChangePasswordScreenState extends State<ChangePasswordScreen> {
  final _currentController = TextEditingController();
  final _newController = TextEditingController();
  final _confirmController = TextEditingController();

  bool _obscureCurrent = true;
  bool _obscureNew = true;
  bool _obscureConfirm = true;
  bool _submitting = false;
  String? _statusMessage;
  bool _isError = false;

  @override
  void dispose() {
    _currentController.dispose();
    _newController.dispose();
    _confirmController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final auth = widget.authService;
    if (auth == null || _submitting) return;

    final l10n = AppLocalizations.of(context)!;
    final currentPw = _currentController.text;
    final newPw = _newController.text;
    final confirmPw = _confirmController.text;

    String? validationError;
    if (currentPw.isEmpty || newPw.isEmpty || confirmPw.isEmpty) {
      validationError = l10n.requiredField;
    } else if (newPw.length < 4) {
      validationError = l10n.passwordTooShort;
    } else if (newPw != confirmPw) {
      validationError = l10n.passwordsDoNotMatch;
    } else if (newPw == currentPw) {
      validationError = l10n.newPasswordMustDiffer;
    }

    if (validationError != null) {
      setState(() {
        _isError = true;
        _statusMessage = validationError;
      });
      return;
    }

    setState(() {
      _submitting = true;
      _statusMessage = null;
      _isError = false;
    });

    final provider = context.read<ScheduleProvider>();

    try {
      final updatedUser = await auth.changePassword(
        currentPassword: currentPw,
        newPassword: newPw,
      );
      if (!mounted) return;
      await provider.updateSession(updatedUser);
      if (!mounted) return;
      setState(() {
        _isError = false;
        _statusMessage = l10n.passwordChangedSuccess;
        _currentController.clear();
        _newController.clear();
        _confirmController.clear();
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      String msg = e.message;
      if (e.isNetworkError) {
        msg = l10n.networkError;
      } else if (e.statusCode == 400 &&
          e.message.toLowerCase().contains('incorrect')) {
        msg = l10n.currentPasswordIncorrect;
      } else if (e.statusCode == 400 &&
          e.message.toLowerCase().contains('different')) {
        msg = l10n.newPasswordMustDiffer;
      }
      setState(() {
        _isError = true;
        _statusMessage = msg;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isError = true;
        _statusMessage = e.toString();
      });
    } finally {
      if (mounted) {
        setState(() => _submitting = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final canInteract = widget.authService != null;

    return Scaffold(
      appBar: AppBar(title: Text(l10n.changePasswordMenu)),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            if (_statusMessage != null) ...[
              Container(
                key: const Key('change_password_status_banner'),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: _isError
                      ? scheme.errorContainer
                      : Colors.green.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: _isError ? scheme.error : Colors.green,
                  ),
                ),
                child: Text(
                  _statusMessage!,
                  style: TextStyle(
                    color: _isError
                        ? scheme.onErrorContainer
                        : Colors.green.shade800,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
              const SizedBox(height: 16),
            ],
            TextField(
              key: const Key('current_password_field'),
              controller: _currentController,
              obscureText: _obscureCurrent,
              decoration: InputDecoration(
                labelText: l10n.currentPasswordLabel,
                prefixIcon: const Icon(Icons.lock_outline),
                suffixIcon: IconButton(
                  icon: Icon(
                    _obscureCurrent
                        ? Icons.visibility_outlined
                        : Icons.visibility_off_outlined,
                  ),
                  onPressed: () {
                    setState(() => _obscureCurrent = !_obscureCurrent);
                  },
                ),
              ),
            ),
            const SizedBox(height: 14),
            TextField(
              key: const Key('new_password_field'),
              controller: _newController,
              obscureText: _obscureNew,
              decoration: InputDecoration(
                labelText: l10n.newPasswordLabel,
                prefixIcon: const Icon(Icons.lock_reset_outlined),
                suffixIcon: IconButton(
                  icon: Icon(
                    _obscureNew
                        ? Icons.visibility_outlined
                        : Icons.visibility_off_outlined,
                  ),
                  onPressed: () {
                    setState(() => _obscureNew = !_obscureNew);
                  },
                ),
              ),
            ),
            const SizedBox(height: 14),
            TextField(
              key: const Key('confirm_password_field'),
              controller: _confirmController,
              obscureText: _obscureConfirm,
              decoration: InputDecoration(
                labelText: l10n.confirmNewPasswordLabel,
                prefixIcon: const Icon(Icons.check_circle_outline),
                suffixIcon: IconButton(
                  icon: Icon(
                    _obscureConfirm
                        ? Icons.visibility_outlined
                        : Icons.visibility_off_outlined,
                  ),
                  onPressed: () {
                    setState(() => _obscureConfirm = !_obscureConfirm);
                  },
                ),
              ),
            ),
            const SizedBox(height: 22),
            FilledButton.icon(
              key: const Key('change_password_submit_button'),
              onPressed: !canInteract || _submitting ? null : _submit,
              style: FilledButton.styleFrom(
                padding: const EdgeInsets.symmetric(vertical: 14),
              ),
              icon: _submitting
                  ? const SizedBox(
                      height: 18,
                      width: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.save_outlined),
              label: Text(l10n.changePasswordMenu),
            ),
          ],
        ),
      ),
    );
  }
}
