import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:mobile_project_doa_ibu/core/api_client.dart';
import 'package:mobile_project_doa_ibu/models/admin_tracking_models.dart';
import 'package:mobile_project_doa_ibu/services/travel_api.dart';
import 'package:mobile_project_doa_ibu/ui/widgets/admin_sos_alert_dialog.dart';

AdminSosAlert _alert({String status = 'received'}) => AdminSosAlert(
      id: 9,
      jemaahId: 3,
      jemaahName: 'Zara Anselma',
      phone: '081200000003',
      groupName: 'Rombongan QA',
      muthawwifName: null,
      locationText: 'Lokasi terkirim',
      distanceToMuthawwifMeters: 650,
      createdAt: DateTime.now().subtract(const Duration(minutes: 2)),
      status: status,
    );

TravelApi _api() => TravelApi(ApiClient(
      httpClient: MockClient((_) async => http.Response(
            jsonEncode({'data': {}}),
            200,
            headers: {'content-type': 'application/json'},
          )),
      baseUrl: 'https://staging.test/api/v1',
    ));

void main() {
  testWidgets(
      'AdminSosAlertDialog muat pada layar 360x640 dp tanpa overflow dan '
      'tombol Tangani Laporan dapat ditekan', (tester) async {
    // SM-G610F: 1080x1920 px @ 3x = 360x640 dp.
    tester.view.physicalSize = const Size(1080, 1920);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: AdminSosAlertDialog(
          alert: _alert(),
          onViewLocation: () {},
          onCallJemaah: () {},
          onCallMuthawwif: () {},
          api: _api(),
        ),
      ),
    ));

    expect(tester.takeException(), isNull);
    expect(find.text('SOS Darurat!'), findsOneWidget);

    await tester.ensureVisible(find.text('Tangani Laporan'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    await tester.tap(find.text('Tangani Laporan'));
    await tester.pumpAndSettle();
    expect(find.text('Tangani laporan?'), findsOneWidget);
  });
}
