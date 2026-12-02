import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../../../core/network/api_exception.dart';
import '../../../../core/utils/phone_utils.dart';
import '../../../../core/utils/validators.dart';
import '../../../../core/widgets/responsive.dart';
import '../../data/family_api_service.dart';

class FamilyRegisterScreen extends StatefulWidget {
  const FamilyRegisterScreen({super.key});

  @override
  State<FamilyRegisterScreen> createState() => _FamilyRegisterScreenState();
}

class _FamilyRegisterScreenState extends State<FamilyRegisterScreen> {
  final _name = TextEditingController();
  final _email = TextEditingController();
  final _phone = TextEditingController();
  final _familyName = TextEditingController();
  String _contactMethod = 'email';
  String? _gender;
  bool _loading = false;
  String? _error;
  String? _contactError;

  @override
  void dispose() {
    _name.dispose();
    _email.dispose();
    _phone.dispose();
    _familyName.dispose();
    super.dispose();
  }

  void _goVerify({
    required String? registrationId,
    String? message,
    int resendWait = 60,
  }) {
    if (message != null && message.isNotEmpty) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(message)));
    }
    // push (not go) so Verify OTP can pop back here with form state intact
    context.push('/family/verify-otp', extra: {
      'name': _name.text.trim(),
      'familyName': _familyName.text.trim(),
      'gender': _gender,
      'contactMethod': _contactMethod,
      if (_contactMethod == 'phone')
        'phone': _phone.text.replaceAll(RegExp(r'\D'), '')
      else
        'email': _email.text.trim().toLowerCase(),
      'registrationId': registrationId,
      'resendWait': resendWait,
    });
  }

  Future<void> _submit() async {
    setState(() {
      _error = null;
      _contactError = null;
      _loading = true;
    });
    if (_name.text.trim().isEmpty) {
      setState(() {
        _error = 'Enter your name';
        _loading = false;
      });
      return;
    }
    if (_familyName.text.trim().isEmpty) {
      setState(() {
        _error = 'Enter a family name';
        _loading = false;
      });
      return;
    }
    if (_gender == null) {
      setState(() {
        _error = 'Choose Male, Female, or Other';
        _loading = false;
      });
      return;
    }
    if (_contactMethod == 'phone' && !isValidIndianMobile(_phone.text)) {
      setState(() {
        _contactError = 'Enter a valid 10-digit mobile number';
        _loading = false;
      });
      return;
    }
    if (_contactMethod == 'email') {
      final emailErr = Validators.email(_email.text, required: true);
      if (emailErr != null) {
        setState(() {
          _contactError = emailErr;
          _loading = false;
        });
        return;
      }
    }
    try {
      final payload = {
        'name': _name.text.trim(),
        'familyName': _familyName.text.trim(),
        'gender': _gender,
        'contactMethod': _contactMethod,
        if (_contactMethod == 'phone')
          'phone': _phone.text.replaceAll(RegExp(r'\D'), '')
        else
          'email': _email.text.trim().toLowerCase(),
      };
      final res =
          await context.read<FamilyApiService>().registerFamily(payload);
      final message = res.data is Map
          ? (res.data['message']?.toString() ?? 'OTP sent')
          : 'OTP sent';
      final registrationId =
          res.data is Map ? res.data['registrationId']?.toString() : null;
      if (!mounted) return;
      _goVerify(registrationId: registrationId, message: message);
    } on ApiException catch (e) {
      final data = e.data;
      final registrationId =
          data is Map ? data['registrationId']?.toString() : null;
      if (registrationId != null && registrationId.isNotEmpty) {
        if (!mounted) return;
        _goVerify(
          registrationId: registrationId,
          message: e.message.isNotEmpty
              ? e.message
              : 'Continue with the OTP already sent',
        );
        return;
      }
      final code = e.code;
      final isContactTaken = code == 'EMAIL_REGISTERED' ||
          code == 'PHONE_REGISTERED' ||
          code == 'ALREADY_FAMILY_MEMBER' ||
          RegExp(r'already (registered|a member)', caseSensitive: false)
              .hasMatch(e.message);
      setState(() {
        if (isContactTaken) {
          _contactError = e.message.isNotEmpty
              ? e.message
              : (_contactMethod == 'phone'
                  ? 'This mobile number is already registered.'
                  : 'This email is already registered.');
        } else {
          _error = e.message;
        }
      });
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
        title: const Text('Create family'),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: () => context.go('/'),
        ),
      ),
      body: ResponsiveBody(
        child: ListView(
        children: [
          TextField(
            controller: _name,
            decoration: const InputDecoration(labelText: 'Your name'),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _familyName,
            decoration: const InputDecoration(labelText: 'Family name'),
          ),
          const SizedBox(height: 12),
          const Text('Gender'),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            children: ['Male', 'Female', 'Other'].map((g) {
              return ChoiceChip(
                label: Text(g),
                selected: _gender == g,
                onSelected: (_) => setState(() => _gender = g),
              );
            }).toList(),
          ),
          const SizedBox(height: 16),
          SegmentedButton<String>(
            segments: const [
              ButtonSegment(
                  value: 'email',
                  label: Text('Email'),
                  icon: Icon(Icons.mail)),
              ButtonSegment(
                  value: 'phone',
                  label: Text('Phone'),
                  icon: Icon(Icons.phone)),
            ],
            selected: {_contactMethod},
            onSelectionChanged: (s) =>
                setState(() => _contactMethod = s.first),
          ),
          const SizedBox(height: 12),
          if (_contactMethod == 'email')
            TextField(
              controller: _email,
              decoration: const InputDecoration(labelText: 'Email'),
              keyboardType: TextInputType.emailAddress,
            )
          else
            TextField(
              controller: _phone,
              decoration: const InputDecoration(labelText: 'Mobile'),
              keyboardType: TextInputType.phone,
              onChanged: (v) {
                final digits = v.replaceAll(RegExp(r'\D'), '');
                final clipped =
                    digits.length > 10 ? digits.substring(0, 10) : digits;
                if (clipped != v) {
                  _phone.value = TextEditingValue(
                    text: clipped,
                    selection:
                        TextSelection.collapsed(offset: clipped.length),
                  );
                }
              },
            ),
          if (_contactError != null) ...[
            const SizedBox(height: 12),
            Text(_contactError!, style: const TextStyle(color: Colors.red)),
          ],
          if (_error != null) ...[
            const SizedBox(height: 12),
            Text(_error!, style: const TextStyle(color: Colors.red)),
          ],
          const SizedBox(height: 8),
          Text(
            'OTP goes to email or mobile — then set your password.',
            style: TextStyle(fontSize: 12, color: Colors.grey.shade700),
          ),
          const SizedBox(height: 20),
          FilledButton(
            onPressed: _loading ? null : _submit,
            child: _loading
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Text('Send OTP'),
          ),
        ],
        ),
      ),
    );
  }
}
