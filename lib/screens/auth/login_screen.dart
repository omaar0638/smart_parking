import 'dart:math' as math;

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:google_sign_in/google_sign_in.dart';

import '../../core/app_config.dart';
import '../../core/app_localizations.dart';
import '../../core/app_state_controller.dart';
import '../../models/user_model.dart';
import '../../services/auth_service.dart';
import '../../widgets/app_theme.dart';
import '../../widgets/language_switcher.dart';
import '../home/main_shell_screen.dart';
import '../splash_screen.dart';
import 'register_screen.dart';

enum _AuthAction {
  none,
  google,
  apple,
  guest,
  email,
}

/// Reference-faithful Parq Sign In screen featuring the centered `Q` logo,
/// `Parq.` wordmark, `Welcome Back` heading, dark blue-gray `Email Address`
/// and `Password` inputs, neon-green `Sign In` button, `or` divider,
/// `Continue with Google` and `Continue with Apple` outlined buttons, and
/// `Don't have an account? Sign Up` footer.
class LoginScreen extends StatefulWidget {
  /// Optional injected [AuthService] instance.
  final AuthService? authService;

  /// Whether Firebase is initialized and ready for live authentication calls.
  final bool firebaseAvailable;

  /// Optional callback invoked when a user signs in.
  final ValueChanged<UserModel?>? onSignedIn;

  /// Optional callback invoked when the user continues as a local guest.
  final ValueChanged<UserModel>? onGuestSignedIn;

  /// Whether map views should mount the native map tile view.
  final bool enableNativeMapView;

  /// Optional callback invoked when tapping the top-left Back (`<`) arrow.
  final VoidCallback? onBack;

  /// Creates a [LoginScreen].
  const LoginScreen({
    super.key,
    this.authService,
    this.firebaseAvailable = true,
    this.onSignedIn,
    this.onGuestSignedIn,
    this.enableNativeMapView = true,
    this.onBack,
  });

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _formKey = GlobalKey<FormState>();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();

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

  void _handleBack() {
    if (widget.onBack != null) {
      widget.onBack!();
      return;
    }
    Navigator.maybePop(context);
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

  Future<void> _handleAppleSignIn() async {
    if (_isSubmitting) return;
    FocusScope.of(context).unfocus();
    final l10n = AppLocalizations.of(context);

    if (!_useAuthService) {
      final localAppleUser = UserModel(
        uid: 'apple_local_01',
        fullName: 'Apple User',
        email: 'apple.driver@parq.app',
        phone: '',
        plateNumber: '',
        role: UserRole.driver,
        directoryRole: 'user',
        isOnline: true,
        lastActiveAt: DateTime.now().toUtc(),
        createdAt: DateTime.now().toUtc(),
      );
      widget.onSignedIn?.call(localAppleUser);
      return;
    }

    setState(() {
      _activeAction = _AuthAction.apple;
      _errorMessage = null;
    });

    try {
      final credential = await FirebaseAuth.instance.signInWithProvider(
        AppleAuthProvider(),
      );
      final user = credential.user;
      if (!mounted) return;
      if (user != null) {
        final profile = await _authService.upsertUserDirectoryProfile(user);
        if (!mounted) return;
        widget.onSignedIn?.call(profile);
      }
    } on FirebaseAuthException catch (error) {
      if (!mounted) return;
      setState(() {
        if (error.code == 'operation-not-allowed' ||
            error.code == 'unimplemented') {
          _errorMessage = l10n.t('appleSignInUnavailable');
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
        _errorMessage = l10n.t('appleSignInUnavailable');
      });
    } finally {
      if (mounted) {
        setState(() {
          _activeAction = _AuthAction.none;
        });
      }
    }
  }

  void _handleGuestSignIn() {
    if (_isSubmitting) return;
    FocusScope.of(context).unfocus();
    final l10n = AppLocalizations.of(context);
    final now = DateTime.now().toUtc();
    final localGuest = UserModel(
      uid: 'guest_local_01',
      fullName: l10n.t('guestProfileName'),
      email: '',
      phone: '',
      plateNumber: '',
      role: UserRole.driver,
      directoryRole: 'guest',
      isOnline: true,
      lastActiveAt: now,
      createdAt: now,
    );

    AppStateScope.maybeOf(context)?.syncFromUser(
      localGuest,
      isGuestOverride: true,
    );

    if (widget.onGuestSignedIn != null) {
      widget.onGuestSignedIn!(localGuest);
      return;
    }
    if (widget.onSignedIn != null) {
      widget.onSignedIn!(localGuest);
      return;
    }

    Navigator.of(context).pushReplacement(
      PageRouteBuilder<void>(
        transitionDuration: const Duration(milliseconds: 300),
        pageBuilder: (routeContext, _, _) => MainShellScreen(
          firebaseAvailable: widget.firebaseAvailable,
          currentUserProfile: localGuest,
          enableNativeMapView: widget.enableNativeMapView,
          onSignedOut: () {
            AppStateScope.maybeOf(routeContext)?.resetUserSession();
            Navigator.of(routeContext).pushReplacement(
              MaterialPageRoute<void>(
                builder: (_) => LoginScreen(
                  authService: widget.authService,
                  firebaseAvailable: widget.firebaseAvailable,
                  enableNativeMapView: widget.enableNativeMapView,
                ),
              ),
            );
          },
        ),
        transitionsBuilder: (_, animation, _, child) =>
            FadeTransition(opacity: animation, child: child),
      ),
    );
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
      PageRouteBuilder<void>(
        transitionDuration: const Duration(milliseconds: 280),
        pageBuilder: (_, _, _) => RegisterScreen(
          authService: widget.authService,
          firebaseAvailable: widget.firebaseAvailable,
          onRegistered: (user) {
            Navigator.of(context).pop();
            widget.onSignedIn?.call(user);
          },
        ),
        transitionsBuilder: (_, animation, _, child) {
          return FadeTransition(opacity: animation, child: child);
        },
      ),
    );
  }

  InputDecoration _darkInputDecoration({
    required String hintText,
    required Widget prefixIcon,
    Widget? suffixIcon,
  }) {
    final baseBorder = OutlineInputBorder(
      borderRadius: BorderRadius.circular(12),
      borderSide: const BorderSide(color: AppTheme.authFieldBorder, width: 1),
    );
    return InputDecoration(
      filled: true,
      fillColor: AppTheme.authFieldFill,
      hintText: hintText,
      hintStyle: const TextStyle(
        color: Color(0xFF9CA3AF),
        fontSize: 14.5,
        fontWeight: FontWeight.w400,
      ),
      prefixIcon: prefixIcon,
      suffixIcon: suffixIcon,
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 15),
      border: baseBorder,
      enabledBorder: baseBorder,
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: AppTheme.neonAccent, width: 1.3),
      ),
      errorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: AppTheme.occupiedColor, width: 1.2),
      ),
      focusedErrorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: AppTheme.occupiedColor, width: 1.4),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    const bg = AppTheme.openingCanvas;
    const textPrimary = Colors.white;
    const textMuted = Color(0xFF9CA3AF);

    final socialButtonStyle = OutlinedButton.styleFrom(
      backgroundColor: const Color(0xFF0D1117),
      foregroundColor: textPrimary,
      side: const BorderSide(color: Color(0xFF2B333E), width: 1),
      minimumSize: const Size.fromHeight(50),
      padding: const EdgeInsets.symmetric(horizontal: 16),
      shape: const StadiumBorder(),
      textStyle: const TextStyle(
        fontSize: 14.5,
        fontWeight: FontWeight.w600,
      ),
    );

    return Directionality(
      textDirection: l10n.textDirection,
      child: Theme(
        data: AppTheme.themeFor(
          Brightness.dark,
          languageCode: l10n.languageCode,
        ),
        child: Scaffold(
          backgroundColor: bg,
          body: SafeArea(
            child: Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(22, 8, 22, 24),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 420),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          if (widget.onBack != null || Navigator.canPop(context))
                            IconButton(
                              key: const Key('login_back_button'),
                              tooltip: l10n.t('back'),
                              onPressed: _handleBack,
                              icon: const Icon(
                                Icons.chevron_left_rounded,
                                size: 28,
                                color: textPrimary,
                              ),
                            ),
                          const Spacer(),
                          const Opacity(
                            opacity: 0.72,
                            child: LanguageMenuButton(
                              buttonKey: Key('login_language_switcher'),
                              itemKeyPrefix: 'login_lang',
                              pillStyle: false,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 2),
                      Center(
                        child: Column(
                          children: [
                            const ParqEmblem(
                              size: 86,
                              borderRadius: 0,
                              seamlessDarkFade: true,
                            ),
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              crossAxisAlignment: CrossAxisAlignment.baseline,
                              textBaseline: TextBaseline.alphabetic,
                              children: const [
                                Text(
                                  'Parq',
                                  style: TextStyle(
                                    color: textPrimary,
                                    fontSize: 30,
                                    fontWeight: FontWeight.w800,
                                    letterSpacing: -0.6,
                                    height: 1.05,
                                  ),
                                ),
                                Text(
                                  '.',
                                  style: TextStyle(
                                    color: AppTheme.neonAccent,
                                    fontSize: 31,
                                    fontWeight: FontWeight.w900,
                                    height: 1.05,
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 22),
                      Text(
                        l10n.t('welcomeBack'),
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          color: textPrimary,
                          fontSize: 25,
                          fontWeight: FontWeight.w700,
                          letterSpacing: -0.4,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        l10n.t('signInToContinue'),
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          color: textMuted,
                          fontSize: 13.5,
                          fontWeight: FontWeight.w400,
                        ),
                      ),
                      const SizedBox(height: 24),
                      if (_errorMessage != null) ...[
                        Container(
                          key: const Key('login_error_banner'),
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: AppTheme.occupiedBackground,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                              color: AppTheme.occupiedBorder,
                            ),
                          ),
                          child: Row(
                            children: [
                              const Icon(
                                Icons.error_outline_rounded,
                                size: 18,
                                color: AppTheme.occupiedColor,
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Text(
                                  _errorMessage!,
                                  style: const TextStyle(
                                    color: AppTheme.occupiedColor,
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 14),
                      ],
                      Form(
                        key: _formKey,
                        child: Column(
                          key: const Key('email_signin_form'),
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            TextFormField(
                              key: const Key('email_signin_field'),
                              controller: _emailController,
                              style: const TextStyle(
                                color: textPrimary,
                                fontSize: 14.5,
                              ),
                              cursorColor: AppTheme.neonAccent,
                              keyboardType: TextInputType.emailAddress,
                              textInputAction: TextInputAction.next,
                              autofillHints: const [AutofillHints.email],
                              decoration: _darkInputDecoration(
                                hintText: l10n.t('emailAddress'),
                                prefixIcon: const Icon(
                                  Icons.email_rounded,
                                  color: Colors.white,
                                  size: 20,
                                ),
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
                            const SizedBox(height: 13),
                            TextFormField(
                              key: const Key('password_signin_field'),
                              controller: _passwordController,
                              style: const TextStyle(
                                color: textPrimary,
                                fontSize: 14.5,
                              ),
                              cursorColor: AppTheme.neonAccent,
                              obscureText: _obscurePassword,
                              textInputAction: TextInputAction.done,
                              autofillHints: const [AutofillHints.password],
                              onFieldSubmitted: (_) => _handleEmailSignIn(),
                              decoration: _darkInputDecoration(
                                hintText: l10n.t('passwordLabel'),
                                prefixIcon: const Icon(
                                  Icons.lock_rounded,
                                  color: Colors.white,
                                  size: 20,
                                ),
                                suffixIcon: IconButton(
                                  tooltip: _obscurePassword
                                      ? l10n.t('showPassword')
                                      : l10n.t('hidePassword'),
                                  onPressed: () {
                                    setState(() {
                                      _obscurePassword = !_obscurePassword;
                                    });
                                  },
                                  icon: Icon(
                                    _obscurePassword
                                        ? Icons.visibility_rounded
                                        : Icons.visibility_off_rounded,
                                    color: const Color(0xFFD1D5DB),
                                    size: 20,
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
                            const SizedBox(height: 20),
                            Container(
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(999),
                                boxShadow: AppTheme.emeraldCtaGlow,
                              ),
                              child: FilledButton(
                                key: const Key('email_signin_submit'),
                                style: FilledButton.styleFrom(
                                  backgroundColor: AppTheme.neonAccent,
                                  foregroundColor: bg,
                                  minimumSize: const Size.fromHeight(52),
                                  shape: const StadiumBorder(),
                                  textStyle: const TextStyle(
                                    fontSize: 15.5,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                onPressed:
                                    _isSubmitting ? null : _handleEmailSignIn,
                                child: _activeAction == _AuthAction.email
                                    ? const SizedBox(
                                        width: 22,
                                        height: 22,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 2.4,
                                          color: bg,
                                        ),
                                      )
                                    : Text(l10n.t('signInButton')),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 22),
                      Row(
                        children: [
                          const Expanded(
                            child: Divider(
                              height: 1,
                              color: Color(0xFF262D37),
                            ),
                          ),
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 14),
                            child: Text(
                              l10n.t('orDivider'),
                              style: const TextStyle(
                                color: textMuted,
                                fontSize: 12.5,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ),
                          const Expanded(
                            child: Divider(
                              height: 1,
                              color: Color(0xFF262D37),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 20),
                      OutlinedButton(
                        key: const Key('continue_with_google_button'),
                        style: socialButtonStyle,
                        onPressed:
                            _isSubmitting ? null : _handleGoogleSignIn,
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            if (_activeAction == _AuthAction.google)
                              const SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2.2,
                                  color: textPrimary,
                                ),
                              )
                            else
                              const _GoogleLogoMark(size: 19),
                            const SizedBox(width: 11),
                            Flexible(
                              child: Text(
                                l10n.t('continueWithGoogle'),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 12),
                      OutlinedButton(
                        key: const Key('continue_with_apple_button'),
                        style: socialButtonStyle,
                        onPressed: _isSubmitting ? null : _handleAppleSignIn,
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            if (_activeAction == _AuthAction.apple)
                              const SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2.2,
                                  color: textPrimary,
                                ),
                              )
                            else
                              const Icon(
                                Icons.apple,
                                color: Colors.white,
                                size: 22,
                              ),
                            const SizedBox(width: 9),
                            Flexible(
                              child: Text(
                                l10n.t('continueWithApple'),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 12),
                      OutlinedButton(
                        key: const Key('continue_as_guest_button'),
                        style: OutlinedButton.styleFrom(
                          backgroundColor: const Color(0xFF141620),
                          foregroundColor: textPrimary,
                          side: BorderSide(
                            color: Colors.white.withValues(alpha: 0.16),
                            width: 1,
                          ),
                          minimumSize: const Size.fromHeight(50),
                          padding: const EdgeInsets.symmetric(horizontal: 16),
                          shape: const StadiumBorder(),
                          textStyle: const TextStyle(
                            fontSize: 14.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        onPressed: _isSubmitting ? null : _handleGuestSignIn,
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            if (_activeAction == _AuthAction.guest)
                              const SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2.2,
                                  color: textPrimary,
                                ),
                              )
                            else
                              const Icon(
                                Icons.person_outline_rounded,
                                color: Colors.white,
                                size: 20,
                              ),
                            const SizedBox(width: 9),
                            Flexible(
                              child: Text(
                                l10n.t('continueAsGuest'),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 24),
                      Wrap(
                        alignment: WrapAlignment.center,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            l10n.t('noAccountPrompt'),
                            style: const TextStyle(
                              color: textMuted,
                              fontSize: 13.5,
                            ),
                          ),
                          TextButton(
                            key: const Key('signup_link_button'),
                            onPressed:
                                _isSubmitting ? null : _openRegisterScreen,
                            style: TextButton.styleFrom(
                              foregroundColor: AppTheme.neonAccent,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                                vertical: 4,
                              ),
                              minimumSize: Size.zero,
                              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            ),
                            child: Text(
                              l10n.t('signUpButton'),
                              style: const TextStyle(
                                fontWeight: FontWeight.w600,
                                fontSize: 13.5,
                              ),
                            ),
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
      ),
    );
  }
}

class _GoogleLogoMark extends StatelessWidget {
  final double size;

  const _GoogleLogoMark({required this.size});

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      size: Size.square(size),
      painter: _GoogleLogoPainter(),
    );
  }
}

class _GoogleLogoPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = size.width * 0.42;
    final stroke = size.width * 0.19;
    final rect = Rect.fromCircle(center: center, radius: radius);

    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.butt;

    // Red top-left arc
    paint.color = const Color(0xFFEA4335);
    canvas.drawArc(rect, -math.pi * 0.85, math.pi * 0.58, false, paint);

    // Yellow left arc
    paint.color = const Color(0xFFFBBC05);
    canvas.drawArc(rect, math.pi * 0.72, math.pi * 0.46, false, paint);

    // Green bottom arc
    paint.color = const Color(0xFF34A853);
    canvas.drawArc(rect, math.pi * 0.15, math.pi * 0.60, false, paint);

    // Blue right arc
    paint.color = const Color(0xFF4285F4);
    canvas.drawArc(rect, -0.10, math.pi * 0.30, false, paint);

    // Blue horizontal crossbar of 'G'
    final barPaint = Paint()
      ..color = const Color(0xFF4285F4)
      ..style = PaintingStyle.fill;
    canvas.drawRect(
      Rect.fromLTWH(
        center.dx,
        center.dy - stroke * 0.45,
        size.width * 0.46,
        stroke * 0.90,
      ),
      barPaint,
    );
  }

  @override
  bool shouldRepaint(covariant _GoogleLogoPainter oldDelegate) => false;
}
