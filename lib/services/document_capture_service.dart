import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:image_picker/image_picker.dart';
import 'package:permission_handler/permission_handler.dart' as ph;

/// Hasil permintaan izin kamera saat pengguna memilih "Ambil Foto".
enum CameraPermissionOutcome { granted, denied, permanentlyDenied }

/// Berkas yang siap diunggah, baik dari kamera maupun pemilih berkas.
class CapturedDocument {
  const CapturedDocument({
    required this.path,
    required this.name,
    required this.sizeBytes,
  });

  final String path;
  final String name;
  final int sizeBytes;
}

/// Pembungkus plugin kamera, izin, pengaturan aplikasi, dan file picker.
///
/// Semua akses platform diisolasi di sini agar [DocumentsPage] bisa diuji
/// widget tanpa MethodChannel. Izin kamera hanya diminta lewat
/// [requestCameraPermission] yang dipanggil saat pengguna memilih Ambil Foto —
/// tidak pernah saat aplikasi dibuka.
class DocumentCaptureService {
  DocumentCaptureService({
    Future<CameraPermissionOutcome> Function()? requestCameraPermission,
    Future<bool> Function()? openSettings,
    Future<CapturedDocument?> Function()? capture,
    Future<CapturedDocument?> Function()? pick,
  })  : _requestCameraPermission = requestCameraPermission,
        _openSettings = openSettings,
        _capture = capture,
        _pick = pick;

  static final DocumentCaptureService instance = DocumentCaptureService();

  final Future<CameraPermissionOutcome> Function()? _requestCameraPermission;
  final Future<bool> Function()? _openSettings;
  final Future<CapturedDocument?> Function()? _capture;
  final Future<CapturedDocument?> Function()? _pick;

  Future<CameraPermissionOutcome> requestCameraPermission() {
    final injected = _requestCameraPermission;
    if (injected != null) return injected();
    return _defaultRequestCameraPermission();
  }

  Future<bool> openAppSettings() {
    final injected = _openSettings;
    if (injected != null) return injected();
    return ph.openAppSettings();
  }

  Future<CapturedDocument?> capturePhoto() {
    final injected = _capture;
    if (injected != null) return injected();
    return _defaultCapturePhoto();
  }

  Future<CapturedDocument?> pickFile() {
    final injected = _pick;
    if (injected != null) return injected();
    return _defaultPickFile();
  }

  Future<CameraPermissionOutcome> _defaultRequestCameraPermission() async {
    final current = await ph.Permission.camera.status;
    if (current.isGranted || current.isLimited) {
      return CameraPermissionOutcome.granted;
    }
    if (current.isPermanentlyDenied || current.isRestricted) {
      return CameraPermissionOutcome.permanentlyDenied;
    }
    final requested = await ph.Permission.camera.request();
    if (requested.isGranted || requested.isLimited) {
      return CameraPermissionOutcome.granted;
    }
    if (requested.isPermanentlyDenied || requested.isRestricted) {
      return CameraPermissionOutcome.permanentlyDenied;
    }
    return CameraPermissionOutcome.denied;
  }

  Future<CapturedDocument?> _defaultCapturePhoto() async {
    final picker = ImagePicker();
    final XFile? file = await picker.pickImage(
      source: ImageSource.camera,
      imageQuality: 85,
    );
    if (file == null || file.path.isEmpty) return null;
    int size = 0;
    try {
      size = await File(file.path).length();
    } catch (_) {}
    final fallbackName =
        'foto_${DateTime.now().millisecondsSinceEpoch}.jpg';
    return CapturedDocument(
      path: file.path,
      name: file.name.isNotEmpty ? file.name : fallbackName,
      sizeBytes: size,
    );
  }

  Future<CapturedDocument?> _defaultPickFile() async {
    final picked = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: const ['pdf', 'jpg', 'jpeg', 'png'],
      withData: false,
    );
    final file = picked?.files.single;
    final path = file?.path;
    if (file == null || path == null) return null;
    return CapturedDocument(
      path: path,
      name: file.name,
      sizeBytes: file.size,
    );
  }
}
