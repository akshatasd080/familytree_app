import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../../../app/theme.dart';
import '../../../../core/network/api_exception.dart';
import '../../../../core/utils/phone_utils.dart';
import '../../../../core/widgets/responsive.dart';
import '../../../auth/data/models/auth_models.dart';
import '../../../auth/presentation/providers/auth_providers.dart';
import '../../data/family_api_service.dart';

class FamilyVerifyOtpScreen extends StatefulWidget {
  const FamilyVerifyOtpScreen({super.key, this.extras = const {}});

  final Map<String, dynamic> extras;

  @override
  State<FamilyVerifyOtpScreen> createState() => _FamilyVerifyOtpScreenState();
}

class _FamilyVerifyOtpScreenState extends State<FamilyVerifyOtpScreen> {
  static const _otpLength = 6;
  final _otpControllers =
      List.generate(_otpLength, (_) => TextEditingController());
  final _otpFocus = List.generate(_otpLength, (_) => FocusNode());
  final _password = TextEditingController();
  final _confirm = TextEditingController();
  final _phone = TextEditingController();
  final _email = TextEditingController();
  bool _loading = false;
  bool _resending = false;
  bool _obscure = true;
  bool _obscureConfirm = true;
  String? _error;
  late int _resendWait;
  Timer? _waitTimer;
  late String? _registrationId;
  late final String _contactMethod;
  late String _initialContact;

  String get _otp =>
      _otpControllers.map((c) => c.text).join().replaceAll(RegExp(r'\D'), '');

  String get _currentPhone =>
      normalizeLoginIdentifier(_phone.text).replaceAll(RegExp(r'\D'), '');

  String get _currentEmail => _email.text.trim().toLowerCase();

  bool get _contactChanged {
    if (_contactMethod == 'phone') {
      return _currentPhone != _initialContact;
    }
    return _currentEmail != _initialContact;
  }

  @override
  void initState() {
    super.initState();
    _contactMethod = (widget.extras['contactMethod'] ??
            (widget.extras['phone'] != null ? 'phone' : 'email'))
        .toString();
    final rawPhone =
        (widget.extras['phone'] ?? '').toString().replaceAll(RegExp(r'\D'), '');
    final rawEmail =
        (widget.extras['email'] ?? '').toString().trim().toLowerCase();
    if (_contactMethod == 'phone') {
      _phone.text = rawPhone.length > 10 ? rawPhone.substring(0, 10) : rawPhone;
      _initialContact = _phone.text;
    } else {
      _email.text = rawEmail;
      _initialContact = rawEmail;
    }
    _registrationId = widget.extras['registrationId']?.toString();
    final wait = widget.extras['resendWait'];
    _resendWait = wait is int ? wait : (wait is num ? wait.toInt() : 60);
    _startWaitTimer();
  }

  void _startWaitTimer() {
    _waitTimer?.cancel();
    if (_resendWait <= 0) return;
    _waitTimer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted) {
        t.cancel();
        return;
      }
      if (_resendWait <= 1) {
        t.cancel();
        setState(() => _resendWait = 0);
      } else {
        setState(() => _resendWait -= 1);
      }
    });
  }

  @override
  void dispose() {
    _waitTimer?.cancel();
    for (final c in _otpControllers) {
      c.dispose();
    }
    for (final f in _otpFocus) {
      f.dispose();
    }
    _password.dispose();
    _confirm.dispose();
    _phone.dispose();
    _email.dispose();
    super.dispose();
  }

  void _goBackToRegistration() {
    if (context.canPop()) {
      context.pop();
      return;
    }
    context.go('/family/register');
  }

  void _onContactEdited(String _) {
    setState(() {
      _error = null;
      // Changing contact invalidates the previous OTP / registration binding.
      if (_contactChanged) {
        _registrationId = null;
        for (final c in _otpControllers) {
          c.clear();
        }
      }
    });
  }

  Future<void> _verify() async {
    final otp = _otp;
    final password = _password.text;
    if (_contactMethod == 'phone' && !isValidIndianMobile(_currentPhone)) {
      setState(() => _error = 'Enter a valid 10-digit mobile number');
      return;
    }
    if (_contactMethod == 'email' &&
        (_currentEmail.isEmpty || !_currentEmail.contains('@'))) {
      setState(() => _error = 'Enter a valid email');
      return;
    }
    if (_contactChanged) {
      setState(
        () => _error =
            'You changed the ${_contactMethod == 'phone' ? 'number' : 'email'}. Tap Resend OTP first.',
      );
      return;
    }
    if (otp.length != _otpLength) {
      setState(() => _error = 'Enter the 6-digit OTP');
      return;
    }
    if (password.length < 8) {
      setState(() => _error = 'Password must be at least 8 characters');
      return;
    }
    if (password != _confirm.text) {
      setState(() => _error = 'Passwords do not match');
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final payload = {
        'contactMethod': _contactMethod,
        if (_contactMethod == 'phone')
          'phone': _currentPhone
        else
          'email': _currentEmail,
        'otp': otp,
        'password': password,
        if (_registrationId != null && _registrationId!.isNotEmpty)
          'registrationId': _registrationId,
      };
      final res =
          await context.read<FamilyApiService>().verifyFamilyOtp(payload);
      final data = res.data is Map
          ? Map<String, dynamic>.from(res.data as Map)
          : <String, dynamic>{};
      final token = data['token']?.toString();
      final userMap = data['user'] is Map
          ? Map<String, dynamic>.from(data['user'] as Map)
          : null;
      if (token != null && token.isNotEmpty) {
        if (!mounted) return;
        await context.read<AuthProvider>().adoptSession(
              token: token,
              sessionUser:
                  userMap == null ? null : AuthUser.fromJson(userMap),
            );
      }
      if (!mounted) return;
      context.go('/family/media');
    } on ApiException catch (e) {
      setState(() => _error = e.message);
    } catch (e) {
      setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _resend() async {
    if (_resending || _resendWait > 0) return;
    if (_contactMethod == 'phone' && !isValidIndianMobile(_currentPhone)) {
      setState(() => _error = 'Enter a valid 10-digit mobile number');
      return;
    }
    if (_contactMethod == 'email' &&
        (_currentEmail.isEmpty || !_currentEmail.contains('@'))) {
      setState(() => _error = 'Enter a valid email');
      return;
    }
    setState(() {
      _resending = true;
      _error = null;
    });
    try {
      final payload = {
        'contactMethod': _contactMethod,
        if (_contactMethod == 'phone')
          'phone': _currentPhone
        else
          'email': _currentEmail,
        if (!_contactChanged &&
            _registrationId != null &&
            _registrationId!.isNotEmpty)
          'registrationId': _registrationId,
      };
      final res =
          await context.read<FamilyApiService>().resendFamilyOtp(payload);
      if (res.data is Map && res.data['registrationId'] != null) {
        _registrationId = res.data['registrationId'].toString();
      }
      if (!mounted) return;
      // Treat current contact as the one OTP was sent to.
      _initialContact =
          _contactMethod == 'phone' ? _currentPhone : _currentEmail;
      for (final c in _otpControllers) {
        c.clear();
      }
      setState(() => _resendWait = 60);
      _startWaitTimer();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            res.data is Map
                ? (res.data['message']?.toString() ?? 'OTP resent')
                : 'OTP resent',
          ),
        ),
      );
    } on ApiException catch (e) {
      final waitMs = e.data is Map ? e.data['waitMs'] : null;
      if (waitMs is num && waitMs > 0) {
        setState(() => _resendWait = (waitMs / 1000).ceil());
        _startWaitTimer();
      }
      setState(() => _error = e.message);
    } catch (e) {
      setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _resending = false);
    }
  }

  void _onOtpChanged(int index, String value) {
    final digits = value.replaceAll(RegExp(r'\D'), '');
    if (digits.length > 1) {
      final chars = digits.split('');
      for (var i = 0; i < _otpLength; i++) {
        _otpControllers[i].text = i < chars.length ? chars[i] : '';
      }
      final focusAt = digits.length.clamp(0, _otpLength) - 1;
      if (focusAt >= 0) _otpFocus[focusAt].requestFocus();
      setState(() {});
      return;
    }
    if (digits.isEmpty) {
      _otpControllers[index].text = '';
      if (index > 0) _otpFocus[index - 1].requestFocus();
      setState(() {});
      return;
    }
    _otpControllers[index].text = digits;
    if (index < _otpLength - 1) {
      _otpFocus[index + 1].requestFocus();
    } else {
      _otpFocus[index].unfocus();
    }
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final canSubmit = !_contactChanged &&
        _otp.length == _otpLength &&
        _password.text.length >= 8 &&
        _password.text == _confirm.text &&
        !_loading &&
        (_contactMethod == 'phone'
            ? isValidIndianMobile(_currentPhone)
            : _currentEmail.contains('@'));

    return Scaffold(
      appBar: AppBar(
        title: const Text('Verify OTP'),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          tooltip: 'Back',
          onPressed: _goBackToRegistration,
        ),
      ),
      body: ResponsiveBody(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(0, 16, 0, 24),
          children: [
            Text(
              _contactMethod == 'phone'
                  ? 'Verify mobile OTP'
                  : 'Verify email OTP',
              style: AppTheme.display(size: 22),
            ),
            const SizedBox(height: 6),
            Text(
              'Enter the code we sent, then set a password. You can edit the ${_contactMethod == 'phone' ? 'number' : 'email'} below if it is wrong.',
              style: AppTheme.body(size: 13, color: AppTheme.mutedSoft),
            ),
            const SizedBox(height: 16),
            if (_contactMethod == 'phone')
              TextField(
                controller: _phone,
                keyboardType: TextInputType.phone,
                textInputAction: TextInputAction.next,
                inputFormatters: [
                  FilteringTextInputFormatter.digitsOnly,
                  LengthLimitingTextInputFormatter(10),
                ],
                onChanged: _onContactEdited,
                decoration: const InputDecoration(
                  labelText: 'Mobile number',
                  prefixText: '+91 ',
                  hintText: '10-digit number',
                ),
              )
            else
              TextField(
                controller: _email,
                keyboardType: TextInputType.emailAddress,
                textInputAction: TextInputAction.next,
                onChanged: _onContactEdited,
                decoration: const InputDecoration(
                  labelText: 'Email',
                  hintText: 'you@example.com',
                ),
              ),
            if (_contactChanged) ...[
              const SizedBox(height: 8),
              Text(
                'Number/email changed. Tap Resend OTP to send a code to the new contact.',
                style: AppTheme.body(size: 12, color: const Color(0xFFB45309)),
              ),
            ],
            const SizedBox(height: 16),
            Text(
              'Verification code',
              style: AppTheme.body(size: 12, weight: FontWeight.w700),
            ),
            const SizedBox(height: 8),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: List.generate(_otpLength, (i) {
                return SizedBox(
                  width: 44,
                  child: TextField(
                    controller: _otpControllers[i],
                    focusNode: _otpFocus[i],
                    textAlign: TextAlign.center,
                    keyboardType: TextInputType.number,
                    maxLength: 1,
                    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                    decoration: const InputDecoration(
                      counterText: '',
                      contentPadding: EdgeInsets.symmetric(vertical: 12),
                    ),
                    onChanged: (v) => _onOtpChanged(i, v),
                  ),
                );
              }),
            ),
            const SizedBox(height: 16),
            TextField(
              controller: _password,
              obscureText: _obscure,
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(
                labelText: 'Set password *',
                hintText: 'At least 8 characters',
                suffixIcon: IconButton(
                  onPressed: () => setState(() => _obscure = !_obscure),
                  icon: Icon(
                    _obscure
                        ? Icons.visibility_outlined
                        : Icons.visibility_off_outlined,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _confirm,
              obscureText: _obscureConfirm,
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(
                labelText: 'Confirm password *',
                suffixIcon: IconButton(
                  onPressed: () =>
                      setState(() => _obscureConfirm = !_obscureConfirm),
                  icon: Icon(
                    _obscureConfirm
                        ? Icons.visibility_outlined
                        : Icons.visibility_off_outlined,
                  ),
                ),
              ),
            ),
            if (_error != null) ...[
              const SizedBox(height: 12),
              Text(
                _error!,
                style: AppTheme.body(size: 13, color: const Color(0xFFBE123C)),
              ),
            ],
            const SizedBox(height: 16),
            FilledButton(
              onPressed: canSubmit ? _verify : null,
              child: _loading
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Text('Verify & continue'),
            ),
            TextButton(
              onPressed: (_resending || _resendWait > 0) ? null : _resend,
              child: Text(
                _resendWait > 0
                    ? 'Resend OTP in ${_resendWait}s'
                    : (_resending ? 'Sending…' : 'Resend OTP'),
              ),
            ),
            TextButton.icon(
              onPressed: _goBackToRegistration,
              icon: const Icon(Icons.arrow_back, size: 16),
              label: Text(
                'Change ${_contactMethod == 'phone' ? 'number' : 'email'} / back to registration',
                style: AppTheme.body(
                  size: 13,
                  weight: FontWeight.w700,
                  color: AppTheme.forest,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
