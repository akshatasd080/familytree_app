import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../../../core/network/api_exception.dart';
import '../../../../core/utils/validators.dart';
import '../../../../core/widgets/responsive.dart';
import '../../../auth/data/models/auth_models.dart';
import '../../../auth/presentation/providers/auth_providers.dart';
import '../../data/family_api_service.dart';

class FamilyJoinScreen extends StatefulWidget {
  const FamilyJoinScreen({super.key});

  @override
  State<FamilyJoinScreen> createState() => _FamilyJoinScreenState();
}

class _FamilyJoinScreenState extends State<FamilyJoinScreen> {
  final _email = TextEditingController();
  final _otp = TextEditingController();
  final _password = TextEditingController();
  final _confirmPassword = TextEditingController();
  String? _invitationId;
  String? _familyName;
  String? _relationship;
  bool _loading = false;
  bool _resending = false;
  bool _obscure = true;
  bool _obscureConfirm = true;
  int _resendWait = 0;
  Timer? _resendTimer;
  String? _error;
  String? _info;

  @override
  void dispose() {
    _resendTimer?.cancel();
    _email.dispose();
    _otp.dispose();
    _password.dispose();
    _confirmPassword.dispose();
    super.dispose();
  }

  void _startResendCooldown([int seconds = 60]) {
    _resendTimer?.cancel();
    setState(() => _resendWait = seconds);
    _resendTimer = Timer.periodic(const Duration(seconds: 1), (t) {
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

  Future<void> _lookup() async {
    final emailErr = Validators.email(_email.text, required: true);
    if (emailErr != null) {
      setState(() => _error = emailErr);
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
      _info = null;
    });
    try {
      final res = await context
          .read<FamilyApiService>()
          .lookupInvitation(_email.text.trim().toLowerCase());
      final data = res.data is Map
          ? Map<String, dynamic>.from(res.data as Map)
          : <String, dynamic>{};
      setState(() {
        _invitationId =
            (data['invitationId'] ?? data['id'] ?? data['invitation']?['id'])
                ?.toString();
        _familyName = data['familyName']?.toString();
        _relationship = data['relationship']?.toString();
        _info = data['message']?.toString() ??
            'Invitation found. Enter OTP and create a password.';
      });
      _startResendCooldown(60);
    } on ApiException catch (e) {
      setState(() => _error = e.message);
    } catch (e) {
      setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _resendOtp() async {
    if (_invitationId == null || _resendWait > 0 || _resending) return;
    setState(() {
      _resending = true;
      _error = null;
    });
    try {
      final res =
          await context.read<FamilyApiService>().resendInviteOtp(_invitationId!);
      final data = res.data is Map
          ? Map<String, dynamic>.from(res.data as Map)
          : <String, dynamic>{};
      final wait = (data['waitMs'] is num)
          ? ((data['waitMs'] as num) / 1000).round()
          : 60;
      _startResendCooldown(wait.clamp(15, 120));
      setState(() {
        _info = data['message']?.toString() ?? 'OTP resent. Check your email.';
      });
    } on ApiException catch (e) {
      final waitMs = e.data is Map ? e.data['waitMs'] : null;
      if (waitMs is num) {
        _startResendCooldown((waitMs / 1000).round().clamp(5, 120));
      }
      setState(() => _error = e.message);
    } catch (e) {
      setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _resending = false);
    }
  }

  Future<void> _verify() async {
    if (_invitationId == null) return;
    final otp = _otp.text.trim();
    final password = _password.text;
    if (otp.length != 6) {
      setState(() => _error = 'Enter the 6-digit OTP.');
      return;
    }
    if (password.length < 8) {
      setState(() => _error = 'Password must be at least 8 characters.');
      return;
    }
    if (password != _confirmPassword.text) {
      setState(() => _error = 'Passwords do not match.');
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final res = await context.read<FamilyApiService>().verifyInviteOtp(
        _invitationId!,
        {
          'otp': otp,
          'email': _email.text.trim().toLowerCase(),
          'password': password,
        },
      );
      final data = res.data is Map
          ? Map<String, dynamic>.from(res.data as Map)
          : <String, dynamic>{};
      final token = data['token']?.toString();
      final userMap = data['user'] is Map
          ? Map<String, dynamic>.from(data['user'] as Map)
          : null;
      if (token != null) {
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

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Join with invite'),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: () => context.go('/login'),
        ),
      ),
      body: ResponsiveBody(
        child: ListView(
          children: [
            const Text(
              'Enter the email that received the OTP, then the code and a new password.',
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _email,
              keyboardType: TextInputType.emailAddress,
              enabled: _invitationId == null,
              decoration: const InputDecoration(labelText: 'Invite email'),
            ),
            const SizedBox(height: 12),
            if (_invitationId == null)
              FilledButton(
                onPressed: _loading ? null : _lookup,
                child: Text(_loading ? 'Looking up...' : 'Lookup invitation'),
              ),
            if (_info != null) ...[
              const SizedBox(height: 12),
              Text(_info!),
            ],
            if (_invitationId != null) ...[
              if (_familyName != null || _relationship != null) ...[
                const SizedBox(height: 12),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF0F9FF),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: const Color(0xFFBAE6FD)),
                  ),
                  child: Text(
                    [
                      if (_familyName != null) 'Invited to $_familyName',
                      if (_relationship != null) 'as $_relationship',
                    ].join(' '),
                  ),
                ),
              ],
              const SizedBox(height: 12),
              TextField(
                controller: _otp,
                keyboardType: TextInputType.number,
                maxLength: 6,
                decoration: const InputDecoration(
                  labelText: 'OTP',
                  hintText: '6-digit OTP',
                  counterText: '',
                ),
                onChanged: (v) {
                  final digits = v.replaceAll(RegExp(r'\D'), '');
                  final clipped =
                      digits.length > 6 ? digits.substring(0, 6) : digits;
                  if (clipped != v) {
                    _otp.value = TextEditingValue(
                      text: clipped,
                      selection:
                          TextSelection.collapsed(offset: clipped.length),
                    );
                  }
                },
              ),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton(
                  onPressed:
                      (_resendWait > 0 || _resending || _loading) ? null : _resendOtp,
                  child: Text(
                    _resending
                        ? 'Resending...'
                        : _resendWait > 0
                            ? 'Resend OTP in ${_resendWait}s'
                            : 'Resend OTP',
                  ),
                ),
              ),
              const SizedBox(height: 4),
              TextField(
                controller: _password,
                obscureText: _obscure,
                decoration: InputDecoration(
                  labelText: 'Create password (min 8)',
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
                controller: _confirmPassword,
                obscureText: _obscureConfirm,
                decoration: InputDecoration(
                  labelText: 'Confirm password',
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
              const SizedBox(height: 12),
              FilledButton(
                onPressed: _loading ? null : _verify,
                child: Text(_loading ? 'Joining...' : 'Verify OTP & Join'),
              ),
              TextButton(
                onPressed: _loading
                    ? null
                    : () => setState(() {
                          _invitationId = null;
                          _otp.clear();
                          _password.clear();
                          _confirmPassword.clear();
                          _info = null;
                          _error = null;
                          _resendWait = 0;
                          _resendTimer?.cancel();
                        }),
                child: const Text('Use a different email'),
              ),
            ],
            if (_error != null) ...[
              const SizedBox(height: 12),
              Text(_error!, style: const TextStyle(color: Colors.red)),
            ],
          ],
        ),
      ),
    );
  }
}
