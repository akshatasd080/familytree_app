import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:provider/provider.dart';

import '../../../../app/theme.dart';
import '../../../../core/network/api_exception.dart';
import '../../../../core/utils/phone_utils.dart';
import '../../../../core/utils/safe_bottom.dart';
import '../../../../core/widgets/ft_widgets.dart';
import '../../../family/data/family_api_service.dart';
import '../../../settings/presentation/providers/theme_settings_provider.dart';
import '../providers/auth_providers.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  int _tab = 0; // 0 find, 1 signin, 2 join
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _checkPhone = TextEditingController();
  final _checkEmail = TextEditingController();
  final _familyQuery = TextEditingController();
  final _scrollController = ScrollController();
  final _familySearchKey = GlobalKey();
  final _familySearchFocus = FocusNode();
  bool _obscure = true;
  bool _signingIn = false;
  bool _lookupLoading = false;
  bool _familySearchLoading = false;
  bool _familySearchHighlight = false;
  bool _familySearchAttempted = false;
  /// When search matched a phone that already belongs to families.
  bool _familySearchIsMember = false;
  Map<String, dynamic>? _lookupResult;
  List<Map<String, dynamic>> _familyResults = [];
  String? _joinPrefillName;
  String? _joinPrefillEmail;
  String? _joinPrefillPhone;
  String? _familySearchError;
  String? _error;
  String? _inactiveCode;
  bool _inactive = false;
  bool _inactiveFromRouteApplied = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _applyInactiveFlag());
  }

  void _applyInactiveFlag() {
    if (!mounted || _inactiveFromRouteApplied) return;
    _inactiveFromRouteApplied = true;
    final flag = GoRouterState.of(context).uri.queryParameters['flag'];
    final authCode = context.read<AuthProvider>().lastInactiveCode;
    final code = flag == 'member-inactive'
        ? 'MEMBER_INACTIVE'
        : flag == 'family-inactive'
            ? 'FAMILY_INACTIVE'
            : authCode;
    if (code == 'FAMILY_INACTIVE' || code == 'MEMBER_INACTIVE') {
      setState(() {
        _inactive = true;
        _inactiveCode = code;
      });
    }
  }

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    _checkPhone.dispose();
    _checkEmail.dispose();
    _familyQuery.dispose();
    _scrollController.dispose();
    _familySearchFocus.dispose();
    super.dispose();
  }

  Future<void> _focusJoinSearch() async {
    final lookup = _lookupResult;
    final email = (lookup?['email'] ?? '').toString().trim();
    final phone = (lookup?['phone'] ?? _checkPhone.text).toString().trim();
    final synthetic = email.endsWith('@phone.familytree.local');
    setState(() {
      _tab = 2;
      _familySearchHighlight = true;
      _joinPrefillPhone = phone.isNotEmpty
          ? phone.replaceAll(RegExp(r'\D'), '')
          : null;
      if (!synthetic && email.isNotEmpty) {
        _joinPrefillEmail = email;
      } else if (_checkEmail.text.trim().isNotEmpty) {
        _joinPrefillEmail = _checkEmail.text.trim().toLowerCase();
      }
      _joinPrefillName = (lookup?['name'] ?? lookup?['fullName'] ?? '')
          .toString()
          .trim();
      if (_joinPrefillName != null && _joinPrefillName!.isEmpty) {
        _joinPrefillName = null;
      }
    });
    await Future<void>.delayed(const Duration(milliseconds: 80));
    if (!mounted) return;
    final ctx = _familySearchKey.currentContext;
    if (ctx != null) {
      await Scrollable.ensureVisible(
        ctx,
        duration: const Duration(milliseconds: 320),
        curve: Curves.easeOut,
        alignment: 0.1,
      );
    }
    if (!mounted) return;
    _familySearchFocus.requestFocus();
    await Future<void>.delayed(const Duration(seconds: 2));
    if (mounted) setState(() => _familySearchHighlight = false);
  }

  Future<void> _signIn() async {
    final rawId = _email.text.trim();
    final password = _password.text;
    if (rawId.isEmpty) {
      setState(() => _error = 'Enter email or 10-digit mobile');
      return;
    }
    if (password.isEmpty) {
      setState(() => _error = 'Enter your password');
      return;
    }
    if (looksLikePhoneInput(rawId)) {
      final phone = normalizeLoginIdentifier(rawId);
      if (!isValidIndianMobile(phone)) {
        setState(
          () => _error =
              'Enter a valid 10-digit mobile number',
        );
        return;
      }
    } else if (!rawId.contains('@')) {
      setState(() => _error = 'Enter a valid email or 10-digit mobile');
      return;
    }

    setState(() {
      _signingIn = true;
      _error = null;
      _inactive = false;
      _inactiveCode = null;
    });
    try {
      await context.read<AuthProvider>().login(
            email: _email.text,
            password: password,
          );
      if (mounted) context.go('/dashboard');
    } on ApiException catch (e) {
      setState(() {
        _inactive = e.isInactiveBlock;
        _inactiveCode = e.code;
        _error = e.userMessage;
      });
    } catch (e) {
      setState(() => _error = _friendlyError(e));
    } finally {
      if (mounted) setState(() => _signingIn = false);
    }
  }

  Future<void> _lookup() async {
    final usePhone = _checkPhone.text.trim().isNotEmpty;
    if (usePhone) {
      final phone = normalizeLoginIdentifier(_checkPhone.text);
      if (!isValidIndianMobile(phone)) {
        setState(
          () => _error =
              'Enter a valid 10-digit mobile number',
        );
        return;
      }
    } else if (_checkEmail.text.trim().isEmpty) {
      setState(() => _error = 'Enter mobile number or email');
      return;
    }

    setState(() {
      _lookupLoading = true;
      _lookupResult = null;
      _error = null;
    });
    try {
      final api = context.read<FamilyApiService>();
      final payload = usePhone
          ? {
              'contactMethod': 'phone',
              'phone': normalizeLoginIdentifier(_checkPhone.text),
            }
          : {
              'contactMethod': 'email',
              'email': _checkEmail.text.trim().toLowerCase(),
            };
      final res = await api.lookupFamilyMembership(payload);
      final data = res.data;
      setState(() {
        _lookupResult = data is Map
            ? Map<String, dynamic>.from(data)
            : {'message': data?.toString()};
      });
    } on ApiException catch (e) {
      setState(() => _error = e.userMessage);
    } catch (e) {
      setState(() => _error = _friendlyError(e));
    } finally {
      if (mounted) setState(() => _lookupLoading = false);
    }
  }

  String _friendlyError(Object e) {
    if (e is ApiException) return e.userMessage;
    final raw = e.toString();
    if (ApiException.isTechnicalMessage(raw)) {
      return 'Server is temporarily unavailable. Please try again in a moment.';
    }
    final lower = raw.toLowerCase();
    if (lower.contains('timeout') ||
        lower.contains('timed out') ||
        lower.contains('socket') ||
        lower.contains('connection') ||
        lower.contains('network') ||
        lower.contains('failed host lookup')) {
      return 'Unable to connect to the server. Please try again in a moment.';
    }
    return ApiException.sanitize(raw);
  }

  List<Map<String, dynamic>> _parseFamilyList(dynamic data) {
    List list = const [];
    if (data is Map && data['families'] is List) {
      list = data['families'] as List;
    } else if (data is List) {
      list = data;
    }
    return list
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .toList();
  }

  Future<void> _scrollToFamilySearch() async {
    await Future<void>.delayed(const Duration(milliseconds: 50));
    if (!mounted) return;
    final ctx = _familySearchKey.currentContext;
    if (ctx == null) return;
    await Scrollable.ensureVisible(
      ctx,
      duration: const Duration(milliseconds: 280),
      curve: Curves.easeOut,
      alignment: 0.15,
    );
  }

  Future<void> _searchFamilies() async {
    final q = _familyQuery.text.trim();
    if (q.length < 2) {
      setState(() {
        _familySearchAttempted = true;
        _familySearchIsMember = false;
        _familyResults = const [];
        _familySearchError = 'Type at least 2 characters to search.';
      });
      return;
    }

    FocusScope.of(context).unfocus();
    setState(() {
      _familySearchLoading = true;
      _familySearchAttempted = true;
      _familySearchIsMember = false;
      _familySearchError = null;
      _error = null;
    });

    try {
      final api = context.read<FamilyApiService>();
      final phone = normalizeLoginIdentifier(q);

      // Phone → membership lookup (families linked to that number).
      if (isValidIndianMobile(phone)) {
        final res = await api.lookupFamilyMembership({
          'contactMethod': 'phone',
          'phone': phone,
        });
        if (!mounted) return;
        final data = res.data is Map
            ? Map<String, dynamic>.from(res.data as Map)
            : <String, dynamic>{};
        final families = _parseFamilyList(data);
        final isMember = data['isMember'] == true && families.isNotEmpty;
        setState(() {
          _familySearchIsMember = isMember;
          _familyResults = families;
          _joinPrefillPhone = phone;
          if (isMember) {
            _familySearchError =
                data['message']?.toString() ??
                'Already a member of ${families.length} family tree(s). Please sign in.';
          } else {
            _familySearchError = data['message']?.toString() ??
                'This number is not in a family yet. Search by family name to request joining.';
            _familyResults = const [];
          }
        });
        await _scrollToFamilySearch();
        return;
      }

      // Name → public family search.
      final res = await api.searchFamilies(q);
      if (!mounted) return;
      final families = _parseFamilyList(res.data);
      setState(() {
        _familyResults = families;
        _familySearchIsMember = false;
        _familySearchError = families.isEmpty
            ? 'No families found for "$q". Try another name.'
            : null;
      });
      await _scrollToFamilySearch();
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _familySearchError = e.userMessage;
        _familyResults = const [];
        _familySearchIsMember = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _familySearchError = _friendlyError(e);
        _familyResults = const [];
        _familySearchIsMember = false;
      });
    } finally {
      if (mounted) setState(() => _familySearchLoading = false);
    }
  }

  Future<void> _joinFamily(Map<String, dynamic> family) async {
    final prefillDigits =
        (_joinPrefillPhone ?? '').replaceAll(RegExp(r'\D'), '');
    final result = await showModalBottomSheet<Map<String, String?>>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: AppTheme.canvas,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => _JoinFamilySheet(
        family: family,
        initialName: _joinPrefillName ?? '',
        initialEmail: _joinPrefillEmail ?? '',
        initialPhone: prefillDigits.length > 10
            ? prefillDigits.substring(0, 10)
            : prefillDigits,
      ),
    );
    if (result == null || !mounted) return;
    final phoneDigits = (result['phone'] ?? '').replaceAll(RegExp(r'\D'), '');
    final emailVal = (result['email'] ?? '').trim();
    try {
      await context.read<FamilyApiService>().createFamilyJoinRequest(
        fields: {
          'familyId': family['id'],
          'name': (result['name'] ?? '').trim(),
          'email': emailVal,
          'phone': phoneDigits,
          'message': (result['message'] ?? '').trim(),
        },
        photoPath: result['photoPath'],
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Join request sent')),
      );
    } on ApiException catch (e) {
      if (!mounted) return;
      final msg = e.userMessage;
      final already = e.statusCode == 409 ||
          RegExp(
            r'already belongs to a family|already a member|sign in instead',
            caseSensitive: false,
          ).hasMatch(msg);
      if (already) {
        setState(() {
          _email.text =
              isValidIndianMobile(phoneDigits) ? phoneDigits : emailVal;
          _tab = 1;
          _error = msg.isNotEmpty
              ? msg
              : 'You already belong to a family. Sign in instead.';
        });
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Already a member — switch to Sign in')),
        );
        return;
      }
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(_friendlyError(e))),
      );
    }
  }

  Future<void> _openOtpPassword({
    String method = 'phone',
    String? phone,
    String? email,
    bool autoSend = false,
  }) async {
    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: AppTheme.canvas,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) {
        return _OtpPasswordSheet(
          initialMethod: method,
          initialPhone: phone ?? '',
          initialEmail: email ?? '',
          autoSend: autoSend,
          onSuccess: (loginId, password) {
            setState(() {
              _email.text = loginId;
              _password.text = password;
              _tab = 1;
            });
          },
        );
      },
    );
  }

  Future<void> _sendMemberOtp({
    required String method,
    required String? memberPhone,
    required String? loginEmail,
  }) async {
    if (method == 'phone') {
      if (memberPhone == null || !isValidIndianMobile(memberPhone)) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Enter a valid mobile number first')),
        );
        return;
      }
      await _openOtpPassword(
        method: 'phone',
        phone: memberPhone,
        autoSend: true,
      );
      return;
    }

    if (loginEmail == null || loginEmail.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('No email on this account for OTP login.'),
        ),
      );
      return;
    }
    await _openOtpPassword(
      method: 'email',
      email: loginEmail,
      autoSend: true,
    );
  }

  @override
  Widget build(BuildContext context) {
    context.watch<ThemeSettingsProvider>();
    final shortScreen = MediaQuery.sizeOf(context).height < 740;
    final keyboardOpen = MediaQuery.viewInsetsOf(context).bottom > 0;
    // Keep Find tab locked to the viewport; unlock only for keyboard / results.
    final lockScroll = _tab == 0 &&
        !keyboardOpen &&
        _lookupResult == null &&
        _error == null;

    return Scaffold(
      backgroundColor: AppTheme.canvas,
      resizeToAvoidBottomInset: true,
      body: Stack(
        children: [
          Positioned(
            top: -20,
            left: -30,
            child: Icon(
              Icons.eco,
              size: 120,
              color: const Color(0xFF8DBA7A).withValues(alpha: 0.18),
            ),
          ),
          Positioned(
            bottom: 40,
            right: -24,
            child: Icon(
              Icons.eco,
              size: 140,
              color: const Color(0xFF3D6B4F).withValues(alpha: 0.12),
            ),
          ),
          Positioned(
            top: 180,
            right: -10,
            child: Transform.rotate(
              angle: 0.6,
              child: Icon(
                Icons.eco,
                size: 70,
                color: const Color(0xFF8DBA7A).withValues(alpha: 0.14),
              ),
            ),
          ),
          SafeArea(
            child: LayoutBuilder(
              builder: (context, constraints) {
                final maxW =
                    constraints.maxWidth > 520 ? 480.0 : constraints.maxWidth;

                return Align(
                  alignment: Alignment.topCenter,
                  child: SizedBox(
                    width: maxW,
                    height: constraints.maxHeight,
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(16, 6, 16, 8),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                      Align(
                        alignment: Alignment.centerRight,
                        child: Material(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(12),
                          elevation: 1,
                          child: InkWell(
                            borderRadius: BorderRadius.circular(12),
                            onTap: () => context.go('/'),
                            child: const SizedBox(
                              width: 40,
                              height: 40,
                              child: Icon(Icons.home_outlined, size: 22),
                            ),
                          ),
                        ),
                      ),
                      SizedBox(height: shortScreen ? 6 : 8),
                      Align(
                        alignment: Alignment.centerLeft,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 5,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.9),
                            borderRadius: BorderRadius.circular(999),
                            border: Border.all(color: AppTheme.borderSoft),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Container(
                                width: 7,
                                height: 7,
                                decoration: const BoxDecoration(
                                  color: Color(0xFF2D5A42),
                                  shape: BoxShape.circle,
                                ),
                              ),
                              const SizedBox(width: 7),
                              Text(
                                'Your roots, connected',
                                style: AppTheme.body(
                                  size: 11,
                                  weight: FontWeight.w600,
                                  color: const Color(0xFF2D5A42),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      SizedBox(height: shortScreen ? 4 : 6),
                      Text(
                        'Every branch tells a story',
                        style: AppTheme.display(
                          size: shortScreen ? 20 : 24,
                          color: const Color(0xFF1B4332),
                        ),
                      ),
                      SizedBox(height: shortScreen ? 6 : 8),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 10,
                        ),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(16),
                          gradient: LinearGradient(
                            begin: Alignment.centerLeft,
                            end: Alignment.centerRight,
                            colors: [
                              const Color(0xFF3D6B4F).withValues(alpha: 0.12),
                              const Color(0xFF8DBA7A).withValues(alpha: 0.18),
                              const Color(0xFFF4EFE6).withValues(alpha: 0.9),
                            ],
                          ),
                          border: Border.all(color: AppTheme.borderSoft),
                        ),
                        child: Row(
                          children: [
                            const FtBrandMark(size: 40),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'Family Tree',
                                    style: AppTheme.display(size: 17),
                                  ),
                                  Text(
                                    'Heritage & Connection',
                                    style: AppTheme.body(
                                      size: 11,
                                      color: AppTheme.muted,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                      SizedBox(height: shortScreen ? 8 : 10),
                      Container(
                        padding: const EdgeInsets.all(4),
                        decoration: BoxDecoration(
                          color: const Color(0xFFF0EBE3),
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: Row(
                          children: [
                            _TabBtn(
                              label: 'Find family',
                              icon: Icons.search,
                              selected: _tab == 0,
                              onTap: () => setState(() => _tab = 0),
                            ),
                            _TabBtn(
                              label: 'Sign in',
                              icon: Icons.person_outline,
                              selected: _tab == 1,
                              onTap: () => setState(() => _tab = 1),
                            ),
                            _TabBtn(
                              label: 'Request to join',
                              icon: Icons.group_add_outlined,
                              selected: _tab == 2,
                              onTap: () => setState(() => _tab = 2),
                            ),
                          ],
                        ),
                      ),
                      SizedBox(height: shortScreen ? 8 : 10),
                      Expanded(
                        child: SingleChildScrollView(
                          controller: _scrollController,
                          physics: lockScroll
                              ? const NeverScrollableScrollPhysics()
                              : const ClampingScrollPhysics(),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              if (_tab == 0)
                                ..._findBody(compact: shortScreen)
                              else if (_tab == 1)
                                ..._signInBody()
                              else
                                ..._joinBody(),
                            ],
                          ),
                        ),
                      ),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  List<Widget> _signInBody() {
    final inactiveTitle = _inactiveCode == 'MEMBER_INACTIVE'
        ? 'Membership inactive'
        : 'Family inactive';
    return [
      Text('Welcome back', style: AppTheme.display(size: 26)),
      const SizedBox(height: 6),
      Text(
        'Enter your details to continue to your family space.',
        style: AppTheme.body(color: AppTheme.mutedSoft, size: 13),
      ),
      const SizedBox(height: 14),
      if (_inactive) ...[
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: AppTheme.amber50,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: AppTheme.amber200),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                inactiveTitle,
                style: AppTheme.body(
                  size: 13,
                  weight: FontWeight.w800,
                  color: const Color(0xFF78350F),
                ),
              ),
              const SizedBox(height: 4),
              Text(
                _error ??
                    'Your family has been deactivated. Please contact WeFamily Admin.',
                style: AppTheme.body(size: 13, color: const Color(0xFF78350F)),
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
      ],
      if (_error != null && !_inactive) ...[
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: AppTheme.dangerFill,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: AppTheme.isDark
                  ? const Color(0xFF3F2028)
                  : const Color(0xFFFFE4E6),
            ),
          ),
          child: Text(
            _error!,
            style: AppTheme.body(size: 13, color: const Color(0xFFBE123C)),
          ),
        ),
        const SizedBox(height: 10),
      ],
      Text(
        'Email or mobile',
        style: AppTheme.body(size: 13, weight: FontWeight.w700),
      ),
      const SizedBox(height: 6),
      TextField(
        controller: _email,
        keyboardType: TextInputType.emailAddress,
        textInputAction: TextInputAction.next,
        inputFormatters: [EmailOrMobileInputFormatter()],
        decoration: const InputDecoration(
          hintText: 'you@email.com or 10-digit mobile',
          helperText: 'Mobile: exactly 10 digits',
        ),
        onChanged: (_) {
          if (_error != null) setState(() => _error = null);
        },
      ),
      const SizedBox(height: 12),
      Text(
        'Password',
        style: AppTheme.body(size: 13, weight: FontWeight.w700),
      ),
      const SizedBox(height: 6),
      TextField(
        controller: _password,
        obscureText: _obscure,
        decoration: InputDecoration(
          hintText: 'Enter your password',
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
      Align(
        alignment: Alignment.centerRight,
        child: TextButton(
          onPressed: () {
            final id = normalizeLoginIdentifier(_email.text);
            if (isValidIndianMobile(id)) {
              _openOtpPassword(method: 'phone', phone: id);
            } else if (id.contains('@')) {
              _openOtpPassword(method: 'email', email: id.toLowerCase());
            } else {
              _openOtpPassword();
            }
          },
          child: Text(
            'Forgot password?',
            style: AppTheme.body(
              size: 13,
              weight: FontWeight.w600,
              color: const Color(0xFF2D5A42),
            ),
          ),
        ),
      ),
      SizedBox(
        width: double.infinity,
        height: 48,
        child: FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: const Color(0xFF2D5A42),
            foregroundColor: Colors.white,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
            ),
          ),
          onPressed: _signingIn ? null : _signIn,
          child: _signingIn
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: Colors.white,
                  ),
                )
              : Text(
                  'Sign in',
                  style: AppTheme.body(
                    weight: FontWeight.w700,
                    color: Colors.white,
                  ),
                ),
        ),
      ),
      const SizedBox(height: 8),
      Center(
        child: TextButton(
          onPressed: () => context.go('/family/register'),
          child: Text(
            'New here? Create your family',
            style: AppTheme.body(
              weight: FontWeight.w700,
              color: const Color(0xFF2D5A42),
            ),
          ),
        ),
      ),
    ];
  }

  List<Widget> _findBody({bool compact = false}) {
    final memberPhone = () {
      final fromLookup =
          (_lookupResult?['phone'] ?? '').toString().replaceAll(RegExp(r'\D'), '');
      if (isValidIndianMobile(fromLookup)) return fromLookup;
      final fromField = normalizeLoginIdentifier(_checkPhone.text);
      if (isValidIndianMobile(fromField)) return fromField;
      return null;
    }();
    final rawEmail = (_lookupResult?['email'] ?? '').toString().trim();
    final loginEmail = rawEmail.isNotEmpty &&
            !rawEmail.endsWith('@phone.familytree.local')
        ? rawEmail
        : (_checkEmail.text.trim().isNotEmpty
            ? _checkEmail.text.trim().toLowerCase()
            : null);
    final gap = compact ? 8.0 : 10.0;

    return [
      Row(
        children: [
          Icon(Icons.eco, size: 18, color: AppTheme.forest),
          const SizedBox(width: 6),
          Text(
            'Find my family',
            style: AppTheme.display(size: compact ? 22 : 24),
          ),
        ],
      ),
      const SizedBox(height: 4),
      Text(
        'Check if you already belong to a family, or search to join one.',
        style: AppTheme.body(color: AppTheme.mutedSoft, size: 13),
      ),
      SizedBox(height: gap),
      if (_error != null) ...[
        Text(_error!, style: AppTheme.body(color: Colors.red, size: 13)),
        SizedBox(height: gap),
      ],
      TextField(
        controller: _checkPhone,
        keyboardType: TextInputType.number,
        textInputAction: TextInputAction.next,
        maxLength: 10,
        maxLengthEnforcement: MaxLengthEnforcement.enforced,
        inputFormatters: indianMobileInputFormatters,
        decoration: const InputDecoration(
          hintText: 'Mobile number',
          prefixIcon: Icon(Icons.smartphone),
          helperText: 'Exactly 10 digits',
          counterText: '',
        ),
        onChanged: (_) {
          if (_error != null) setState(() => _error = null);
        },
      ),
      SizedBox(height: gap),
      TextField(
        controller: _checkEmail,
        keyboardType: TextInputType.emailAddress,
        decoration: const InputDecoration(
          hintText: 'Or email',
          prefixIcon: Icon(Icons.mail_outline),
        ),
      ),
      SizedBox(height: gap),
      SizedBox(
        width: double.infinity,
        height: 48,
        child: FilledButton.icon(
          style: FilledButton.styleFrom(
            backgroundColor: const Color(0xFF2D5A42),
            foregroundColor: Colors.white,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
            ),
          ),
          onPressed: _lookupLoading ? null : _lookup,
          icon: _lookupLoading
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: Colors.white,
                  ),
                )
              : const Icon(Icons.search, size: 18, color: Colors.white),
          label: Text(
            'Check membership',
            style: AppTheme.body(
              weight: FontWeight.w700,
              color: Colors.white,
            ),
          ),
        ),
      ),
      if (_lookupResult != null) ...[
        SizedBox(height: gap),
        FtSectionCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                _lookupResult!['message']?.toString() ??
                    _lookupResult.toString(),
                style: AppTheme.body(size: 13),
              ),
              if (_lookupResult!['isMember'] == true) ...[
                const SizedBox(height: 10),
                if (memberPhone != null)
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton.icon(
                      onPressed: () => _sendMemberOtp(
                        method: 'phone',
                        memberPhone: memberPhone,
                        loginEmail: loginEmail,
                      ),
                      icon: const Icon(Icons.smartphone, size: 18),
                      label: Text('Send OTP to +91 $memberPhone'),
                    ),
                  ),
                if (loginEmail != null) ...[
                  if (memberPhone != null) const SizedBox(height: 8),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton.icon(
                      onPressed: () => _sendMemberOtp(
                        method: 'email',
                        memberPhone: memberPhone,
                        loginEmail: loginEmail,
                      ),
                      icon: const Icon(Icons.mail_outline, size: 18),
                      label: const Text('Send OTP to email'),
                    ),
                  ),
                ],
                if (memberPhone != null || loginEmail != null) ...[
                  const SizedBox(height: 8),
                  Text(
                    'Use the OTP to set your password and sign in',
                    style: AppTheme.body(size: 11, color: AppTheme.muted),
                    textAlign: TextAlign.center,
                  ),
                ],
                if (memberPhone == null && loginEmail == null) ...[
                  Text(
                    'This account has no mobile or email for OTP. Contact your family admin.',
                    style: AppTheme.body(size: 12, color: AppTheme.muted),
                  ),
                ],
                const SizedBox(height: 8),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    style: FilledButton.styleFrom(
                      backgroundColor: const Color(0xFF1F2A24),
                      foregroundColor: Colors.white,
                    ),
                    onPressed: () {
                      setState(() {
                        _email.text = memberPhone ?? loginEmail ?? '';
                        _tab = 1;
                      });
                    },
                    child: const Text('Go to Sign in'),
                  ),
                ),
              ] else ...[
                const SizedBox(height: 10),
                if (_lookupResult!['isRegistered'] != true &&
                    _lookupResult!['canCreateFamily'] == true) ...[
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: const Color(0xFFECFDF5),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: const Color(0xFFA7F3D0)),
                    ),
                    child: Text(
                      'No account found for this ${(_lookupResult!['contactMethod'] ?? '') == 'phone' ? 'mobile number' : 'email'}. You can create your own family tree now.',
                      style: AppTheme.body(
                        size: 12,
                        color: const Color(0xFF065F46),
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                ],
                if (_lookupResult!['canCreateFamily'] == true)
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton(
                      onPressed: () {
                        if (_lookupResult!['isRegistered'] == true) {
                          final loginId =
                              (_lookupResult!['contactMethod'] ?? '') == 'phone'
                                  ? (_lookupResult!['phone'] ??
                                          _checkPhone.text)
                                      .toString()
                                  : (_lookupResult!['email'] ??
                                          _checkEmail.text)
                                      .toString();
                          setState(() {
                            _email.text = loginId;
                            _tab = 1;
                          });
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                              content: Text(
                                'Sign in, then create your own family from Home.',
                              ),
                            ),
                          );
                          return;
                        }
                        context.go('/family/register');
                      },
                      child: Text(
                        _lookupResult!['isRegistered'] == true
                            ? 'Sign in & create family'
                            : 'Create your family',
                      ),
                    ),
                  ),
                if (_lookupResult!['canRequestJoin'] == true) ...[
                  const SizedBox(height: 8),
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton(
                      onPressed: _focusJoinSearch,
                      child: const Text('Request to join'),
                    ),
                  ),
                ],
              ],
            ],
          ),
        ),
      ],
      const SizedBox(height: 10),
      Row(
        children: [
          Expanded(
            child: OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                foregroundColor: const Color(0xFF2D5A42),
                side: const BorderSide(color: Color(0xFF2D5A42)),
                padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 8),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
              onPressed: () => setState(() => _tab = 2),
              icon: const Icon(Icons.person_add_alt_1_outlined, size: 16),
              label: Text(
                'Request to join a family',
                textAlign: TextAlign.center,
                maxLines: 2,
                style: AppTheme.body(
                  size: 11,
                  weight: FontWeight.w700,
                  color: const Color(0xFF2D5A42),
                ),
              ),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                foregroundColor: const Color(0xFF2D5A42),
                side: const BorderSide(color: Color(0xFF2D5A42)),
                padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 8),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
              onPressed: () => context.go('/family/register'),
              icon: const Icon(Icons.eco_outlined, size: 16),
              label: Text(
                'Create a new family',
                textAlign: TextAlign.center,
                maxLines: 2,
                style: AppTheme.body(
                  size: 11,
                  weight: FontWeight.w700,
                  color: const Color(0xFF2D5A42),
                ),
              ),
            ),
          ),
        ],
      ),
      const SizedBox(height: 4),
      Center(
        child: TextButton(
          onPressed: () => context.go('/family/join'),
          child: Text(
            'Have an invite OTP?  ›',
            style: AppTheme.body(
              weight: FontWeight.w700,
              color: const Color(0xFF2D5A42),
            ),
          ),
        ),
      ),
    ];
  }

  List<Widget> _joinBody() {
    return [
      Text('Request to join', style: AppTheme.display(size: 24)),
      const SizedBox(height: 6),
      Text(
        'Search a family, share your details — their admin must approve.',
        style: AppTheme.body(color: AppTheme.mutedSoft, size: 13),
      ),
      const SizedBox(height: 16),
      KeyedSubtree(
        key: _familySearchKey,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 250),
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: _familySearchHighlight
                ? AppTheme.forest.withValues(alpha: 0.08)
                : Colors.transparent,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: _familySearchHighlight
                  ? AppTheme.forest
                  : Colors.transparent,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'FIND FAMILY',
                style: AppTheme.body(
                  size: 11,
                  weight: FontWeight.w700,
                  color: AppTheme.muted,
                ),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _familyQuery,
                      focusNode: _familySearchFocus,
                      textInputAction: TextInputAction.search,
                      decoration: const InputDecoration(
                        hintText: 'Type family name...',
                        prefixIcon: Icon(Icons.search, size: 20),
                      ),
                      onSubmitted: (_) {
                        if (!_familySearchLoading) _searchFamilies();
                      },
                    ),
                  ),
                  const SizedBox(width: 8),
                  FilledButton(
                    style: FilledButton.styleFrom(
                      backgroundColor: AppTheme.forest,
                      foregroundColor: Colors.black,
                      minimumSize: const Size(88, 48),
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                    ),
                    onPressed:
                        _familySearchLoading ? null : _searchFamilies,
                    child: _familySearchLoading
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.black,
                            ),
                          )
                        : Text(
                            'Search',
                            style: AppTheme.body(
                              weight: FontWeight.w700,
                              color: Colors.black,
                            ),
                          ),
                  ),
                ],
              ),
              if (_familySearchLoading)
                const Padding(
                  padding: EdgeInsets.only(top: 12),
                  child: Center(
                    child: SizedBox(
                      width: 22,
                      height: 22,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                  ),
                )
              else if (_familySearchError != null)
                Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: _familySearchIsMember
                          ? AppTheme.emerald50
                          : AppTheme.softFill,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: _familySearchIsMember
                            ? AppTheme.borderSoft
                            : AppTheme.border,
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _familySearchError!,
                          style: AppTheme.body(size: 13),
                        ),
                        if (_familySearchIsMember) ...[
                          const SizedBox(height: 10),
                          SizedBox(
                            width: double.infinity,
                            child: FilledButton(
                              style: FilledButton.styleFrom(
                                backgroundColor: const Color(0xFF1F2A24),
                                foregroundColor: Colors.white,
                              ),
                              onPressed: () {
                                final phone = normalizeLoginIdentifier(
                                  _familyQuery.text,
                                );
                                setState(() {
                                  _email.text = isValidIndianMobile(phone)
                                      ? phone
                                      : _familyQuery.text.trim();
                                  _tab = 1;
                                });
                              },
                              child: const Text('Go to Sign in'),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                )
              else if (!_familySearchAttempted)
                Padding(
                  padding: const EdgeInsets.only(top: 14),
                  child: Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 28,
                    ),
                    decoration: BoxDecoration(
                      color: AppTheme.softFill,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(
                        color: AppTheme.border,
                        style: BorderStyle.solid,
                      ),
                    ),
                    child: Column(
                      children: [
                        Icon(Icons.park_outlined,
                            size: 28, color: AppTheme.muted),
                        const SizedBox(height: 10),
                        Text(
                          'Search to find a family',
                          style: AppTheme.body(weight: FontWeight.w700),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'Type at least 2 letters, then pick a family to continue.',
                          textAlign: TextAlign.center,
                          style:
                              AppTheme.body(size: 12, color: AppTheme.muted),
                        ),
                      ],
                    ),
                  ),
                )
              else if (_familyResults.isEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: Text(
                    'No families found. Try another name.',
                    style: AppTheme.body(size: 12, color: AppTheme.muted),
                  ),
                ),
              if (_familyResults.isNotEmpty && !_familySearchIsMember) ...[
                Padding(
                  padding: const EdgeInsets.only(top: 12, bottom: 2),
                  child: Text(
                    'Results · ${_familyResults.length}',
                    style: AppTheme.body(
                      size: 11,
                      weight: FontWeight.w700,
                      color: AppTheme.muted,
                    ),
                  ),
                ),
                ..._familyResults.map(
                  (f) {
                    final count = f['memberCount'];
                    final admin = f['adminName']?.toString();
                    final subtitleParts = <String>[
                      if (count != null) '$count members',
                      if (admin != null && admin.isNotEmpty) 'Admin: $admin',
                      if ((f['hometown'] ?? '').toString().isNotEmpty)
                        f['hometown'].toString(),
                      if ((f['relationship'] ?? '').toString().isNotEmpty)
                        f['relationship'].toString(),
                    ];
                    return Card(
                      margin: const EdgeInsets.only(top: 8),
                      child: ListTile(
                        title: Text(
                          f['name']?.toString() ?? 'Family',
                          style: AppTheme.body(weight: FontWeight.w700),
                        ),
                        subtitle: subtitleParts.isEmpty
                            ? null
                            : Text(subtitleParts.join(' · ')),
                        trailing: TextButton(
                          onPressed: () => _joinFamily(f),
                          child: Text(
                            'Join',
                            style: AppTheme.body(
                              weight: FontWeight.w700,
                              color: AppTheme.forest,
                            ),
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ],
              if (_familyResults.isNotEmpty && _familySearchIsMember) ...[
                ..._familyResults.map(
                  (f) => Card(
                    margin: const EdgeInsets.only(top: 8),
                    child: ListTile(
                      leading: CircleAvatar(
                        backgroundColor: AppTheme.emerald100,
                        child: Icon(Icons.park, color: AppTheme.forest),
                      ),
                      title: Text(
                        f['name']?.toString() ?? 'Family',
                        style: AppTheme.body(weight: FontWeight.w700),
                      ),
                      subtitle: Text(
                        (f['relationship']?.toString().isNotEmpty == true)
                            ? f['relationship'].toString()
                            : 'Your family',
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
      const SizedBox(height: 12),
      TextButton(
        onPressed: () => context.go('/family/join'),
        child: Text(
          'Have an invite OTP?',
          style: AppTheme.body(color: AppTheme.muted),
        ),
      ),
    ];
  }
}

Widget _requiredLabel(String text) {
  return Text.rich(
    TextSpan(
      style: AppTheme.body(size: 12, weight: FontWeight.w700),
      children: [
        TextSpan(text: text),
        const TextSpan(
          text: ' *',
          style: TextStyle(
            color: Color(0xFFE11D48),
            fontWeight: FontWeight.w700,
          ),
        ),
      ],
    ),
  );
}

Widget _optionalLabel(String text) {
  return Text.rich(
    TextSpan(
      style: AppTheme.body(size: 12, weight: FontWeight.w700),
      children: [
        TextSpan(text: text),
        TextSpan(
          text: ' (optional)',
          style: AppTheme.body(size: 12, color: AppTheme.muted),
        ),
      ],
    ),
  );
}

/// Join-family request sheet — spaced fields, mobile validation, photo preview.
class _JoinFamilySheet extends StatefulWidget {
  const _JoinFamilySheet({
    required this.family,
    required this.initialName,
    required this.initialEmail,
    required this.initialPhone,
  });

  final Map<String, dynamic> family;
  final String initialName;
  final String initialEmail;
  final String initialPhone;

  @override
  State<_JoinFamilySheet> createState() => _JoinFamilySheetState();
}

class _JoinFamilySheetState extends State<_JoinFamilySheet> {
  late final TextEditingController _name;
  late final TextEditingController _email;
  late final TextEditingController _phone;
  late final TextEditingController _message;
  String? _photoPath;
  int? _photoBytes;
  String? _nameError;
  String? _phoneError;
  String? _emailError;
  String? _photoError;

  @override
  void initState() {
    super.initState();
    _name = TextEditingController(text: widget.initialName);
    _email = TextEditingController(text: widget.initialEmail);
    final phoneDigits = widget.initialPhone.replaceAll(RegExp(r'\D'), '');
    _phone = TextEditingController(
      text: phoneDigits.length > 10 ? phoneDigits.substring(0, 10) : phoneDigits,
    );
    _message = TextEditingController();
  }

  InputDecoration _fieldDecoration({
    required String hint,
    String? errorText,
    String? helperText,
    String? prefixText,
  }) {
    return InputDecoration(
      hintText: hint,
      errorText: errorText,
      helperText: helperText,
      helperMaxLines: 2,
      prefixText: prefixText,
      counterText: '',
      filled: true,
      fillColor: AppTheme.card,
      isDense: false,
      floatingLabelBehavior: FloatingLabelBehavior.never,
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 16),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: AppTheme.border),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: AppTheme.border),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: AppTheme.accent, width: 1.5),
      ),
      errorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: Color(0xFFE11D48)),
      ),
    );
  }

  @override
  void dispose() {
    _name.dispose();
    _email.dispose();
    _phone.dispose();
    _message.dispose();
    super.dispose();
  }

  void _onPhoneChanged(String v) {
    // Formatters already keep digits + caret; do not rewrite controller here
    // or the cursor jumps to the end on mid-number edits.
    final clipped = v.replaceAll(RegExp(r'\D'), '');
    setState(() {
      if (clipped.isEmpty) {
        _phoneError = null;
      } else if (clipped.length < 10) {
        _phoneError = 'Enter all 10 digits';
      } else if (!isValidIndianMobile(clipped)) {
        _phoneError = 'Enter a valid 10-digit mobile number';
      } else {
        _phoneError = null;
      }
    });
  }

  Future<void> _pickPhoto() async {
    final file = await ImagePicker().pickImage(source: ImageSource.gallery);
    if (file == null) return;
    final len = await file.length();
    if (len > 2 * 1024 * 1024) {
      setState(() {
        _photoError = 'Photo must be 2MB or less';
        _photoPath = null;
        _photoBytes = null;
      });
      return;
    }
    setState(() {
      _photoPath = file.path;
      _photoBytes = len;
      _photoError = null;
    });
  }

  void _clearPhoto() {
    setState(() {
      _photoPath = null;
      _photoBytes = null;
      _photoError = null;
    });
  }

  bool _validate() {
    String? nameError;
    String? phoneError;
    String? emailError;

    if (_name.text.trim().isEmpty) {
      nameError = 'Full name is required';
    }
    if (!isValidIndianMobile(_phone.text)) {
      phoneError = 'Enter a valid 10-digit mobile number';
    }
    final emailVal = _email.text.trim();
    if (emailVal.isNotEmpty &&
        !RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(emailVal)) {
      emailError = 'Enter a valid email address';
    }

    setState(() {
      _nameError = nameError;
      _phoneError = phoneError;
      _emailError = emailError;
    });
    return nameError == null && phoneError == null && emailError == null;
  }

  void _submit() {
    if (!_validate()) return;
    Navigator.pop(context, <String, String?>{
      'name': _name.text.trim(),
      'email': _email.text.trim(),
      'phone': _phone.text.replaceAll(RegExp(r'\D'), ''),
      'message': _message.text.trim(),
      'photoPath': _photoPath,
    });
  }

  @override
  Widget build(BuildContext context) {
    final familyName = widget.family['name']?.toString() ?? 'family';
    final adminName = widget.family['adminName']?.toString();
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    final maxSheetHeight = MediaQuery.sizeOf(context).height * 0.92;

    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: maxSheetHeight),
        child: Padding(
          padding: EdgeInsets.fromLTRB(16, 10, 16, 16 + bottomInset),
          child: SingleChildScrollView(
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Center(
                  child: Container(
                    width: 40,
                    height: 4,
                    decoration: BoxDecoration(
                      color: AppTheme.border,
                      borderRadius: BorderRadius.circular(999),
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                Text(
                  'Join $familyName',
                  style: AppTheme.display(size: 22),
                ),
                const SizedBox(height: 6),
                Text(
                  adminName != null && adminName.isNotEmpty
                      ? 'Admin: $adminName · they will approve your request'
                      : 'Family admin will approve your request',
                  style: AppTheme.body(size: 12, color: AppTheme.muted),
                ),
                const SizedBox(height: 8),
                Text(
                  '* Required fields',
                  style: AppTheme.body(
                    size: 11,
                    color: const Color(0xFFE11D48),
                    weight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 16),
                _requiredLabel('Your full name'),
                const SizedBox(height: 8),
                TextField(
                  controller: _name,
                  textInputAction: TextInputAction.next,
                  decoration: _fieldDecoration(
                    hint: 'As you want to appear',
                    errorText: _nameError,
                  ),
                  onChanged: (_) {
                    if (_nameError != null) setState(() => _nameError = null);
                  },
                ),
                const SizedBox(height: 18),
                _requiredLabel('Mobile number'),
                const SizedBox(height: 8),
                TextField(
                  controller: _phone,
                  keyboardType: TextInputType.number,
                  textInputAction: TextInputAction.next,
                  maxLength: 10,
                  inputFormatters: indianMobileInputFormatters,
                  decoration: _fieldDecoration(
                    hint: '10-digit mobile',
                    prefixText: '+91 ',
                    errorText: _phoneError,
                    helperText: 'Exactly 10 digits',
                  ),
                  onChanged: _onPhoneChanged,
                ),
                const SizedBox(height: 18),
                _optionalLabel('Email'),
                const SizedBox(height: 8),
                TextField(
                  controller: _email,
                  keyboardType: TextInputType.emailAddress,
                  textInputAction: TextInputAction.next,
                  decoration: _fieldDecoration(
                    hint: 'you@email.com',
                    errorText: _emailError,
                  ),
                  onChanged: (_) {
                    if (_emailError != null) {
                      setState(() => _emailError = null);
                    }
                  },
                ),
                const SizedBox(height: 18),
                _optionalLabel('Your photo'),
                const SizedBox(height: 8),
                Material(
                  color: AppTheme.softFill,
                  borderRadius: BorderRadius.circular(14),
                  child: InkWell(
                    onTap: _pickPhoto,
                    borderRadius: BorderRadius.circular(14),
                    child: Ink(
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: AppTheme.border),
                      ),
                      child: _photoPath != null
                          ? Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                ClipRRect(
                                  borderRadius: const BorderRadius.vertical(
                                    top: Radius.circular(13),
                                  ),
                                  child: ColoredBox(
                                    color: AppTheme.card,
                                    child: ConstrainedBox(
                                      constraints: const BoxConstraints(
                                        minHeight: 160,
                                        maxHeight: 320,
                                      ),
                                      child: Image.file(
                                        File(_photoPath!),
                                        width: double.infinity,
                                        fit: BoxFit.contain,
                                        errorBuilder: (_, __, ___) => SizedBox(
                                          height: 160,
                                          child: Icon(
                                            Icons.broken_image_outlined,
                                            color: AppTheme.muted,
                                            size: 36,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                                Padding(
                                  padding: const EdgeInsets.fromLTRB(
                                    12,
                                    10,
                                    12,
                                    10,
                                  ),
                                  child: Row(
                                    children: [
                                      Expanded(
                                        child: Text(
                                          'Photo preview${_photoBytes != null ? ' · ${(_photoBytes! / 1024).round()} KB' : ''}',
                                          style: AppTheme.body(
                                            size: 12,
                                            weight: FontWeight.w700,
                                          ),
                                        ),
                                      ),
                                      TextButton(
                                        onPressed: _pickPhoto,
                                        style: TextButton.styleFrom(
                                          padding: EdgeInsets.zero,
                                          minimumSize: Size.zero,
                                          tapTargetSize: MaterialTapTargetSize
                                              .shrinkWrap,
                                        ),
                                        child: Text(
                                          'Change',
                                          style: AppTheme.body(
                                            size: 12,
                                            weight: FontWeight.w700,
                                            color: AppTheme.forest,
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 10),
                                      TextButton(
                                        onPressed: _clearPhoto,
                                        style: TextButton.styleFrom(
                                          padding: EdgeInsets.zero,
                                          minimumSize: Size.zero,
                                          tapTargetSize: MaterialTapTargetSize
                                              .shrinkWrap,
                                        ),
                                        child: Text(
                                          'Remove',
                                          style: AppTheme.body(
                                            size: 12,
                                            weight: FontWeight.w700,
                                            color: const Color(0xFFE11D48),
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            )
                          : Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 22,
                              ),
                              child: Column(
                                children: [
                                  Icon(
                                    Icons.add_a_photo_outlined,
                                    size: 32,
                                    color: AppTheme.muted,
                                  ),
                                  const SizedBox(height: 8),
                                  Text(
                                    'Tap to select a clear face photo',
                                    style: AppTheme.body(
                                      size: 13,
                                      weight: FontWeight.w700,
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    'PNG/JPG · max 2MB · helps admin recognize you',
                                    textAlign: TextAlign.center,
                                    style: AppTheme.body(
                                      size: 11,
                                      color: AppTheme.muted,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                    ),
                  ),
                ),
                if (_photoError != null) ...[
                  const SizedBox(height: 8),
                  Text(
                    _photoError!,
                    style: AppTheme.body(
                      size: 12,
                      color: const Color(0xFFE11D48),
                    ),
                  ),
                ],
                const SizedBox(height: 18),
                _optionalLabel('Message to admin'),
                const SizedBox(height: 8),
                TextField(
                  controller: _message,
                  maxLines: 3,
                  minLines: 2,
                  textInputAction: TextInputAction.done,
                  decoration: _fieldDecoration(
                    hint: 'Who you are / how you know this family',
                  ),
                ),
                const SizedBox(height: 22),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: () => Navigator.pop(context),
                        child: const Text('Cancel'),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      flex: 2,
                      child: FilledButton(
                        onPressed: _submit,
                        child: const Text('Send join request'),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// OTP set-password sheet matching web Login.jsx (password field, cooldown, no bypass).
class _OtpPasswordSheet extends StatefulWidget {
  const _OtpPasswordSheet({
    required this.initialMethod,
    required this.initialPhone,
    required this.initialEmail,
    required this.onSuccess,
    this.autoSend = false,
  });

  final String initialMethod;
  final String initialPhone;
  final String initialEmail;
  final bool autoSend;
  final void Function(String loginId, String password) onSuccess;

  @override
  State<_OtpPasswordSheet> createState() => _OtpPasswordSheetState();
}

class _OtpPasswordSheetState extends State<_OtpPasswordSheet> {
  late String _method;
  final _phone = TextEditingController();
  final _email = TextEditingController();
  final _otp = TextEditingController();
  final _password = TextEditingController();
  final _confirm = TextEditingController();
  bool _otpSent = false;
  bool _sending = false;
  bool _saving = false;
  bool _obscure = true;
  bool _obscureConfirm = true;
  int _waitSeconds = 0;
  /// Backend OTP TTL (family OTP flows use 10 minutes).
  static const int _otpValidMinutes = 10;
  Timer? _waitTimer;
  String? _error;
  String? _successInfo;

  @override
  void initState() {
    super.initState();
    _method = widget.initialMethod;
    _phone.text = widget.initialPhone;
    _email.text = widget.initialEmail;
    if (widget.autoSend) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _sendOtp());
    }
  }

  @override
  void dispose() {
    _waitTimer?.cancel();
    _phone.dispose();
    _email.dispose();
    _otp.dispose();
    _password.dispose();
    _confirm.dispose();
    super.dispose();
  }

  void _startWait(int seconds) {
    _waitTimer?.cancel();
    setState(() => _waitSeconds = seconds);
    _waitTimer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted) {
        t.cancel();
        return;
      }
      if (_waitSeconds <= 1) {
        t.cancel();
        setState(() => _waitSeconds = 0);
      } else {
        setState(() => _waitSeconds -= 1);
      }
    });
  }

  Future<void> _sendOtp() async {
    if (_sending || _waitSeconds > 0) return;
    setState(() {
      _error = null;
      _successInfo = null;
      _sending = true;
    });
    try {
      final api = context.read<FamilyApiService>();
      if (_method == 'phone') {
        final phone = normalizeLoginIdentifier(_phone.text);
        if (!isValidIndianMobile(phone)) {
          setState(() => _error = 'Enter a valid 10-digit mobile number');
          return;
        }
        _phone.text = phone;
        final res = await api.requestPasswordOtp({'phone': phone});
        final msg = res.data is Map
            ? (res.data['message']?.toString() ?? 'OTP sent to your mobile')
            : 'OTP sent to your mobile';
        if (!mounted) return;
        setState(() {
          _otpSent = true;
          _successInfo =
              '$msg · Valid for $_otpValidMinutes minutes. Check SMS / messages.';
        });
        _startWait(60);
      } else {
        final email = _email.text.trim().toLowerCase();
        if (!RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(email)) {
          setState(() => _error = 'Enter a valid email');
          return;
        }
        _email.text = email;
        final res = await api.requestPasswordOtp({'email': email});
        final msg = res.data is Map
            ? (res.data['message']?.toString() ?? 'OTP sent to your email')
            : 'OTP sent to your email';
        if (!mounted) return;
        setState(() {
          _otpSent = true;
          _successInfo =
              '$msg · Valid for $_otpValidMinutes minutes. Check your inbox.';
        });
        _startWait(60);
      }
    } on ApiException catch (e) {
      final waitMs = e.data is Map ? e.data['waitMs'] : null;
      if (waitMs is num && waitMs > 0) {
        _startWait((waitMs / 1000).ceil());
      }
      setState(() {
        _error = e.userMessage;
        _successInfo = null;
      });
    } catch (e) {
      setState(() {
        _error = ApiException.sanitize(e);
        _successInfo = null;
      });
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _reset() async {
    if (_saving) return;
    final otp = _otp.text.replaceAll(RegExp(r'\D'), '');
    final password = _password.text;
    if (otp.length != 6) {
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
      _saving = true;
      _error = null;
    });
    try {
      final api = context.read<FamilyApiService>();
      final payload = <String, dynamic>{
        'otp': otp,
        'password': password,
        if (_method == 'phone')
          'phone': normalizeLoginIdentifier(_phone.text)
        else
          'email': _email.text.trim().toLowerCase(),
      };
      final res = await api.resetPasswordWithOtp(payload);
      final msg = res.data is Map
          ? (res.data['message']?.toString() ?? 'Password set. Sign in now.')
          : 'Password set. Sign in now.';
      final loginId = _method == 'phone'
          ? normalizeLoginIdentifier(_phone.text)
          : _email.text.trim().toLowerCase();
      if (!mounted) return;
      widget.onSuccess(loginId, password);
      Navigator.pop(context);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
    } on ApiException catch (e) {
      setState(() => _error = e.userMessage);
    } catch (e) {
      setState(() => _error = ApiException.sanitize(e));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  String get _countdownLabel {
    final m = (_waitSeconds ~/ 60).toString().padLeft(2, '0');
    final s = (_waitSeconds % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  @override
  Widget build(BuildContext context) {
    final keyboard = MediaQuery.viewInsetsOf(context).bottom;
    final bottomSafe = safeBottomInset(context);
    final maxH = MediaQuery.sizeOf(context).height * 0.9;

    return Padding(
      padding: EdgeInsets.only(bottom: keyboard),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: maxH),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
                child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Center(
                    child: Container(
                      width: 40,
                      height: 4,
                      decoration: BoxDecoration(
                        color: AppTheme.border,
                        borderRadius: BorderRadius.circular(999),
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),
                  Text(
                    'Reset password with OTP',
                    style: AppTheme.display(size: 20),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'We will send a 6-digit code. It stays valid for $_otpValidMinutes minutes.',
                    style: AppTheme.body(size: 12, color: AppTheme.muted),
                  ),
                  const SizedBox(height: 14),
                  SegmentedButton<String>(
                    segments: const [
                      ButtonSegment(
                        value: 'phone',
                        label: Text('Mobile'),
                        icon: Icon(Icons.smartphone),
                      ),
                      ButtonSegment(
                        value: 'email',
                        label: Text('Email'),
                        icon: Icon(Icons.mail_outline),
                      ),
                    ],
                    selected: {_method},
                    onSelectionChanged: (s) {
                      setState(() {
                        _method = s.first;
                        _otpSent = false;
                        _otp.clear();
                        _error = null;
                        _successInfo = null;
                        _waitTimer?.cancel();
                        _waitSeconds = 0;
                      });
                    },
                  ),
                  const SizedBox(height: 16),
                  if (_method == 'phone')
                    TextField(
                      controller: _phone,
                      keyboardType: TextInputType.phone,
                      maxLength: 10,
                      inputFormatters: indianMobileInputFormatters,
                      decoration: const InputDecoration(
                        labelText: 'Mobile',
                        prefixText: '+91 ',
                        counterText: '',
                      ),
                    )
                  else
                    TextField(
                      controller: _email,
                      keyboardType: TextInputType.emailAddress,
                      decoration: const InputDecoration(labelText: 'Email'),
                    ),
                  const SizedBox(height: 14),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton(
                      onPressed:
                          (_sending || _waitSeconds > 0) ? null : _sendOtp,
                      child: _sending
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child:
                                  CircularProgressIndicator(strokeWidth: 2),
                            )
                          : Text(
                              _waitSeconds > 0
                                  ? 'Resend OTP in $_countdownLabel'
                                  : _otpSent
                                      ? 'Resend OTP'
                                      : 'Send OTP',
                            ),
                    ),
                  ),
                  if (_successInfo != null) ...[
                    const SizedBox(height: 12),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: const Color(0xFFECFDF5),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: const Color(0xFFA7F3D0)),
                      ),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Icon(
                            Icons.check_circle_rounded,
                            color: Color(0xFF059669),
                            size: 22,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              _successInfo!,
                              style: AppTheme.body(
                                size: 13,
                                weight: FontWeight.w600,
                                color: const Color(0xFF065F46),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                  if (_error != null) ...[
                    const SizedBox(height: 12),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: const Color(0xFFFFF1F2),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: const Color(0xFFFECDD3)),
                      ),
                      child: Text(
                        _error!,
                        style: AppTheme.body(
                          size: 13,
                          weight: FontWeight.w600,
                          color: const Color(0xFFBE123C),
                        ),
                      ),
                    ),
                  ],
                  if (_otpSent) ...[
                    const SizedBox(height: 20),
                    Text(
                      'Enter OTP & new password',
                      style: AppTheme.body(
                        size: 13,
                        weight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: _otp,
                      keyboardType: TextInputType.number,
                      maxLength: 6,
                      textInputAction: TextInputAction.next,
                      decoration: const InputDecoration(
                        labelText: 'OTP',
                        hintText: '6-digit code',
                        counterText: '',
                      ),
                      inputFormatters: otpDigitInputFormatters(maxLength: 6),
                    ),
                    const SizedBox(height: 16),
                    TextField(
                      controller: _password,
                      obscureText: _obscure,
                      textInputAction: TextInputAction.next,
                      decoration: InputDecoration(
                        labelText: 'New password',
                        hintText: 'At least 8 characters',
                        suffixIcon: IconButton(
                          onPressed: () =>
                              setState(() => _obscure = !_obscure),
                          icon: Icon(
                            _obscure
                                ? Icons.visibility_outlined
                                : Icons.visibility_off_outlined,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                    TextField(
                      controller: _confirm,
                      obscureText: _obscureConfirm,
                      textInputAction: TextInputAction.done,
                      onSubmitted: (_) {
                        if (!_saving) _reset();
                      },
                      decoration: InputDecoration(
                        labelText: 'Confirm password',
                        suffixIcon: IconButton(
                          onPressed: () => setState(
                            () => _obscureConfirm = !_obscureConfirm,
                          ),
                          icon: Icon(
                            _obscureConfirm
                                ? Icons.visibility_outlined
                                : Icons.visibility_off_outlined,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                  ],
                ],
              ),
            ),
          ),
          if (_otpSent)
            Container(
              width: double.infinity,
              padding: EdgeInsets.fromLTRB(16, 10, 16, 12 + bottomSafe),
              decoration: BoxDecoration(
                color: AppTheme.canvas,
                border: Border(top: BorderSide(color: AppTheme.borderSoft)),
              ),
              child: SizedBox(
                width: double.infinity,
                child: FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: const Color(0xFF1F2A24),
                    foregroundColor: Colors.white,
                    minimumSize: const Size.fromHeight(48),
                  ),
                  onPressed: _saving ? null : _reset,
                  child: _saving
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : const Text('Reset password'),
                ),
              ),
            )
          else
            SizedBox(height: 8 + bottomSafe),
          ],
        ),
      ),
    );
  }
}

class _TabBtn extends StatelessWidget {
  const _TabBtn({
    required this.label,
    required this.selected,
    required this.onTap,
    this.icon,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final fg = selected ? Colors.white : AppTheme.ink;
    return Expanded(
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          height: 40,
          alignment: Alignment.center,
          padding: const EdgeInsets.symmetric(horizontal: 4),
          decoration: BoxDecoration(
            color: selected ? const Color(0xFF2D5A42) : Colors.transparent,
            borderRadius: BorderRadius.circular(10),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            mainAxisSize: MainAxisSize.min,
            children: [
              if (icon != null) ...[
                Icon(icon, size: 13, color: fg),
                const SizedBox(width: 3),
              ],
              Flexible(
                child: Text(
                  label,
                  textAlign: TextAlign.center,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTheme.body(
                    size: 10,
                    weight: FontWeight.w700,
                    color: fg,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
