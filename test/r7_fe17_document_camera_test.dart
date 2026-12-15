import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:mobile_project_doa_ibu/core/api_client.dart';
import 'package:mobile_project_doa_ibu/core/storage/app_storage.dart';
import 'package:mobile_project_doa_ibu/services/document_capture_service.dart';
import 'package:mobile_project_doa_ibu/services/travel_api.dart';
import 'package:mobile_project_doa_ibu/ui/jemaah_services_pages.dart';
import 'package:mobile_project_doa_ibu/ui/widgets/document_photo_preview_page.dart';

class _DocumentsApi extends TravelApi {
  final List<Map<String, dynamic>> documents = const [];
  final List<Map<String, String>> uploads = [];
  ApiException? uploadError;

  @override
  Future<List<Map<String, dynamic>>> getDocumentsStrict() async => documents;

  @override
  Future<List<Map<String, dynamic>>> getDocuments() async => documents;

  @override
  Future<Map<String, dynamic>> uploadDocument(
    String filePath, {
    required String filename,
    required String documentType,
  }) async {
    final error = uploadError;
    if (error != null) throw error;
    uploads.add({
      'path': filePath,
      'filename': filename,
      'type': documentType,
    });
    return {'message': 'ok', 'data': {}};
  }
}

final List<int> _pngBytes = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=',
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;

  setUp(() {
    AppStorage.instance.clear();
    tempDir = Directory.systemTemp.createTempSync('protein_fe17_');
  });

  tearDown(() {
    if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
    AppStorage.instance.clear();
  });

  CapturedDocument photo(String name, {int size = 1024}) {
    final file = File('${tempDir.path}/$name');
    file.writeAsBytesSync(_pngBytes);
    return CapturedDocument(path: file.path, name: name, sizeBytes: size);
  }

  Future<void> pumpDocuments(
    WidgetTester tester,
    TravelApi api,
    DocumentCaptureService capture,
  ) async {
    tester.view.physicalSize = const Size(430, 932);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(MaterialApp(home: DocumentsPage(api: api, capture: capture)));
    await tester.pumpAndSettle();
  }

  Future<void> openSourceSheet(
    WidgetTester tester, {
    String documentLabel = 'Pas Foto',
  }) async {
    await tester.tap(find.text('Unggah Dokumen'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ListTile, documentLabel));
    await tester.pumpAndSettle();
    expect(find.text('Pilih Berkas'), findsOneWidget);
    expect(find.text('Ambil Foto'), findsOneWidget);
    expect(find.text('Pilih dari Berkas'), findsOneWidget);
  }

  Future<void> chooseCamera(WidgetTester tester) async {
    await openSourceSheet(tester);
    await tester.tap(find.byKey(const Key('document-source-camera')));
    await tester.pumpAndSettle();
  }

  group('FE-17 kamera dokumen', () {
    testWidgets('izin kamera tidak diminta saat halaman dibuka; diminta saat Ambil Foto dipilih, lalu pratinjau dan unggah setelah konfirmasi', (tester) async {
      var permissionRequests = 0;
      var captureCalls = 0;
      final api = _DocumentsApi();
      final capture = DocumentCaptureService(
        requestCameraPermission: () async {
          permissionRequests++;
          return CameraPermissionOutcome.granted;
        },
        capture: () async {
          captureCalls++;
          return photo('foto1.jpg');
        },
        pick: () async => throw StateError('file picker tidak boleh dipanggil'),
      );

      await pumpDocuments(tester, api, capture);
      expect(permissionRequests, 0, reason: 'tidak boleh minta izin saat app dibuka');
      expect(captureCalls, 0);

      await chooseCamera(tester);

      expect(permissionRequests, 1);
      expect(captureCalls, 1);
      expect(find.byType(DocumentPhotoPreviewPage), findsOneWidget);
      expect(find.text('Pratinjau Foto'), findsOneWidget);
      expect(find.text('Ambil Ulang'), findsOneWidget);
      expect(find.text('Unggah Foto'), findsOneWidget);
      expect(api.uploads, isEmpty, reason: 'unggah hanya setelah konfirmasi');

      await tester.tap(find.byKey(const Key('document-preview-upload')));
      await tester.pumpAndSettle();

      expect(api.uploads, hasLength(1));
      expect(api.uploads.single['type'], 'photo');
      expect(api.uploads.single['filename'], 'foto1.jpg');
      expect(find.text('Dokumen berhasil diunggah.'), findsOneWidget);
    });

    testWidgets('Ambil Ulang mengganti foto di pratinjau dan hanya foto terakhir yang diunggah', (tester) async {
      var captureCalls = 0;
      final api = _DocumentsApi();
      final capture = DocumentCaptureService(
        requestCameraPermission: () async => CameraPermissionOutcome.granted,
        capture: () async {
          captureCalls++;
          return photo(captureCalls == 1 ? 'pertama.jpg' : 'kedua.jpg');
        },
        pick: () async => null,
      );

      await pumpDocuments(tester, api, capture);
      await chooseCamera(tester);
      final first = photo('pertama.jpg');
      expect(find.byKey(ValueKey('document-preview-${first.path}')), findsOneWidget);

      await tester.tap(find.byKey(const Key('document-preview-retake')));
      await tester.pumpAndSettle();

      expect(captureCalls, 2);
      expect(find.byKey(ValueKey('document-preview-${first.path}')), findsNothing);
      final second = photo('kedua.jpg');
      expect(find.byKey(ValueKey('document-preview-${second.path}')), findsOneWidget);
      expect(api.uploads, isEmpty);

      await tester.tap(find.byKey(const Key('document-preview-upload')));
      await tester.pumpAndSettle();
      expect(api.uploads, hasLength(1));
      expect(api.uploads.single['filename'], 'kedua.jpg');
    });

    testWidgets('izin kamera ditolak menampilkan pesan aman tanpa membuka kamera atau mengunggah', (tester) async {
      var captureCalls = 0;
      final api = _DocumentsApi();
      final capture = DocumentCaptureService(
        requestCameraPermission: () async => CameraPermissionOutcome.denied,
        capture: () async {
          captureCalls++;
          return photo('tidak.jpg');
        },
        pick: () async => null,
      );

      await pumpDocuments(tester, api, capture);
      await chooseCamera(tester);

      expect(captureCalls, 0);
      expect(api.uploads, isEmpty);
      expect(find.byType(DocumentPhotoPreviewPage), findsNothing);
      expect(
        find.text('Izin kamera diperlukan untuk mengambil foto dokumen. Izinkan kamera lalu coba lagi.'),
        findsOneWidget,
      );
    });

    testWidgets('izin kamera permanen menawarkan Buka Pengaturan', (tester) async {
      var settingsOpened = 0;
      var captureCalls = 0;
      final api = _DocumentsApi();
      final capture = DocumentCaptureService(
        requestCameraPermission: () async => CameraPermissionOutcome.permanentlyDenied,
        openSettings: () async {
          settingsOpened++;
          return true;
        },
        capture: () async {
          captureCalls++;
          return photo('tidak.jpg');
        },
        pick: () async => null,
      );

      await pumpDocuments(tester, api, capture);
      await chooseCamera(tester);

      expect(find.text('Izin Kamera Diperlukan'), findsOneWidget);
      expect(find.byKey(const Key('camera-open-settings')), findsOneWidget);
      await tester.tap(find.byKey(const Key('camera-open-settings')));
      await tester.pumpAndSettle();

      expect(settingsOpened, 1);
      expect(captureCalls, 0);
      expect(api.uploads, isEmpty);
    });

    testWidgets('kamera dibatalkan tidak membuka pratinjau dan tidak mengunggah', (tester) async {
      final api = _DocumentsApi();
      final capture = DocumentCaptureService(
        requestCameraPermission: () async => CameraPermissionOutcome.granted,
        capture: () async => null,
        pick: () async => null,
      );

      await pumpDocuments(tester, api, capture);
      await chooseCamera(tester);

      expect(find.byType(DocumentPhotoPreviewPage), findsNothing);
      expect(find.text('Pengambilan foto dibatalkan.'), findsOneWidget);
      expect(api.uploads, isEmpty);
    });

    testWidgets('membatalkan pratinjau tidak mengunggah foto', (tester) async {
      final api = _DocumentsApi();
      final capture = DocumentCaptureService(
        requestCameraPermission: () async => CameraPermissionOutcome.granted,
        capture: () async => photo('batal.jpg'),
        pick: () async => null,
      );

      await pumpDocuments(tester, api, capture);
      await chooseCamera(tester);
      expect(find.byType(DocumentPhotoPreviewPage), findsOneWidget);

      await tester.tap(find.byTooltip('Batal'));
      await tester.pumpAndSettle();

      expect(find.byType(DocumentPhotoPreviewPage), findsNothing);
      expect(api.uploads, isEmpty);
    });

    testWidgets('Pilih dari Berkas tetap berjalan tanpa meminta izin kamera', (tester) async {
      var permissionCalls = 0;
      var captureCalls = 0;
      var pickCalls = 0;
      final api = _DocumentsApi();
      final capture = DocumentCaptureService(
        requestCameraPermission: () async {
          permissionCalls++;
          return CameraPermissionOutcome.granted;
        },
        capture: () async {
          captureCalls++;
          return null;
        },
        pick: () async {
          pickCalls++;
          return photo('dokumen.pdf', size: 2048);
        },
      );

      await pumpDocuments(tester, api, capture);
      await openSourceSheet(tester, documentLabel: 'Paspor');
      await tester.tap(find.byKey(const Key('document-source-file')));
      await tester.pumpAndSettle();

      expect(permissionCalls, 0);
      expect(captureCalls, 0);
      expect(pickCalls, 1);
      expect(find.byType(DocumentPhotoPreviewPage), findsNothing);
      expect(api.uploads, hasLength(1));
      expect(api.uploads.single['type'], 'passport');
      expect(api.uploads.single['filename'], 'dokumen.pdf');
    });

    testWidgets('berkas lebih dari 10 MB ditolak sebelum unggah', (tester) async {
      final api = _DocumentsApi();
      final capture = DocumentCaptureService(
        requestCameraPermission: () async => CameraPermissionOutcome.granted,
        capture: () async => photo('besar.jpg', size: 10 * 1024 * 1024 + 1),
        pick: () async => null,
      );

      await pumpDocuments(tester, api, capture);
      await chooseCamera(tester);
      await tester.tap(find.byKey(const Key('document-preview-upload')));
      await tester.pumpAndSettle();

      expect(api.uploads, isEmpty);
      expect(find.text('Ukuran berkas maksimal 10 MB.'), findsOneWidget);
    });

    testWidgets('gagal unggah 5xx memakai pesan aman tanpa exception/JSON mentah', (tester) async {
      final api = _DocumentsApi()
        ..uploadError = ApiException(
          'SQLSTATE[HY000] {"trace":"#0 /app"}',
          statusCode: 500,
        );
      final capture = DocumentCaptureService(
        requestCameraPermission: () async => CameraPermissionOutcome.granted,
        capture: () async => photo('gagal.jpg'),
        pick: () async => null,
      );

      await pumpDocuments(tester, api, capture);
      await chooseCamera(tester);
      await tester.tap(find.byKey(const Key('document-preview-upload')));
      await tester.pumpAndSettle();

      expect(find.textContaining('SQLSTATE'), findsNothing);
      expect(find.textContaining('trace'), findsNothing);
      expect(find.text('Dokumen gagal diunggah. Silakan coba lagi.'), findsOneWidget);
      expect(api.uploads, isEmpty);
    });
  });
}
