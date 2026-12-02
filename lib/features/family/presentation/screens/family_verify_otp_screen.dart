import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../../../core/network/api_exception.dart';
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
  bool _loading = false;
  bool _resending = false;
  bool _obscure = true;
  bool _obscureConfirm = true;
  String? _error;
  late int _resendWait;
  Timer? _waitTimer;
  late String? _registrationId;

  String get _contactMethod =>
      (widget.extras['contactMethod'] ??
              (widget.extras['phone'] != null ? 'phone' : 'email'))
          .toString();

  String get _otp =>
      _otpControllers.map((c) => c.text).join().replaceAll(RegExp(r'\D'), '');

  @override
  void initState() {
    super.initState();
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
    super.dispose();
  }

  Future<void> _verify() async {
    final otp = _otp;
    final password = _password.text;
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
          'phone': (widget.extras['phone'] ?? '')
              .toString()
              .replaceAll(RegExp(r'\D'), '')
        else
          'email': (widget.extras['email'] ?? '').toString().trim().toLowerCase(),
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
    setState(() {
      _resending = true;
      _error = null;
    });
    try {
      final payload = {
        'contactMethod': _contactMethod,
        if (_contactMethod == 'phone')
          'phone': (widget.extras['phone'] ?? '')
              .toString()
              .replaceAll(RegExp(r'\D'), '')
        else
          'email': (widget.extras['email'] ?? '').toString().trim().toLowerCase(),
        if (_registrationId != null && _registrationId!.isNotEmpty)
          'registrationId': _registrationId,
      };
      final res =
          await context.read<FamilyApiService>().resendFamilyOtp(payload);
      if (res.data is Map && res.data['registrationId'] != null) {
        _registrationId = res.data['registrationId'].toString();
      }
      if (!mounted) return;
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
      // Paste / autofill into multiple boxes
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
    final contact = _contactMethod == 'phone'
        ? '+91 ${widget.extras['phone'] ?? ''}'
        : (widget.extras['email'] ?? '').toString();
    final canSubmit = _otp.length == _otpLength &&
        _password.text.length >= 8 &&
        _password.text == _confirm.text &&
        !_loading;

    return Scaffold(
      appBar: AppBar(title: const Text('Verify OTP')),
      body: ResponsiveBody(
        child: ListView(
        padding: const EdgeInsets.fromLTRB(0, 16, 0, 16),
        children: [
          Text('Enter the OTP sent to $contact'),
          const SizedBox(height: 12),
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
            Text(_error!, style: const TextStyle(color: Colors.red)),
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
        ],
      ),
      ),
    );
  }
}
