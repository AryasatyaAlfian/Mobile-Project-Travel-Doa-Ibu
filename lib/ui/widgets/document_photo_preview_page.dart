import 'dart:io';

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../services/document_capture_service.dart';

/// Pratinjau foto dokumen sebelum diunggah.
///
/// Pengguna dapat melihat hasil kamera, mengambil ulang, atau membatalkan.
/// Halaman hanya mengembalikan [CapturedDocument] ketika tombol unggah ditekan
/// (konfirmasi eksplisit); pemanggil tidak boleh mengunggah sebelum itu.
class DocumentPhotoPreviewPage extends StatefulWidget {
  const DocumentPhotoPreviewPage({
    super.key,
    required this.photo,
    required this.capture,
    this.documentTypeLabel = 'Dokumen',
  });

  final CapturedDocument photo;
  final DocumentCaptureService capture;
  final String documentTypeLabel;

  @override
  State<DocumentPhotoPreviewPage> createState() => _DocumentPhotoPreviewPageState();
}

class _DocumentPhotoPreviewPageState extends State<DocumentPhotoPreviewPage> {
  late CapturedDocument _photo;
  bool _retaking = false;

  static const Color _ink = Color(0xFF1F1F1F);
  static const Color _gold = Color(0xFFECC485);

  @override
  void initState() {
    super.initState();
    _photo = widget.photo;
  }

  Future<void> _retake() async {
    if (_retaking) return;
    setState(() => _retaking = true);
    try {
      final next = await widget.capture.capturePhoto();
      if (!mounted) return;
      if (next != null) {
        setState(() => _photo = next);
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Pengambilan foto dibatalkan.')),
        );
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Kamera tidak dapat dibuka. Coba lagi.'),
            backgroundColor: Color(0xFFB91C1C),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _retaking = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _ink,
      appBar: AppBar(
        backgroundColor: _ink,
        surfaceTintColor: Colors.transparent,
        foregroundColor: Colors.white,
        title: Text(
          'Pratinjau Foto',
          style: GoogleFonts.poppins(fontSize: 17, fontWeight: FontWeight.w700),
        ),
        leading: IconButton(
          tooltip: 'Batal',
          icon: const Icon(Icons.close_rounded),
          onPressed: _retaking ? null : () => Navigator.pop(context),
        ),
      ),
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Center(
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(18),
                    child: Image.file(
                      File(_photo.path),
                      key: ValueKey('document-preview-${_photo.path}'),
                      fit: BoxFit.contain,
                      errorBuilder: (_, _, _) => Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(Icons.image_outlined, color: Colors.white54, size: 56),
                          const SizedBox(height: 10),
                          Text(
                            'Pratinjau foto tidak tersedia.',
                            style: GoogleFonts.poppins(fontSize: 13, color: Colors.white70),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Text(
                'Jenis dokumen: ${widget.documentTypeLabel}',
                textAlign: TextAlign.center,
                style: GoogleFonts.poppins(fontSize: 12, color: Colors.white70),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
              child: Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      key: const Key('document-preview-retake'),
                      onPressed: _retaking ? null : _retake,
                      style: OutlinedButton.styleFrom(
                        foregroundColor: Colors.white,
                        side: const BorderSide(color: Colors.white54),
                        minimumSize: const Size.fromHeight(48),
                      ),
                      icon: const Icon(Icons.camera_alt_outlined),
                      label: Text(
                        _retaking ? 'Membuka kamera...' : 'Ambil Ulang',
                        style: GoogleFonts.poppins(fontWeight: FontWeight.w600),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: FilledButton.icon(
                      key: const Key('document-preview-upload'),
                      onPressed: _retaking ? null : () => Navigator.pop(context, _photo),
                      style: FilledButton.styleFrom(
                        backgroundColor: _gold,
                        foregroundColor: _ink,
                        minimumSize: const Size.fromHeight(48),
                      ),
                      icon: const Icon(Icons.cloud_upload_outlined),
                      label: Text(
                        'Unggah Foto',
                        style: GoogleFonts.poppins(fontWeight: FontWeight.w700),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
