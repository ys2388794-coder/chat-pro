import 'package:material_ui/material_ui.dart';

const _background = Color(0xFF08111D);
const _surface = Color(0xFF111E2C);
const _accent = Color(0xFF35D6A4);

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
                    color: Color(0xFFF3F7FA),
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 6),
                const Text(
                  'Starting encrypted storage and secure services',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Color(0xFF9AAAB7), fontSize: 12),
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
                  border: Border.all(color: const Color(0xFF293849)),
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
                        color: Color(0xFFF3F7FA),
                        fontSize: 21,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 10),
                    const Text(
                      'Chat Pro detected a startup problem instead of leaving you on a blank screen. Check the details and retry.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: Color(0xFFAFBDC7), height: 1.45),
                    ),
                    const SizedBox(height: 18),
                    Container(
                      width: double.infinity,
                      constraints: const BoxConstraints(maxHeight: 180),
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: const Color(0xFF0A1420),
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: SingleChildScrollView(
                        child: SelectableText(
                          error.toString(),
                          style: const TextStyle(
                            color: Color(0xFFFFC1B8),
                            fontSize: 12,
                            height: 1.4,
                          ),
                        ),
                      ),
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
              style: TextStyle(color: Color(0xFFFFC1B8)),
            ),
          ),
        ),
      ),
    );
  }
}
