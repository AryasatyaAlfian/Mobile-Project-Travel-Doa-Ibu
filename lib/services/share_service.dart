import 'package:share_plus/share_plus.dart';

/// Launcher berbagi yang dapat diganti di pengujian.
typedef ShareTextLauncher =
    Future<void> Function(String text, {String? subject});

/// Membuka lembar berbagi bawaan sistem dengan teks resmi dari backend.
Future<void> shareTextWithSystemSheet(String text, {String? subject}) async {
  await SharePlus.instance.share(ShareParams(text: text, subject: subject));
}
