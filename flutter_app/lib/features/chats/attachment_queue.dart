import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart' show ChangeNotifier;
import 'package:path/path.dart' as p;
import 'package:uuid/uuid.dart';

import 'pre_send_editor_screen.dart';

enum AttachmentState { queued, uploading, finalizing, failed, completed }

class Attachment {
  Attachment.document(this.path, this.name, this.size)
    : caption = '',
      type = 'file',
      viewLimit = 0;

  Attachment.photo(PreSendResult result, this.size, this.viewLimit)
    : assert(result.type == 'image'),
      path = result.path,
      name = p.basename(result.path),
      caption = result.caption,
      type = 'image';

  final id = const Uuid().v4();
  final String path, name, caption, type;
  int size;
  final int viewLimit;
  String get body => caption.isEmpty ? name : caption;
  String get extension => p.extension(name).toLowerCase();
  String objectPath(String uid) =>
      'chats/$uid/$id${RegExp(r'^\.[a-z0-9]{1,12}$').hasMatch(extension) ? extension : ''}';

  /// Ciphertext never carries the original extension: the name and the key
  /// travel inside the sealed message instead.
  String sealedObjectPath(String uid) => 'chats/$uid/$id.bin';

  /// Base64 AES-256-GCM key of the sealed bytes, set when the upload runs.
  String? sealedKey;
  Map<String, dynamic>? get metadata =>
      viewLimit == 0 ? null : {'max_views': viewLimit};

  AttachmentState state = AttachmentState.queued;
  String? _conversationId;
  String get conversationId => _conversationId!;
  String? _uploadedPath;
  bool _started = false;
  int transferred = 0;
  int get percent => size > 0 ? transferred * 100 ~/ size : 0;
  int? secondsLeft;
}

typedef Transfer = Future<String> Function(
  Attachment file,
  AttachmentAttempt attempt,
  bool retry,
);
typedef Deliver = Future<void> Function(
  Attachment file,
  AttachmentAttempt attempt,
  String objectPath,
);

/// One screen/account/thread owns a queue. Resolve the destination on each
/// attempt, but never retarget an attachment once its conversation is known.
class AttachmentQueue extends ChangeNotifier {
  AttachmentQueue({
    required this.conversation,
    this.timeout = const Duration(seconds: 45),
  });
  final Future<String?> Function() conversation;
  final Duration timeout;
  final _jobs = <Attachment, ({Transfer upload, Deliver send})>{};
  final _active = <Attachment, AttachmentAttempt>{};
  bool _disposed = false;
  List<Attachment> get rows => _jobs.keys.toList(growable: false);

  void add(
    Iterable<Attachment> files, {
    required Transfer upload,
    required Deliver send,
  }) {
    if (_disposed) return;
    for (final file in files) {
      _jobs[file] = (upload: upload, send: send);
    }
    _pump();
  }

  void retry(Attachment file) {
    if (_disposed ||
        !_jobs.containsKey(file) ||
        file.state != AttachmentState.failed) {
      return;
    }
    file.state = AttachmentState.queued;
    _pump();
  }

  void _pump() {
    if (_disposed) return;
    while (_active.length < 2) {
      final next = _jobs.keys
          .where(
            (f) => f.state == AttachmentState.queued && !_active.containsKey(f),
          )
          .firstOrNull;
      if (next == null) break;
      final attempt = AttachmentAttempt._(next, timeout, notifyListeners);
      _active[next] = attempt;
      unawaited(_run(next, attempt));
    }
    notifyListeners();
  }

  Future<void> _run(Attachment file, AttachmentAttempt attempt) async {
    final job = _jobs[file]!;
    try {
      // Remain queued while the initial lookup is pending. A missing ID is
      // a failed attempt, not permission to manufacture a local sent row.
      final remote = await attempt.wait(Future.sync(conversation));
      attempt.check();
      if (remote == null || remote.isEmpty)
        throw StateError('Chat unavailable');
      file._conversationId ??= remote;
      if (file.conversationId != remote) throw StateError('Thread changed');
      if (file._uploadedPath == null) {
        file.state = AttachmentState.uploading;
        file.transferred = 0;
        notifyListeners();
        if (file.size < 0) {
          file.size = await attempt.wait(File(file.path).length());
        }
        attempt.check();
        final retry = file._started;
        file._started = true;
        file._uploadedPath = await attempt.wait(
          Future.sync(() => job.upload(file, attempt, retry)),
        );
      }
      attempt.check();
      file.state = AttachmentState.finalizing;
      file.secondsLeft = null;
      notifyListeners();
      await attempt.wait(
        Future.sync(() => job.send(file, attempt, file._uploadedPath!)),
      );
      file.state = AttachmentState.completed;
      _jobs.remove(file);
    } catch (_) {
      file.state = AttachmentState.failed;
      file.secondsLeft = null;
    } finally {
      attempt._stop();
      _active.remove(file);
      _pump();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    for (final attempt in _active.values) {
      attempt._stop();
    }
    _jobs.clear();
    super.dispose();
  }
}

/// Timers only invalidate stale estimates and abort inactive work. Progress
/// comes exclusively from chunks flushed to the request sink.
class AttachmentAttempt {
  AttachmentAttempt._(this._file, this._timeout, this._changed);
  final Attachment _file;
  final Duration _timeout;
  final void Function() _changed;
  final _stopped = Completer<void>();
  Timer? _deadline, _stale;
  void Function()? abort;
  final _clock = Stopwatch()..start();
  int? _firstMs;
  int _firstBytes = 0, _samples = 0, _lastMs = 0;

  void check() {
    if (_stopped.isCompleted) throw TimeoutException('Attachment stopped');
  }

  void _stop() {
    if (_stopped.isCompleted) return;
    _deadline?.cancel();
    _stale?.cancel();
    _stopped.complete();
    abort?.call();
  }

  void _arm() {
    _deadline?.cancel();
    _deadline = Timer(_timeout, _stop);
  }

  Future<T> wait<T>(Future<T> operation) {
    _arm();
    return Future.any([
      operation,
      _stopped.future.then<T>(
        (_) => throw TimeoutException('Attachment stopped'),
      ),
    ]);
  }

  void progress(int bytes) {
    check();
    if (bytes <= _file.transferred || bytes > _file.size) return;
    _arm();
    final previous = _file.percent;
    _file.transferred = bytes;
    final now = _clock.elapsedMilliseconds;
    if (bytes == _file.size) {
      _file.state = AttachmentState.finalizing;
      _file.secondsLeft = null;
      _stale?.cancel();
    } else if (_firstMs == null || now - _lastMs >= 250) {
      _lastMs = now;
      if (_firstMs == null) {
        _firstMs = now;
        _firstBytes = bytes;
        _samples = 0;
      }
      final elapsed = now - _firstMs!;
      if (++_samples >= 3 && elapsed >= 1000) {
        _file.secondsLeft =
            ((_file.size - bytes) * elapsed / (bytes - _firstBytes) / 1000)
                .ceil();
      }
      _stale?.cancel();
      _stale = Timer(const Duration(seconds: 4), () {
        _firstMs = null;
        _file.secondsLeft = null;
        _changed();
      });
    } else if (previous == _file.percent) {
      return;
    }
    _changed();
  }
}
