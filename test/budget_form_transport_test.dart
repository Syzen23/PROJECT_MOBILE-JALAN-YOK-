import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jalanyok2/features/plan/presentation/pages/budget_form_tab.dart';

void main() {
  testWidgets('pencarian merek hanya tampil untuk mobil atau motor', (
    tester,
  ) async {
    final controllers = <String, TextEditingController>{
      for (final key in [
        'budget',
        'bbm',
        'jarak',
        'tiket',
        'parkir',
        'makan',
        'penumpang',
        'durasi',
        'hargaPenginapan',
        'jumlahMalam',
        'jumlahKamar',
        'tol',
        'tiketTransport',
        'olehOleh',
        'lainnya',
        'platNomor',
        'modelSearch',
      ])
        key: TextEditingController(),
    };
    addTearDown(() {
      for (final controller in controllers.values) {
        controller.dispose();
      }
    });

    Widget form(String transport) => MaterialApp(
      home: Scaffold(
        body: BudgetFormTab(
          state: {
            'transport': transport,
            'tipeKendaraan': null,
            'fuelType': 'Pertalite',
            'selectedVehicle': null,
            'selectedMake': null,
            'searchIsMotor': transport == 'Motor',
            'searchResults': <dynamic>[],
            'vehicleMakes': <String>[],
            'tipeAkomodasi': 'Tidak Menginap',
            'frekuensiMakan': 3,
            'isTiketOtomatis': false,
            'isParkirOtomatis': false,
            'isDanaDarurat': false,
          },
          controllers: controllers,
          onHitung: () {},
          onStateChanged: (_, _) {},
          destinations: const [],
          onDestinationChanged: (_) {},
        ),
      ),
    );

    await tester.pumpWidget(form('Bus'));
    expect(find.text('Cari Data Kendaraan'), findsNothing);
    expect(find.text('Harga Tiket Bus (PP)'), findsOneWidget);

    await tester.pumpWidget(form('Mobil'));
    expect(find.text('Cari Data Kendaraan'), findsOneWidget);
    expect(find.text('Merk Kendaraan'), findsOneWidget);
  });
}
