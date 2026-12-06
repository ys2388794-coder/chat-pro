import 'package:material_ui/material_ui.dart';
import '../theme/dark_trust.dart';

const _background = DarkTrust.canvas;
const _surface = DarkTrust.surface;
const _accent = DarkTrust.accent;

class StartupSplashScreen extends StatelessWidget {
  const StartupSplashScreen({super.key, this.message = 'Preparing your private space'});

  final String message;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _background,
      body: SafeArea(
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(28),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Image.asset(
                  'assets/images/app_logo.png',
                  width: 280,
                  height: 112,
                  fit: BoxFit.contain,
                  errorBuilder: (_, __, ___) => const Icon(
                    Icons.shield_moon_rounded,
                    size: 72,
                    color: _accent,
                  ),
                ),
                const SizedBox(height: 26),
                const SizedBox(
                  height: 24,
                  width: 24,
                  child: CircularProgressIndicator(
                    strokeWidth: 2.4,
                    color: _accent,
                  ),
                ),
                const SizedBox(height: 16),
                Text(
                  message,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    color: DarkTrust.text,
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 6),
                const Text(
                  'Starting services',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: DarkTrust.textSecondary, fontSize: 12),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class StartupErrorScreen extends StatelessWidget {
  const StartupErrorScreen({
    super.key,
    required this.error,
    this.onRetry,
    this.title = 'Chat Pro could not start',
  });

  final Object error;
  final VoidCallback? onRetry;
  final String title;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _background,
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: Container(
                padding: const EdgeInsets.all(24),
                decoration: BoxDecoration(
                  color: _surface,
                  borderRadius: BorderRadius.circular(24),
                  border: Border.all(color: DarkTrust.hairline),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Image.asset(
                      'assets/images/app_icon.png',
                      width: 74,
                      height: 74,
                      errorBuilder: (_, __, ___) => const Icon(
                        Icons.shield_moon_rounded,
                        size: 62,
                        color: _accent,
                      ),
                    ),
                    const SizedBox(height: 18),
                    Text(
                      title,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        color: DarkTrust.text,
                        fontSize: 21,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 10),
                    // Deliberately no raw error text here: everyday users only
                    // ever see a calm explanation, never developer details.
                    const Text(
                      'Chat Pro hit a small problem while starting instead of leaving you on a blank screen. Please tap “Retry startup”, or close and reopen the app.\n\nواجه التطبيق مشكلة صغيرة أثناء بدء التشغيل. اضغط «إعادة المحاولة» أو أغلق التطبيق وافتحه مجدداً.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: DarkTrust.textSecondary, height: 1.45),
                    ),
                    if (onRetry != null) ...[
                      const SizedBox(height: 20),
                      SizedBox(
                        width: double.infinity,
                        child: FilledButton.icon(
                          onPressed: onRetry,
                          icon: const Icon(Icons.refresh_rounded),
                          label: const Text('Retry startup'),
                        ),
                      ),
                    ],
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

class StartupFatalErrorWidget extends StatelessWidget {
  const StartupFatalErrorWidget({super.key});

  @override
  Widget build(BuildContext context) {
    return const Material(
      color: _background,
      child: SafeArea(
        child: Center(
          child: Padding(
            padding: EdgeInsets.all(24),
            child: Text(
              'Chat Pro hit an unexpected UI error. Please close and reopen the app.',
              textAlign: TextAlign.center,
              style: TextStyle(color: DarkTrust.danger),
            ),
          ),
        ),
      ),
    );
  }
}
