import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/crypto/safety_number.dart';
import '../../core/network/relay_repository.dart';
import '../../core/theme/dark_trust.dart';

/// The security number for one conversation.
///
/// This is the screen that makes verification real: both people see the same
/// sixty digits derived from their two public keys, so a substituted key shows
/// up as different digits. Marking it verified records that this device has
/// compared them; it does not claim the other person did anything.
class SafetyNumberScreen extends ConsumerStatefulWidget {
  const SafetyNumberScreen({
    super.key,
    required this.myUid,
    required this.peerUid,
    required this.peerName,
    this.isArabic = false,
  });

  final String myUid;
  final String peerUid;
  final String peerName;
  final bool isArabic;

  @override
  ConsumerState<SafetyNumberScreen> createState() => _SafetyNumberScreenState();
}

class _SafetyNumberScreenState extends ConsumerState<SafetyNumberScreen> {
  static const _storage = FlutterSecureStorage();

  bool _loading = true;
  String? _digits;
  String? _error;
  bool _verified = false;

  String get _storageKey => 'safety_verified_${widget.peerUid}';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final myPublic = await ref.read(e2eeServiceProvider).ensureIdentity();
      final peer = await ref
          .read(relayRepositoryProvider)
          .fetchAndCachePeerProfile(widget.myUid, widget.peerUid);
      final peerKey = (peer?['identityKey'] as String? ?? '').trim();
      if (peerKey.isEmpty) {
        setState(() {
          _loading = false;
          _error = widget.isArabic
              ? 'الشخص ده لسه ما نشرش مفتاحه، فمفيش رقم أمان يتقارن.'
              : 'This person has not published a key yet, so there is no number to compare.';
        });
        return;
      }
      final digits = await SafetyNumber.forPublicKeys(
        base64Decode(myPublic),
        base64Decode(peerKey),
      );
      final stored = await _storage.read(key: _storageKey);
      if (!mounted) return;
      setState(() {
        _digits = digits;
        _verified = stored != null && SafetyNumber.matches(stored, digits);
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = widget.isArabic
            ? 'مقدرتش أحسب رقم الأمان دلوقتي.'
            : 'Could not compute the security number right now.';
      });
    }
  }

  Future<void> _markVerified() async {
    final digits = _digits;
    if (digits == null) return;
    await _storage.write(key: _storageKey, value: digits);
    if (!mounted) return;
    setState(() => _verified = true);
  }

  Future<void> _clearVerified() async {
    await _storage.delete(key: _storageKey);
    if (!mounted) return;
    setState(() => _verified = false);
  }

  @override
  Widget build(BuildContext context) {
    final ar = widget.isArabic;
    return Scaffold(
      backgroundColor: DarkTrust.canvas,
      appBar: AppBar(
        backgroundColor: DarkTrust.canvas,
        title: Text(ar ? 'رقم الأمان' : 'Security number'),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: [
          Text(
            widget.peerName,
            style: const TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w600,
              color: DarkTrust.text,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            ar
                ? 'قارن الأرقام دي مع ${widget.peerName} وش. لو نفس الأرقام، يبقى محدش بدّل المفتاح في النص.'
                : 'Compare these digits with ${widget.peerName} in person or over a call. If they match, no one swapped a key in the middle.',
            style: const TextStyle(
              fontSize: 13,
              height: 18 / 13,
              color: DarkTrust.textSecondary,
            ),
          ),
          const SizedBox(height: 16),
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: DarkTrust.surface,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: DarkTrust.hairline),
            ),
            child: _loading
                ? const Center(
                    child: Padding(
                      padding: EdgeInsets.symmetric(vertical: 12),
                      child: SizedBox(
                        width: 22,
                        height: 22,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                    ),
                  )
                : _error != null
                    ? Text(
                        _error!,
                        style: const TextStyle(
                          fontSize: 13,
                          height: 18 / 13,
                          color: DarkTrust.danger,
                        ),
                      )
                    : Text(
                        _digits ?? '',
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          fontFamily: 'monospace',
                          fontSize: 15,
                          height: 24 / 15,
                          letterSpacing: 1.2,
                          color: DarkTrust.accent,
                        ),
                      ),
          ),
          const SizedBox(height: 16),
          if (_digits != null)
            _verified
                ? Row(
                    children: [
                      const Icon(Icons.verified_user_outlined,
                          size: 18, color: DarkTrust.accent),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          ar
                              ? 'متأكد على الجهاز ده'
                              : 'Marked verified on this device',
                          style: const TextStyle(
                            fontSize: 13,
                            color: DarkTrust.accent,
                          ),
                        ),
                      ),
                      TextButton(
                        onPressed: _clearVerified,
                        child: Text(ar ? 'إلغاء' : 'Clear'),
                      ),
                    ],
                  )
                : FilledButton(
                    onPressed: _markVerified,
                    child: Text(ar ? 'أكد إنها متطابقة' : 'Mark as matching'),
                  ),
          const SizedBox(height: 20),
          Text(
            ar
                ? 'التحقق ده بيثبت إن الأرقام اللي شوفتها هي اللي جهازك بيستخدمها. مفيش نسخة احتياطية للمفاتيح ولا مزامنة على أجهزة تانية، ولو ضاع الجهاز مش هينفع ترجع الرسايل المشفرة.'
                : 'Verifying records that the digits you saw are the ones this device uses. There is no key backup and no sync to another device: if this device is lost, encrypted history cannot be recovered.',
            style: const TextStyle(
              fontSize: 12,
              height: 17 / 12,
              color: DarkTrust.textMuted,
            ),
          ),
        ],
      ),
    );
  }
}
