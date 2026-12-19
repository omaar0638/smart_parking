import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:google_sign_in/google_sign_in.dart';

import '../../core/app_config.dart';
import '../../core/app_localizations.dart';
import '../../models/user_model.dart';
import '../../services/auth_service.dart';
import '../../widgets/language_switcher.dart';
import '../splash_screen.dart';
import 'register_screen.dart';

enum _AuthAction {
  none,
  google,
  guest,
  email,
}

/// Material 3 Welcome & Authentication screen supporting Google Sign-In,
/// Anonymous Guest access, and secondary Email/Password login.
class LoginScreen extends StatefulWidget {
  /// Optional injected [AuthService] instance.
  final AuthService? authService;

  /// Whether Firebase is initialized and ready for live authentication calls.
  final bool firebaseAvailable;

  /// Optional callback invoked when a user signs in.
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

  bool _showEmailForm = false;
  bool _obscurePassword = true;
  _AuthAction _activeAction = _AuthAction.none;
  String? _errorMessage;
  AuthService? _ownedAuthService;

  bool get _isSubmitting => _activeAction != _AuthAction.none;
  bool get _useAuthService =>
      widget.authService != null || widget.firebaseAvailable;
  AuthService get _authService =>
      widget.authService ?? (_ownedAuthService ??= AuthService());

  @override
  void dispose() {
    _emailController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  Future<void> _handleGoogleSignIn() async {
    if (_isSubmitting) return;
    FocusScope.of(context).unfocus();
    final l10n = AppLocalizations.of(context);

    if (!_useAuthService) {
      setState(() {
        _errorMessage = l10n.t('googleSignInFailed');
      });
      return;
    }

    setState(() {
      _activeAction = _AuthAction.google;
      _errorMessage = null;
    });

    try {
      final profile = await _authService.signInWithGoogle();
      if (!mounted) return;
      if (profile != null) {
        widget.onSignedIn?.call(profile);
      }
    } on GoogleSignInException catch (error) {
      if (!mounted) return;
      if (error.code != GoogleSignInExceptionCode.canceled) {
        setState(() {
          _errorMessage = l10n.t('googleSignInFailed');
        });
      }
    } on FirebaseAuthException catch (error) {
      if (!mounted) return;
      setState(() {
        _errorMessage = AuthService.getReadableErrorMessage(
          error,
          languageCode: l10n.languageCode,
        );
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _errorMessage = l10n.t('googleSignInFailed');
      });
    } finally {
      if (mounted) {
        setState(() {
          _activeAction = _AuthAction.none;
        });
      }
    }
  }

  Future<void> _handleGuestSignIn() async {
    if (_isSubmitting) return;
    FocusScope.of(context).unfocus();
    final l10n = AppLocalizations.of(context);

    if (!_useAuthService) {
      final localGuest = UserModel(
        uid: 'guest_local_01',
        fullName: l10n.t('guestProfileName'),
        email: '',
        phone: '',
        plateNumber: '',
        role: UserRole.driver,
        directoryRole: 'guest',
        isOnline: true,
        lastActiveAt: DateTime.now().toUtc(),
        createdAt: DateTime.now().toUtc(),
      );
      widget.onSignedIn?.call(localGuest);
      return;
    }

    setState(() {
      _activeAction = _AuthAction.guest;
      _errorMessage = null;
    });

    try {
      final guestProfile = await _authService.signInAsGuest();
      if (!mounted) return;
      widget.onSignedIn?.call(guestProfile);
    } on FirebaseAuthException catch (error) {
      if (!mounted) return;
      setState(() {
        if (error.code == 'operation-not-allowed' ||
            error.code == 'admin-restricted-operation') {
          _errorMessage = l10n.t('guestAuthDisabledError');
        } else {
          _errorMessage = AuthService.getReadableErrorMessage(
            error,
            languageCode: l10n.languageCode,
          );
        }
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _errorMessage = l10n.t('signInGenericError');
      });
    } finally {
      if (mounted) {
        setState(() {
          _activeAction = _AuthAction.none;
        });
      }
    }
  }

  Future<void> _handleEmailSignIn() async {
    if (_isSubmitting) return;
    FocusScope.of(context).unfocus();
    if (!(_formKey.currentState?.validate() ?? false)) {
      return;
    }

    final l10n = AppLocalizations.of(context);
    final normalizedEmail = _emailController.text.trim().toLowerCase();

    if (!_useAuthService) {
      final isOwnerUser = AppConfig.isOwnerEmail(normalizedEmail);
      final localUser = UserModel(
        uid: isOwnerUser ? 'owner_local_01' : 'driver_local_01',
        fullName: isOwnerUser ? 'Parq Owner' : normalizedEmail.split('@').first,
        email: normalizedEmail,
        phone: '',
        plateNumber: '',
        role: UserRole.driver,
        directoryRole: isOwnerUser ? 'owner' : 'user',
        isOnline: true,
        lastActiveAt: DateTime.now().toUtc(),
        createdAt: DateTime.now().toUtc(),
      );
      widget.onSignedIn?.call(localUser);
      return;
    }

    setState(() {
      _activeAction = _AuthAction.email;
      _errorMessage = null;
    });

    try {
      final profile = await _authService.signIn(
        email: normalizedEmail,
        password: _passwordController.text,
      );
      if (!mounted) return;
      widget.onSignedIn?.call(profile);
    } on FirebaseAuthException catch (error) {
      if (!mounted) return;
      setState(() {
        _errorMessage = AuthService.getReadableErrorMessage(
          error,
          languageCode: l10n.languageCode,
        );
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _errorMessage = l10n.t('signInGenericError');
      });
    } finally {
      if (mounted) {
        setState(() {
          _activeAction = _AuthAction.none;
        });
      }
    }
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
    final l10n = AppLocalizations.of(context);
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return Directionality(
      textDirection: l10n.textDirection,
      child: Scaffold(
        body: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(24, 14, 24, 28),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 440),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Align(
                      alignment: AlignmentDirectional.centerEnd,
                      child: LanguageMenuButton(
                        buttonKey: Key('login_language_switcher'),
                        itemKeyPrefix: 'login_lang',
                        pillStyle: true,
                      ),
                    ),
                    const SizedBox(height: 12),
                    Center(
                      child: Column(
                        children: [
                          const ParqEmblem(
                            size: 80,
                            borderRadius: 20,
                          ),
                          const SizedBox(height: 12),
                          Text(
                            l10n.t('appName'),
                            style: textTheme.titleLarge?.copyWith(
                              fontWeight: FontWeight.w800,
                              letterSpacing: -0.4,
                            ),
                          ),
                          Text(
                            l10n.t('appTagline'),
                            style: textTheme.bodySmall?.copyWith(
                              color: colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 20),
                    Text(
                      l10n.t('welcomeTitle'),
                      style: textTheme.headlineMedium?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 6),
                    Text(
                      l10n.t('welcomeSubtitle'),
                      style: textTheme.bodyMedium?.copyWith(
                        color: colorScheme.onSurfaceVariant,
                      ),
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 24),
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(22),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            if (_errorMessage != null) ...[
                              Container(
                                key: const Key('login_error_banner'),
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
                            FilledButton.icon(
                              key: const Key('continue_with_google_button'),
                              onPressed:
                                  _isSubmitting ? null : _handleGoogleSignIn,
                              icon: _activeAction == _AuthAction.google
                                  ? const SizedBox(
                                      width: 18,
                                      height: 18,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2.2,
                                        color: Colors.white,
                                      ),
                                    )
                                  : const Icon(Icons.login_rounded),
                              label: Text(l10n.t('continueWithGoogle')),
                            ),
                            const SizedBox(height: 12),
                            OutlinedButton.icon(
                              key: const Key('continue_as_guest_button'),
                              onPressed:
                                  _isSubmitting ? null : _handleGuestSignIn,
                              icon: _activeAction == _AuthAction.guest
                                  ? SizedBox(
                                      width: 18,
                                      height: 18,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2.2,
                                        color: colorScheme.primary,
                                      ),
                                    )
                                  : const Icon(Icons.person_outline_rounded),
                              label: Text(l10n.t('continueAsGuest')),
                            ),
                            const SizedBox(height: 12),
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Icon(
                                  Icons.sync_rounded,
                                  size: 16,
                                  color: colorScheme.onSurfaceVariant,
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    l10n.t('googleSyncNote'),
                                    style: textTheme.bodySmall?.copyWith(
                                      color: colorScheme.onSurfaceVariant,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 12),
                            const Divider(height: 12),
                            TextButton.icon(
                              key: const Key('toggle_email_signin_button'),
                              onPressed: _isSubmitting
                                  ? null
                                  : () {
                                      setState(() {
                                        _showEmailForm = !_showEmailForm;
                                        _errorMessage = null;
                                      });
                                    },
                              icon: Icon(
                                _showEmailForm
                                    ? Icons.expand_less_rounded
                                    : Icons.email_outlined,
                                size: 19,
                              ),
                              label: Text(
                                _showEmailForm
                                    ? l10n.t('hideEmailSignIn')
                                    : l10n.t('signInWithEmail'),
                              ),
                            ),
                            if (_showEmailForm) ...[
                              const SizedBox(height: 12),
                              Form(
                                key: _formKey,
                                child: Column(
                                  key: const Key('email_signin_form'),
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: [
                                    TextFormField(
                                      key: const Key('email_signin_field'),
                                      controller: _emailController,
                                      keyboardType: TextInputType.emailAddress,
                                      textInputAction: TextInputAction.next,
                                      autofillHints: const [
                                        AutofillHints.email,
                                      ],
                                      decoration: InputDecoration(
                                        labelText: l10n.t('emailAddress'),
                                        hintText: l10n.t('emailHint'),
                                        prefixIcon:
                                            const Icon(Icons.email_outlined),
                                      ),
                                      validator: (value) {
                                        final trimmed = value?.trim() ?? '';
                                        if (trimmed.isEmpty) {
                                          return l10n.t('emailRequired');
                                        }
                                        final emailRegex = RegExp(
                                          r'^[^@\s]+@[^@\s]+\.[^@\s]+$',
                                        );
                                        if (!emailRegex.hasMatch(trimmed)) {
                                          return l10n.t('emailInvalid');
                                        }
                                        return null;
                                      },
                                    ),
                                    const SizedBox(height: 14),
                                    TextFormField(
                                      key: const Key('password_signin_field'),
                                      controller: _passwordController,
                                      obscureText: _obscurePassword,
                                      textInputAction: TextInputAction.done,
                                      autofillHints: const [
                                        AutofillHints.password,
                                      ],
                                      onFieldSubmitted: (_) =>
                                          _handleEmailSignIn(),
                                      decoration: InputDecoration(
                                        labelText: l10n.t('passwordLabel'),
                                        hintText: l10n.t('passwordHint'),
                                        prefixIcon:
                                            const Icon(Icons.lock_outline),
                                        suffixIcon: IconButton(
                                          tooltip: _obscurePassword
                                              ? l10n.t('showPassword')
                                              : l10n.t('hidePassword'),
                                          onPressed: () {
                                            setState(() {
                                              _obscurePassword =
                                                  !_obscurePassword;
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
                                          return l10n.t('passwordRequired');
                                        }
                                        if (value.length < 6) {
                                          return l10n.t('passwordTooShort');
                                        }
                                        return null;
                                      },
                                    ),
                                    const SizedBox(height: 18),
                                    FilledButton(
                                      key: const Key('email_signin_submit'),
                                      onPressed: _isSubmitting
                                          ? null
                                          : _handleEmailSignIn,
                                      child: _activeAction == _AuthAction.email
                                          ? const SizedBox(
                                              width: 22,
                                              height: 22,
                                              child: CircularProgressIndicator(
                                                strokeWidth: 2.4,
                                                color: Colors.white,
                                              ),
                                            )
                                          : Text(l10n.t('signInButton')),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                    Wrap(
                      alignment: WrapAlignment.center,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          l10n.t('noAccountPrompt'),
                          style: textTheme.bodyMedium?.copyWith(
                            color: colorScheme.onSurfaceVariant,
                          ),
                        ),
                        TextButton(
                          onPressed: _isSubmitting ? null : _openRegisterScreen,
                          child: Text(l10n.t('createAccount')),
                        ),
                      ],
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
