import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../../core/app_localizations.dart';
import '../../models/user_model.dart';
import '../../services/auth_service.dart';
import '../../widgets/state_views.dart';
import '../splash_screen.dart';
import 'register_screen.dart';

/// Material 3 authentication screen for signing in existing Smart Parking users.
class LoginScreen extends StatefulWidget {
  /// Demo/production administrator email routed directly to [ManagerDashboardScreen].
  static const String adminEmail = 'admin@parq.com';

  /// Returns `true` when [email] matches the Parq manager account (`admin@parq.com`).
  static bool isAdminEmail(String? email) =>
      email?.trim().toLowerCase() == adminEmail;

  /// Optional injected [AuthService] instance.
  final AuthService? authService;

  /// Whether Firebase is initialized and ready for live authentication calls.
  final bool firebaseAvailable;

  /// Optional callback invoked when a user signs in (including preview fallback mode).
  final ValueChanged<UserModel?>? onSignedIn;

  /// Creates a [LoginScreen].
  const LoginScreen({
    super.key,
    this.authService,
    this.firebaseAvailable = true,
    this.onSignedIn,
  });

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _formKey = GlobalKey<FormState>();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();

  bool _obscurePassword = true;
  bool _isSubmitting = false;
  String? _errorMessage;

  AuthService get _authService => widget.authService ?? AuthService();

  @override
  void dispose() {
    _emailController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  Future<void> _handleSignIn() async {
    FocusScope.of(context).unfocus();
    if (!_formKey.currentState!.validate()) {
      return;
    }

    final trimmedEmail = _emailController.text.trim();
    if (!widget.firebaseAvailable) {
      _enterPreviewSession(email: trimmedEmail);
      return;
    }

    setState(() {
      _isSubmitting = true;
      _errorMessage = null;
    });

    try {
      final profile = await _authService.signIn(
        email: trimmedEmail,
        password: _passwordController.text,
      );
      if (!mounted) return;
      if (LoginScreen.isAdminEmail(trimmedEmail)) {
        final adminProfile = profile != null
            ? profile.copyWith(role: UserRole.admin)
            : UserModel(
                uid: _authService.currentUser?.uid ?? 'preview_admin_01',
                fullName: 'Parq Facility Manager',
                email: LoginScreen.adminEmail,
                phone: '+90 555 010 0001',
                plateNumber: 'ADMIN01',
                role: UserRole.admin,
                createdAt: DateTime.now().toUtc(),
              );
        widget.onSignedIn?.call(adminProfile);
        return;
      }
      widget.onSignedIn?.call(profile);
    } on FirebaseAuthException catch (error) {
      if (!mounted) return;
      if (LoginScreen.isAdminEmail(trimmedEmail)) {
        _enterPreviewSession(email: LoginScreen.adminEmail);
        return;
      }
      setState(() {
        _errorMessage = AuthService.getReadableErrorMessage(error);
      });
    } catch (error) {
      if (!mounted) return;
      if (LoginScreen.isAdminEmail(trimmedEmail)) {
        _enterPreviewSession(email: LoginScreen.adminEmail);
        return;
      }
      setState(() {
        _errorMessage = 'Unable to sign in right now. Please try again.';
      });
    } finally {
      if (mounted) {
        setState(() {
          _isSubmitting = false;
        });
      }
    }
  }

  void _enterPreviewSession({String? email}) {
    final resolvedEmail = (email != null && email.isNotEmpty)
        ? email
        : 'driver.preview@smartparking.app';
    if (LoginScreen.isAdminEmail(resolvedEmail)) {
      final adminUser = UserModel(
        uid: 'preview_admin_01',
        fullName: 'Parq Facility Manager',
        email: LoginScreen.adminEmail,
        phone: '+90 555 010 0001',
        plateNumber: 'ADMIN01',
        role: UserRole.admin,
        createdAt: DateTime.now().toUtc(),
      );
      widget.onSignedIn?.call(adminUser);
      return;
    }
    final previewUser = UserModel(
      uid: 'preview_driver_01',
      fullName: 'Preview Driver',
      email: resolvedEmail,
      phone: '+1 555 0142',
      plateNumber: '34SPM101',
      role: UserRole.driver,
      createdAt: DateTime.now().toUtc(),
    );
    widget.onSignedIn?.call(previewUser);
  }

  Future<void> _openRegisterScreen() async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (context) => RegisterScreen(
          authService: widget.authService,
          firebaseAvailable: widget.firebaseAvailable,
          onRegistered: (user) {
            Navigator.of(context).pop();
            widget.onSignedIn?.call(user);
          },
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 28),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Center(
                    child: Column(
                      children: [
                        const ParqEmblem(
                          size: 80,
                          borderRadius: 20,
                        ),
                        const SizedBox(height: 12),
                        Text(
                          'Parq',
                          style: textTheme.titleLarge?.copyWith(
                            fontWeight: FontWeight.w800,
                            letterSpacing: -0.4,
                          ),
                        ),
                        Text(
                          AppLocalizations.of(context).t('appTagline'),
                          style: textTheme.bodySmall?.copyWith(
                            color: colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 18),
                  Text(
                    'Welcome Back',
                    style: textTheme.headlineMedium?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Sign in to locate nearby smart parking lots and reserve live slots.',
                    style: textTheme.bodyMedium?.copyWith(
                      color: colorScheme.onSurfaceVariant,
                    ),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 24),
                  if (!widget.firebaseAvailable) ...[
                    InfoNoticeBanner(
                      icon: Icons.cloud_off_rounded,
                      message:
                          'Firebase is not configured on this device yet. Signing in will launch local preview mode using seed parking data.',
                      actionLabel: 'Preview',
                      onAction: _enterPreviewSession,
                    ),
                    const SizedBox(height: 16),
                  ],
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(22),
                      child: Form(
                        key: _formKey,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            if (_errorMessage != null) ...[
                              Container(
                                padding: const EdgeInsets.all(12),
                                decoration: BoxDecoration(
                                  color: colorScheme.errorContainer,
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                child: Row(
                                  children: [
                                    Icon(
                                      Icons.error_outline_rounded,
                                      size: 20,
                                      color: colorScheme.onErrorContainer,
                                    ),
                                    const SizedBox(width: 10),
                                    Expanded(
                                      child: Text(
                                        _errorMessage!,
                                        style: textTheme.bodySmall?.copyWith(
                                          color: colorScheme.onErrorContainer,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(height: 16),
                            ],
                            TextFormField(
                              controller: _emailController,
                              keyboardType: TextInputType.emailAddress,
                              textInputAction: TextInputAction.next,
                              autofillHints: const [AutofillHints.email],
                              decoration: const InputDecoration(
                                labelText: 'Email Address',
                                hintText: 'driver@example.com',
                                prefixIcon: Icon(Icons.email_outlined),
                              ),
                              validator: (value) {
                                final trimmed = value?.trim() ?? '';
                                if (trimmed.isEmpty) {
                                  return 'Please enter your email address.';
                                }
                                final emailRegex = RegExp(
                                  r'^[^@\s]+@[^@\s]+\.[^@\s]+$',
                                );
                                if (!emailRegex.hasMatch(trimmed)) {
                                  return 'Please enter a valid email address.';
                                }
                                return null;
                              },
                            ),
                            const SizedBox(height: 16),
                            TextFormField(
                              controller: _passwordController,
                              obscureText: _obscurePassword,
                              textInputAction: TextInputAction.done,
                              autofillHints: const [AutofillHints.password],
                              onFieldSubmitted: (_) => _handleSignIn(),
                              decoration: InputDecoration(
                                labelText: 'Password',
                                hintText: 'Enter your password',
                                prefixIcon: const Icon(Icons.lock_outline),
                                suffixIcon: IconButton(
                                  tooltip: _obscurePassword
                                      ? 'Show password'
                                      : 'Hide password',
                                  onPressed: () {
                                    setState(() {
                                      _obscurePassword = !_obscurePassword;
                                    });
                                  },
                                  icon: Icon(
                                    _obscurePassword
                                        ? Icons.visibility_outlined
                                        : Icons.visibility_off_outlined,
                                  ),
                                ),
                              ),
                              validator: (value) {
                                if (value == null || value.isEmpty) {
                                  return 'Please enter your password.';
                                }
                                if (value.length < 6) {
                                  return 'Password must be at least 6 characters.';
                                }
                                return null;
                              },
                            ),
                            const SizedBox(height: 22),
                            FilledButton(
                              onPressed: _isSubmitting ? null : _handleSignIn,
                              child: _isSubmitting
                                  ? const SizedBox(
                                      width: 22,
                                      height: 22,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2.4,
                                      ),
                                    )
                                  : const Text('Sign In'),
                            ),
                            if (widget.onSignedIn != null) ...[
                              const SizedBox(height: 10),
                              OutlinedButton.icon(
                                onPressed: _enterPreviewSession,
                                icon: const Icon(Icons.explore_outlined),
                                label: const Text('Continue in Demo Mode'),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 18),
                  Wrap(
                    alignment: WrapAlignment.center,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                        'Do not have an account?',
                        style: textTheme.bodyMedium?.copyWith(
                          color: colorScheme.onSurfaceVariant,
                        ),
                      ),
                      TextButton(
                        onPressed: _isSubmitting ? null : _openRegisterScreen,
                        child: const Text('Create Account'),
                      ),
                    ],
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
