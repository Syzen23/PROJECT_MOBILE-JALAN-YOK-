import 'package:flutter_test/flutter_test.dart';
import 'package:jalanyok2/core/models/chat_plan_draft.dart';
import 'package:jalanyok2/core/models/destination_model.dart';
import 'package:jalanyok2/core/data/vehicle_database.dart';

Destination destination(String title) => Destination(
  id: title,
  title: title,
  location: '',
  image: '',
  rating: 0,
  visitors: '',
  tiket: 0,
  waktu: 0,
);

void main() {
  test('budget 2 juta untuk 2 orang mengisi draft dan alokasi tepat', () {
    final draft = ChatPlanDraft.fromMessages([
      {
        'role': 'user',
        'content': 'Mau ke Bromo 2 hari untuk 2 orang, budget 2 juta naik bus',
      },
      {'role': 'assistant', 'content': 'Perkiraan biaya Rp2.258.000'},
    ])!;

    expect(draft.budget, 2000000);
    expect(draft.passengers, 2);
    expect(draft.days, 2);
    expect(draft.transport, 'Bus');
    final allocation = draft.allocation;
    expect(allocation.transport, 500000);
    expect(allocation.lodgingTotal, 500000);
    expect(allocation.mealPerPerson, 41000);
    expect(allocation.tickets, 240000);
    expect(allocation.other, 168000);
    expect(allocation.mealTotal, allocation.mealPerPerson * 2 * 2 * 3);
    expect(draft.formValues['budget'], '2000000');
    expect(draft.formValues['tiketTransport'], '500000');
    expect(draft.formValues['makan'], allocation.mealPerPerson.toString());
    expect(draft.formValues['jumlahMalam'], '1');
    final form = draft.formValues;
    final calculatorTotal =
        int.parse(form['tiketTransport']!) +
        int.parse(form['hargaPenginapan']!) * int.parse(form['jumlahMalam']!) +
        int.parse(form['makan']!) * 3 * draft.passengers * draft.days +
        int.parse(form['tiket']!) +
        int.parse(form['olehOleh']!) +
        int.parse(form['lainnya']!);
    expect(calculatorTotal, draft.budget);
    expect(
      allocation.transport +
          allocation.lodgingTotal +
          allocation.mealTotal +
          allocation.tickets +
          allocation.souvenirs +
          allocation.other,
      draft.budget,
    );
  });

  test('perkiraan biaya asisten tidak dianggap sebagai budget pengguna', () {
    expect(
      ChatPlanDraft.fromMessages([
        {'role': 'user', 'content': 'Mau liburan ke Bromo'},
        {'role': 'assistant', 'content': 'Perkiraan biaya Rp2.258.000'},
      ]),
      isNull,
    );
  });

  test('format rupiah dan jumlah malam dipahami', () {
    final draft = ChatPlanDraft.fromMessages([
      {
        'role': 'user',
        'content': 'Dana Rp1.500.000 untuk 3 orang 2 malam naik kereta',
      },
    ])!;
    expect(draft.budget, 1500000);
    expect(draft.passengers, 3);
    expect(draft.days, 3);
    expect(draft.transport, 'Kereta');
  });

  test('budget dengan angka tertulis dari chat terisi di planning', () {
    final draft = ChatPlanDraft.fromMessages([
      {
        'role': 'user',
        'content':
            'Aku ingin pergi ke bromo pake sigra dengan budget satu juta dari lampung',
      },
    ])!;
    expect(draft.budget, 1000000);
    expect(draft.formValues['budget'], '1000000');
    expect(draft.originQuery, 'lampung');
    expect(
      draft.matchVehicle(VehicleDatabase.vehicles)?.vehicle?.model,
      'Sigra',
    );
    expect(
      draft.matchDestination([destination('Gunung Bromo')])?.title,
      'Gunung Bromo',
    );
  });

  test('sejuta dan setengah juta dikenali sebagai budget', () {
    expect(
      ChatPlanDraft.fromMessages([
        {'role': 'user', 'content': 'Budget sejuta ke Bromo'},
      ])?.budget,
      1000000,
    );
    expect(
      ChatPlanDraft.fromMessages([
        {'role': 'user', 'content': 'Budget setengah juta ke Bromo'},
      ])?.budget,
      500000,
    );
  });

  test('transport pribadi tetap dipilih dan dananya dicadangkan', () {
    final draft = ChatPlanDraft.fromMessages([
      {'role': 'user', 'content': 'Budget 2 juta ke Bromo naik motor 2 orang'},
    ])!;
    expect(draft.transport, 'Motor');
    expect(draft.formValues['bbm'], '45');
    expect(draft.formValues['tiketTransport'], '');
    expect(
      int.parse(draft.formValues['lainnya']!),
      draft.allocation.other + draft.allocation.transport,
    );
  });

  test('pilihan transport terbaru di chat dipakai', () {
    final draft = ChatPlanDraft.fromMessages([
      {'role': 'user', 'content': 'Budget 2 juta naik bus'},
      {'role': 'user', 'content': 'Ganti naik kereta untuk 2 orang'},
    ])!;
    expect(draft.transport, 'Kereta');
    expect(draft.passengers, 2);
  });

  test('wilayah umum dan rekomendasi asisten tidak memilih tujuan acak', () {
    final draft = ChatPlanDraft.fromMessages([
      {'role': 'user', 'content': 'Budget 1 juta untuk liburan ke Bali'},
      {'role': 'assistant', 'content': 'Bisa ke Bali Safari & Marine Park'},
    ])!;
    final choices = [
      destination('Bali Safari & Marine Park'),
      destination('Waterbom Bali'),
      destination('Taman Nasional Bali Barat'),
    ];
    expect(draft.matchDestination(choices), isNull);
  });

  test('tujuan spesifik dan kota asal dari chat dipakai', () {
    final draft = ChatPlanDraft.fromMessages([
      {'role': 'user', 'content': 'Dari Jakarta ke Bromo 2 hari budget 2 juta'},
    ])!;
    expect(draft.originQuery, 'Jakarta');
    expect(
      draft.matchDestination([
        destination('Gunung Bromo'),
        destination('Bali Safari & Marine Park'),
      ])?.title,
      'Gunung Bromo',
    );
  });

  test('nama tujuan lengkap dipilih meski ada tempat lain satu wilayah', () {
    final draft = ChatPlanDraft.fromMessages([
      {'role': 'user', 'content': 'Budget 1 juta ke Bali Safari & Marine Park'},
    ])!;
    expect(
      draft.matchDestination([
        destination('Waterbom Bali'),
        destination('Bali Safari & Marine Park'),
      ])?.title,
      'Bali Safari & Marine Park',
    );
  });

  test(
    'model mobil dari chat memilih merk, model, dan konsumsi yang cocok',
    () {
      final draft = ChatPlanDraft.fromMessages([
        {
          'role': 'user',
          'content': 'Budget 2 juta naik Toyota Avanza ke Bromo',
        },
      ])!;
      expect(draft.transport, isNull);
      final match = draft.matchVehicle(VehicleDatabase.vehicles)!;
      expect(match.make, 'Toyota');
      expect(match.isMotorcycle, isFalse);
      expect(match.vehicle?.model, 'Avanza');
      expect(match.vehicle?.consumption, 12);
    },
  );

  test('merk motor dari chat terisi tanpa menebak model', () {
    final draft = ChatPlanDraft.fromMessages([
      {'role': 'user', 'content': 'Budget 2 juta naik motor Honda ke Bromo'},
    ])!;
    final match = draft.matchVehicle(VehicleDatabase.vehicles)!;
    expect(match.make, 'Honda');
    expect(match.isMotorcycle, isTrue);
    expect(match.vehicle, isNull);
  });

  test('merk yang dipakai mobil dan motor tidak dipilih tanpa jenis', () {
    final draft = ChatPlanDraft.fromMessages([
      {'role': 'user', 'content': 'Budget 2 juta pakai Honda'},
    ])!;
    expect(draft.matchVehicle(VehicleDatabase.vehicles), isNull);
    expect(draft.formValues['tiketTransport'], '');
  });

  test('beberapa varian model menunggu pilihan pengguna', () {
    final draft = ChatPlanDraft.fromMessages([
      {'role': 'user', 'content': 'Budget 2 juta naik Toyota Avanza'},
    ])!;
    const variants = [
      VehicleEntry(
        make: 'Toyota',
        model: 'Avanza 1.3 G',
        type: 'Mobil',
        engineCc: 1300,
        fuelType: 'Bensin',
        consumption: 14,
      ),
      VehicleEntry(
        make: 'Toyota',
        model: 'Avanza 1.5 G',
        type: 'Mobil',
        engineCc: 1500,
        fuelType: 'Bensin',
        consumption: 12,
      ),
    ];
    final match = draft.matchVehicle(variants)!;
    expect(match.make, 'Toyota');
    expect(match.modelQuery, 'avanza');
    expect(match.vehicle, isNull);
  });

  test('model singkat tidak menebak varian lengkap dari API', () {
    final draft = ChatPlanDraft.fromMessages([
      {'role': 'user', 'content': 'Budget 2 juta naik Toyota Avanza'},
    ])!;
    const apiVehicles = [
      VehicleEntry(
        make: 'Toyota',
        model: 'Avanza 1.5 G',
        type: 'Mobil',
        engineCc: 1500,
        fuelType: 'Bensin',
        consumption: 12,
      ),
    ];
    final match = draft.matchVehicle(apiVehicles)!;
    expect(match.make, 'Toyota');
    expect(match.modelQuery, 'avanza');
    expect(match.vehicle, isNull);
  });

  test('transport umum tidak diubah oleh merek yang kebetulan disebut', () {
    final draft = ChatPlanDraft.fromMessages([
      {'role': 'user', 'content': 'Budget 2 juta naik bus ke pabrik Toyota'},
    ])!;
    expect(draft.transport, 'Bus');
    expect(draft.matchVehicle(VehicleDatabase.vehicles), isNull);
  });
}
