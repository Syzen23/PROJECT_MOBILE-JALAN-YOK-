import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart' as http;
import 'package:jalanyok2/core/services/firestore_service.dart';
import 'package:jalanyok2/core/models/destination_model.dart';
import 'package:jalanyok2/core/models/api_destination_model.dart';
import 'package:jalanyok2/core/services/auth_service.dart';
import 'package:jalanyok2/core/services/history_refresh_service.dart';
import 'package:jalanyok2/core/data/vehicle_database.dart';
import 'package:jalanyok2/core/repositories/destination_repository.dart';
import 'package:jalanyok2/core/repositories/vehicle_repository.dart';
import 'package:jalanyok2/core/models/trip_history_model.dart';
import 'package:jalanyok2/core/models/chat_plan_draft.dart';
import 'budget_constants.dart';
import 'budget_form_tab.dart';
import 'budget_result_tab.dart';
import 'map_screen.dart';

class PlanScreen extends StatefulWidget {
  const PlanScreen({super.key});
  @override
  State<PlanScreen> createState() => _PlanScreenState();
}

class _PlanScreenState extends State<PlanScreen>
    with SingleTickerProviderStateMixin {
  // Controllers
  final Map<String, TextEditingController> _controllers = {
    'budget': TextEditingController(),
    'bbm': TextEditingController(),
    'jarak': TextEditingController(),
    'tiket': TextEditingController(),
    'parkir': TextEditingController(),
    'makan': TextEditingController(),
    'penumpang': TextEditingController(text: '1'),
    'durasi': TextEditingController(text: '1'),
    'hargaPenginapan': TextEditingController(text: '0'),
    'jumlahMalam': TextEditingController(text: '0'),
    'jumlahKamar': TextEditingController(text: '1'),
    'tol': TextEditingController(),
    'tiketTransport': TextEditingController(),
    'olehOleh': TextEditingController(),
    'lainnya': TextEditingController(),
    'platNomor': TextEditingController(),
    'modelSearch': TextEditingController(),
  };

  // State
  int _resetKey = 0;
  final Map<String, dynamic> _state = {
    'transport': 'Mobil',
    'tipeKendaraan': null,
    'fuelType': 'Pertalite',
    'tipeAkomodasi': 'Tidak Menginap',
    'frekuensiMakan': 3,
    'isTiketOtomatis': true,
    'isParkirOtomatis': true,
    'isDanaDarurat': false,
    'selectedVehicle': null,
    'selectedMake': null,
    'searchIsMotor': false,
    'searchResults': <dynamic>[],
    'vehicleMakes': VehicleDatabase.carMakes,
  };

  // Results
  final Map<String, double> _biaya = {
    'bbm': 0,
    'tol': 0,
    'transportUmum': 0,
    'tiket': 0,
    'parkir': 0,
    'makan': 0,
    'penginapan': 0,
    'olehOleh': 0,
    'lainnya': 0,
    'subtotal': 0,
    'danaDarurat': 0,
    'total': 0,
  };

  Map<String, double> _budgetSettings = {
    'default_ticket': 10000,
    'parking_motor': 5000,
    'parking_car': 10000,
    'emergency_percent': 10,
  };

  // Destination
  List<Destination> destinations = [];
  Destination? _selectedDestination;
  ChatPlanDraft? _chatDraft;
  List<VehicleEntry> _vehicleEntries = [];
  bool _vehicleEditedByUser = false;
  bool _transportReserveInOther = false;
  bool _estimatingChatRoute = false;
  bool _chatRouteEstimated = false;
  int _transportBucketAmount = 0;
  bool _isLoading = true;

  // Location
  String _currentLocationName = 'Mendeteksi lokasi...';
  bool _locationError = false;
  String get _displayOrigin => _chatDraft?.originQuery == null
      ? _currentLocationName
      : '${_chatDraft!.originQuery} (dari chat)';
  bool get _displayLocationError =>
      _chatDraft?.originQuery == null && _locationError;

  late TabController _tabController;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 2, vsync: this);
    ChatPlanDraftTransfer.pending.addListener(_consumeChatDraft);
    _consumeChatDraft();
    _fetchCurrentLocation();
    _loadDestinations();
    _loadVehicleData();
    _loadBudgetSettings();
  }

  Future<void> _loadBudgetSettings() async {
    final settings = await FirestoreService.instance.getBudgetSettings();
    if (!mounted) return;
    setState(() {
      _budgetSettings = {
        'default_ticket': (settings['default_ticket'] as num).toDouble(),
        'parking_motor': (settings['parking_motor'] as num).toDouble(),
        'parking_car': (settings['parking_car'] as num).toDouble(),
        'emergency_percent': (settings['emergency_percent'] as num).toDouble(),
      };
    });
  }

  Future<void> _loadDestinations() async {
    final apiData = await DestinationRepository.instance.getAllDestinations();
    final data = apiData.isNotEmpty
        ? apiData.map(_mapApiDestination).toList()
        : await FirestoreService.instance.getAllDestinations();
    if (!mounted) return;
    setState(() {
      destinations = data;
      if (_chatDraft != null) {
        _selectedDestination = _chatDraft!.matchDestination(destinations);
      }
      _resetKey++;
      _isLoading = false;
    });
    _estimateChatRoute();
  }

  void _consumeChatDraft() {
    final draft = ChatPlanDraftTransfer.pending.value;
    if (draft == null) return;
    ChatPlanDraftTransfer.pending.value = null;

    setState(() {
      _chatDraft = draft;
      _chatRouteEstimated = false;
      _vehicleEditedByUser = false;
      _transportBucketAmount = draft.allocation.transport;
      _transportReserveInOther =
          draft.suggestedTransport != 'Bus' &&
          draft.suggestedTransport != 'Kereta';
      for (final entry in draft.formValues.entries) {
        _controllers[entry.key]!.text = entry.value;
      }

      _state['transport'] = draft.suggestedTransport ?? 'Belum dipilih';
      _state['tipeKendaraan'] = null;
      _state['selectedVehicle'] = null;
      _state['selectedMake'] = null;
      _state['searchResults'] = <VehicleEntry>[];
      _state['searchIsMotor'] = draft.suggestedTransport == 'Motor';
      _state['vehicleMakes'] = draft.suggestedTransport == 'Motor'
          ? VehicleDatabase.motorcycleMakes
          : VehicleDatabase.carMakes;
      _state['tipeAkomodasi'] = draft.days > 1
          ? 'Homestay / Kos'
          : 'Tidak Menginap';
      _state['frekuensiMakan'] = 3;
      _state['isTiketOtomatis'] = false;
      _state['isParkirOtomatis'] = true;
      _state['isDanaDarurat'] = false;

      if (destinations.isNotEmpty) {
        _selectedDestination = draft.matchDestination(destinations);
      }
      _resetKey++;
      _biaya.updateAll((key, value) => 0);
      if (_vehicleEntries.isNotEmpty) _applyDraftVehicle(draft);
    });
    _estimateChatRoute();
    _tabController.animateTo(0);
  }

  Future<void> _loadVehicleData() async {
    final vehicles = await VehicleRepository.instance.getAllVehicles();
    if (!mounted) return;
    setState(() {
      _vehicleEntries = vehicles;
      final isMotorcycle = _state['transport'] == 'Motor';
      _state['vehicleMakes'] =
          vehicles
              .where((vehicle) => vehicle.isMotorcycle == isMotorcycle)
              .map((vehicle) => vehicle.make)
              .toSet()
              .toList()
            ..sort();
      if (_chatDraft != null && !_vehicleEditedByUser) {
        _applyDraftVehicle(_chatDraft!);
      }
    });
    _estimateChatRoute();
  }

  void _applyDraftVehicle(ChatPlanDraft draft, {String? transportOverride}) {
    var match = draft.matchVehicle(
      _vehicleEntries,
      transportOverride: transportOverride,
    );
    final isPrivateTransport =
        (transportOverride ?? draft.suggestedTransport) == 'Mobil' ||
        (transportOverride ?? draft.suggestedTransport) == 'Motor';
    final isSuggested = match == null && isPrivateTransport;
    if (isSuggested) {
      final isMotor =
          (transportOverride ?? draft.suggestedTransport) == 'Motor';
      final suggestedModel = isMotor ? 'Beat' : 'Avanza';
      for (final vehicle in _vehicleEntries) {
        if (vehicle.isMotorcycle == isMotor &&
            vehicle.model.toLowerCase() == suggestedModel.toLowerCase()) {
          match = ChatVehicleMatch(
            make: vehicle.make,
            isMotorcycle: isMotor,
            vehicle: vehicle,
          );
          break;
        }
      }
    }
    if (match == null) return;
    final selectedMatch = match;
    final kind = selectedMatch.isMotorcycle ? 'Motor' : 'Mobil';
    _state['transport'] = kind;
    _state['searchIsMotor'] = selectedMatch.isMotorcycle;
    _state['vehicleMakes'] =
        _vehicleEntries
            .where(
              (vehicle) => vehicle.isMotorcycle == selectedMatch.isMotorcycle,
            )
            .map((vehicle) => vehicle.make)
            .toSet()
            .toList()
          ..sort();
    _state['selectedMake'] = selectedMatch.make;
    _state['selectedVehicle'] = selectedMatch.vehicle;
    _state['vehicleSuggestedFromChat'] = isSuggested;
    _state['searchResults'] = selectedMatch.vehicle == null
        ? _vehicleEntries
              .where(
                (vehicle) =>
                    vehicle.make == selectedMatch.make &&
                    vehicle.isMotorcycle == selectedMatch.isMotorcycle &&
                    (selectedMatch.modelQuery == null ||
                        vehicle.model.toLowerCase().contains(
                          selectedMatch.modelQuery!,
                        )),
              )
              .toList()
        : <VehicleEntry>[];
    _controllers['modelSearch']!.text = selectedMatch.modelQuery ?? '';
    if (selectedMatch.vehicle != null) {
      _controllers['bbm']!.text = selectedMatch.vehicle!.consumption
          .toStringAsFixed(0);
      final fuel = selectedMatch.vehicle!.fuelType;
      _state['fuelType'] = fuelTypes.any((option) => option['label'] == fuel)
          ? fuel
          : fuel.toLowerCase().contains('solar') ||
                fuel.toLowerCase().contains('dex')
          ? 'Solar'
          : 'Pertalite';
    }
  }

  Future<({double lat, double lon})?> _geocodeChatPlace(String place) async {
    final uri = Uri.https('nominatim.openstreetmap.org', '/search', {
      'q': '$place, Indonesia',
      'format': 'jsonv2',
      'limit': '1',
    });
    try {
      final response = await http
          .get(uri, headers: {'User-Agent': 'JalanYokApp/1.0'})
          .timeout(const Duration(seconds: 8));
      if (response.statusCode != 200) return null;
      final results = jsonDecode(response.body) as List<dynamic>;
      if (results.isEmpty) return null;
      final first = results.first as Map<String, dynamic>;
      return (
        lat: double.parse(first['lat'].toString()),
        lon: double.parse(first['lon'].toString()),
      );
    } catch (_) {
      return null;
    }
  }

  Future<void> _estimateChatRoute() async {
    final draft = _chatDraft;
    final destination = _selectedDestination;
    if (_estimatingChatRoute ||
        _chatRouteEstimated ||
        draft == null ||
        destination == null ||
        (draft.suggestedTransport != 'Mobil' &&
            draft.suggestedTransport != 'Motor')) {
      return;
    }
    _estimatingChatRoute = true;
    try {
      final originName = draft.originQuery?.trim().isNotEmpty == true
          ? draft.originQuery!.trim()
          : _currentLocationName;
      final origin = await _geocodeChatPlace(originName);
      final target = await _geocodeChatPlace(
        '${destination.title}, ${destination.location}',
      );
      if (!mounted || origin == null || target == null) return;

      final routeUri = Uri.parse(
        'https://router.project-osrm.org/route/v1/driving/'
        '${origin.lon},${origin.lat};${target.lon},${target.lat}?overview=false',
      );
      final response = await http
          .get(routeUri)
          .timeout(const Duration(seconds: 12));
      if (response.statusCode != 200) return;
      final data = jsonDecode(response.body) as Map<String, dynamic>;
      final routes = data['routes'] as List<dynamic>?;
      if (data['code'] != 'Ok' || routes == null || routes.isEmpty) return;
      final oneWayKm =
          ((routes.first as Map<String, dynamic>)['distance'] as num)
              .toDouble() /
          1000;
      final roundTripKm = (oneWayKm * 2).ceilToDouble();
      final isMotor = draft.suggestedTransport == 'Motor';
      final vehicle = _state['selectedVehicle'] as VehicleEntry?;
      final consumption = vehicle?.consumption ?? (isMotor ? 45.0 : 12.0);
      final fuelPrice = fuelTypes
          .where((fuel) => fuel['label'] == _state['fuelType'])
          .map((fuel) => fuel['harga'] as double)
          .toList();
      final selectedFuelPrice = fuelPrice.isEmpty ? 10000.0 : fuelPrice.first;
      final estimatedFuel = (roundTripKm / consumption * selectedFuelPrice)
          .round();
      final transportReserve = draft.allocation.transport;
      final estimatedToll = ((transportReserve * .2) ~/ 1000) * 1000;
      final remainingTransport =
          (transportReserve - estimatedFuel - estimatedToll).clamp(
            0,
            transportReserve,
          );
      if (!mounted || !identical(_chatDraft, draft)) return;
      setState(() {
        _chatRouteEstimated = true;
        _controllers['jarak']!.text = roundTripKm.toStringAsFixed(0);
        _controllers['tol']!.text = estimatedToll.toString();
        _controllers['lainnya']!.text =
            (draft.allocation.other + remainingTransport).toString();
        _transportReserveInOther = remainingTransport > 0;
        _transportBucketAmount = transportReserve;
      });
    } finally {
      _estimatingChatRoute = false;
    }
  }

  Destination _mapApiDestination(ApiDestination destination) {
    return Destination(
      id: destination.id.toString(),
      title: destination.nama,
      location: destination.lokasi,
      image: destination.gambar,
      rating: destination.rating,
      visitors: destination.kategori,
      tiket: 10000,
      waktu: 2,
    );
  }

  Future<void> _fetchCurrentLocation() async {
    try {
      bool serviceEnabled = await Geolocator.isLocationServiceEnabled();
      if (!serviceEnabled) {
        setState(() {
          _currentLocationName = 'GPS mati. Ketuk untuk coba lagi';
          _locationError = true;
        });
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: const Text('Aktifkan GPS/Lokasi di pengaturan HP Anda'),
              action: SnackBarAction(
                label: 'BUKA',
                onPressed: () => Geolocator.openLocationSettings(),
              ),
            ),
          );
        }
        return;
      }
      LocationPermission permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
        if (permission == LocationPermission.denied) {
          setState(() {
            _currentLocationName = 'Izin lokasi ditolak';
            _locationError = true;
          });
          return;
        }
      }
      if (permission == LocationPermission.deniedForever) {
        setState(() {
          _currentLocationName = 'Izin lokasi ditolak permanen';
          _locationError = true;
        });
        return;
      }
      setState(() {
        _currentLocationName = 'Mendeteksi lokasi...';
        _locationError = false;
      });
      Position position;
      try {
        position = await Geolocator.getCurrentPosition(
          locationSettings: const LocationSettings(
            timeLimit: Duration(seconds: 5),
          ),
        );
      } catch (e) {
        Position? lastKnown = await Geolocator.getLastKnownPosition();
        if (lastKnown != null) {
          position = lastKnown;
        } else {
          setState(() {
            _currentLocationName = 'Lokasi tidak ditemukan';
            _locationError = true;
          });
          return;
        }
      }
      try {
        final url = Uri.parse(
          'https://nominatim.openstreetmap.org/reverse?lat=${position.latitude}&lon=${position.longitude}&format=json&zoom=14',
        );
        final response = await http
            .get(url, headers: {'User-Agent': 'JalanYokApp/1.0'})
            .timeout(const Duration(seconds: 5));
        if (response.statusCode == 200) {
          final data = json.decode(response.body);
          final address = data['address'];
          String placeName =
              address['suburb'] ??
              address['village'] ??
              address['city_district'] ??
              address['city'] ??
              address['town'] ??
              address['county'] ??
              'Lokasi Ditemukan';
          String city =
              address['city'] ?? address['town'] ?? address['county'] ?? '';
          setState(() {
            _currentLocationName = city.isNotEmpty && placeName != city
                ? '$placeName, $city'
                : placeName;
            _locationError = false;
          });
        } else {
          setState(() {
            _currentLocationName =
                'Lat: ${position.latitude.toStringAsFixed(4)}, Lng: ${position.longitude.toStringAsFixed(4)}';
            _locationError = false;
          });
        }
      } catch (e) {
        setState(() {
          _currentLocationName =
              'Lat: ${position.latitude.toStringAsFixed(4)}, Lng: ${position.longitude.toStringAsFixed(4)}';
          _locationError = false;
        });
      }
    } catch (e) {
      setState(() {
        _currentLocationName = 'Gagal mendeteksi lokasi';
        _locationError = true;
      });
    }
  }

  @override
  void dispose() {
    ChatPlanDraftTransfer.pending.removeListener(_consumeChatDraft);
    for (final controller in _controllers.values) {
      controller.dispose();
    }
    _tabController.dispose();
    super.dispose();
  }

  void _onStateChanged(String key, dynamic value) {
    if (key == 'transport' ||
        key == 'selectedMake' ||
        key == 'selectedVehicle' ||
        key == 'searchIsMotor' ||
        key == 'tipeKendaraan') {
      _vehicleEditedByUser = true;
      _state['vehicleSuggestedFromChat'] = false;
    }
    setState(() {
      if (key == 'transport' && value is String && _chatDraft != null) {
        final newPublic = value == 'Bus' || value == 'Kereta';
        if (newPublic && _transportReserveInOther) {
          final other = int.tryParse(_controllers['lainnya']!.text) ?? 0;
          final moved = other < _transportBucketAmount
              ? other
              : _transportBucketAmount;
          _controllers['lainnya']!.text = (other - moved).toString();
          _controllers['tiketTransport']!.text = moved.toString();
          _transportBucketAmount = moved;
          _transportReserveInOther = false;
        } else if (!newPublic && !_transportReserveInOther) {
          final moved = int.tryParse(_controllers['tiketTransport']!.text) ?? 0;
          final other = int.tryParse(_controllers['lainnya']!.text) ?? 0;
          _controllers['lainnya']!.text = (other + moved).toString();
          _controllers['tiketTransport']!.clear();
          _transportBucketAmount = moved;
          _transportReserveInOther = true;
        }
      }
      _state[key] = value;
      if (key == 'transport' &&
          value is String &&
          (value == 'Mobil' || value == 'Motor') &&
          _chatDraft != null &&
          _vehicleEntries.isNotEmpty &&
          _state['selectedVehicle'] == null &&
          _state['selectedMake'] == null) {
        _applyDraftVehicle(_chatDraft!, transportOverride: value);
      }
    });
  }

  void _hitungBudget() {
    if (_state['transport'] == 'Belum dipilih') {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Pilih transportasi dahulu.')),
      );
      return;
    }
    if (_selectedDestination == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Pilih tujuan wisata dahulu.')),
      );
      return;
    }
    final transport = _state['transport'] as String;
    final fuelType = _state['fuelType'] as String;
    final isKendaraanPribadi = transport == 'Mobil' || transport == 'Motor';
    final jarak = double.tryParse(_controllers['jarak']!.text) ?? 0;
    final konsumsiBbm = double.tryParse(_controllers['bbm']!.text) ?? 0;
    final penumpang = int.tryParse(_controllers['penumpang']!.text) ?? 1;
    final durasi = int.tryParse(_controllers['durasi']!.text) ?? 1;
    final frekuensiMakan = _state['frekuensiMakan'] as int;

    // Get fuel price
    double hargaBbm = 10000;
    for (var f in fuelTypes) {
      if (f['label'] == fuelType) {
        hargaBbm = f['harga'] as double;
        break;
      }
    }

    // 1. BBM
    _biaya['bbm'] = isKendaraanPribadi && konsumsiBbm > 0
        ? (jarak / konsumsiBbm) * hargaBbm
        : 0;
    // 2. Tol
    _biaya['tol'] = isKendaraanPribadi
        ? (double.tryParse(_controllers['tol']!.text) ?? 0)
        : 0;
    // 3. Transport umum
    _biaya['transportUmum'] = !isKendaraanPribadi
        ? (double.tryParse(_controllers['tiketTransport']!.text) ?? 0)
        : 0;
    // 4. Tiket masuk
    _biaya['tiket'] = (_state['isTiketOtomatis'] as bool)
        ? (_selectedDestination!.tiket > 0
              ? _selectedDestination!.tiket
              : _budgetSettings['default_ticket']!)
        : (double.tryParse(_controllers['tiket']!.text) ?? 0);
    // 5. Parkir
    _biaya['parkir'] = (_state['isParkirOtomatis'] as bool)
        ? (!isKendaraanPribadi
              ? 0
              : transport == 'Motor'
              ? _budgetSettings['parking_motor']!
              : _budgetSettings['parking_car']!)
        : (double.tryParse(_controllers['parkir']!.text) ?? 0);
    // 6. Makan
    final budgetMakan = double.tryParse(_controllers['makan']!.text) ?? 0;
    _biaya['makan'] = budgetMakan * frekuensiMakan * penumpang * durasi;
    // 7. Penginapan
    final hargaMalam =
        double.tryParse(_controllers['hargaPenginapan']!.text) ?? 0;
    final jumlahMalam = int.tryParse(_controllers['jumlahMalam']!.text) ?? 0;
    final jumlahKamar = int.tryParse(_controllers['jumlahKamar']!.text) ?? 1;
    _biaya['penginapan'] = hargaMalam * jumlahMalam * jumlahKamar;
    // 8. Oleh-oleh
    _biaya['olehOleh'] = double.tryParse(_controllers['olehOleh']!.text) ?? 0;
    // 9. Lain-lain
    _biaya['lainnya'] = double.tryParse(_controllers['lainnya']!.text) ?? 0;
    // Subtotal
    _biaya['subtotal'] =
        _biaya['bbm']! +
        _biaya['tol']! +
        _biaya['transportUmum']! +
        _biaya['tiket']! +
        _biaya['parkir']! +
        _biaya['makan']! +
        _biaya['penginapan']! +
        _biaya['olehOleh']! +
        _biaya['lainnya']!;
    // 10. Dana darurat
    _biaya['danaDarurat'] = (_state['isDanaDarurat'] as bool)
        ? _biaya['subtotal']! *
              ((_budgetSettings['emergency_percent'] ?? 10) / 100)
        : 0;
    // Total
    _biaya['total'] = _biaya['subtotal']! + _biaya['danaDarurat']!;

    setState(() {});
    _tabController.animateTo(1);
  }

  Future<void> _simpanKeRiwayat() async {
    final user = await AuthService.getCurrentUser();
    if (user == null || _selectedDestination == null) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Harap login dan pilih destinasi.')),
        );
      }
      return;
    }

    final totalBudget = _biaya['total'] ?? 0;
    if (totalBudget <= 0) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Hitung budget terlebih dahulu.')),
        );
      }
      return;
    }

    final history = TripHistory(
      userId: user.id!,
      destinationId: _selectedDestination!.id!,
      transport: _state['transport'] as String,
      totalBudget: totalBudget,
      date: DateTime.now().toIso8601String().split('T').first,
      destinationTitle: _selectedDestination!.title,
      destinationImage: _selectedDestination!.image,
      destinationLocation: _selectedDestination!.location,
      details: _buildHistoryDetailsSnapshot(),
    );

    try {
      await FirestoreService.instance.insertTripHistory(history);
      HistoryRefreshService.bump();
      await FirestoreService.instance.addAuditLog(
        actorId: user.id!,
        actorName: user.name,
        action: 'save_trip_history',
        target: _selectedDestination!.title,
        metadata: {
          'transport': _state['transport'],
          'total_budget': totalBudget,
        },
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Berhasil disimpan ke Riwayat!')),
        );
        _resetForm();
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Gagal menyimpan riwayat: $e')));
      }
    }
  }

  void _resetForm() {
    setState(() {
      _chatDraft = null;
      _controllers['budget']?.clear();
      _controllers['bbm']?.clear();
      _controllers['jarak']?.clear();
      _controllers['tiket']?.clear();
      _controllers['parkir']?.clear();
      _controllers['makan']?.clear();
      _controllers['penumpang']?.text = '1';
      _controllers['durasi']?.text = '1';
      _controllers['hargaPenginapan']?.text = '0';
      _controllers['jumlahMalam']?.text = '0';
      _controllers['jumlahKamar']?.text = '1';
      _controllers['tol']?.clear();
      _controllers['tiketTransport']?.clear();
      _controllers['olehOleh']?.clear();
      _controllers['lainnya']?.clear();
      _controllers['platNomor']?.clear();
      _controllers['modelSearch']?.clear();

      _state['transport'] = 'Mobil';
      _state['tipeKendaraan'] = null;
      _state['fuelType'] = 'Pertalite';
      _state['tipeAkomodasi'] = 'Tidak Menginap';
      _state['frekuensiMakan'] = 3;
      _state['isTiketOtomatis'] = true;
      _state['isParkirOtomatis'] = true;
      _state['isDanaDarurat'] = false;
      _state['selectedVehicle'] = null;
      _state['selectedMake'] = null;
      _state['searchIsMotor'] = false;
      _state['searchResults'] = <dynamic>[];
      _state['vehicleMakes'] = _vehicleEntries.isEmpty
          ? VehicleDatabase.carMakes
          : (_vehicleEntries
                .where((vehicle) => !vehicle.isMotorcycle)
                .map((vehicle) => vehicle.make)
                .toSet()
                .toList()
              ..sort());

      _resetKey++;
      if (destinations.isNotEmpty) {
        _selectedDestination = null;
      } else {
        _selectedDestination = null;
      }

      _biaya.updateAll((key, value) => 0);

      _tabController.animateTo(0);
    });
  }

  Map<String, dynamic> _buildHistoryDetailsSnapshot() {
    String text(String key) => _controllers[key]?.text ?? '';
    final selectedVehicle = _state['selectedVehicle'] as VehicleEntry?;

    return {
      'form': {
        'budget': text('budget'),
        'bbm': text('bbm'),
        'jarak': text('jarak'),
        'tiket': text('tiket'),
        'parkir': text('parkir'),
        'makan': text('makan'),
        'penumpang': text('penumpang'),
        'durasi': text('durasi'),
        'hargaPenginapan': text('hargaPenginapan'),
        'jumlahMalam': text('jumlahMalam'),
        'jumlahKamar': text('jumlahKamar'),
        'tol': text('tol'),
        'tiketTransport': text('tiketTransport'),
        'olehOleh': text('olehOleh'),
        'lainnya': text('lainnya'),
      },
      'state': {
        'transport': _state['transport'],
        'fuelType': _state['fuelType'],
        'tipeAkomodasi': _state['tipeAkomodasi'],
        'frekuensiMakan': _state['frekuensiMakan'],
        'isTiketOtomatis': _state['isTiketOtomatis'],
        'isParkirOtomatis': _state['isParkirOtomatis'],
        'isDanaDarurat': _state['isDanaDarurat'],
        'selectedMake': _state['selectedMake'],
        'searchIsMotor': _state['searchIsMotor'],
        'selectedVehicle': _vehicleSnapshot(selectedVehicle),
        'budgetSettings': Map<String, double>.from(_budgetSettings),
      },
      'biaya': Map<String, double>.from(_biaya),
    };
  }

  Map<String, dynamic>? _vehicleSnapshot(VehicleEntry? vehicle) {
    if (vehicle == null) return null;
    return {
      'id': vehicle.id,
      'make': vehicle.make,
      'model': vehicle.model,
      'type': vehicle.type,
      'year': vehicle.year,
      'transmission': vehicle.transmission,
      'colour': vehicle.colour,
      'tankCapacityLiter': vehicle.tankCapacityLiter,
      'price': vehicle.price,
      'engineCc': vehicle.engineCc,
      'fuelType': vehicle.fuelType,
      'consumption': vehicle.consumption,
    };
  }

  void _bukaPeta() {
    if (_selectedDestination == null) return;
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => MapScreen(
          destination: _selectedDestination!,
          originQuery: _chatDraft?.originQuery,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_isLoading) {
      return const Scaffold(
        backgroundColor: Colors.white,
        body: Center(
          child: CircularProgressIndicator(color: Color(0xFF007AFF)),
        ),
      );
    }
    return Scaffold(
      backgroundColor: Colors.white,
      body: Column(
        children: [
          _buildHeader(),
          if (_chatDraft != null) _buildChatDraftSummary(),
          _buildTabBar(),
          Expanded(
            child: Container(
              color: Colors.white,
              padding: const EdgeInsets.all(16),
              child: Container(
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(24),
                  border: Border.all(color: Colors.grey.shade300),
                ),
                child: TabBarView(
                  controller: _tabController,
                  physics: const NeverScrollableScrollPhysics(),
                  children: [
                    BudgetFormTab(
                      state: _state,
                      controllers: _controllers,
                      onHitung: _hitungBudget,
                      onStateChanged: _onStateChanged,
                      destinations: destinations,
                      selectedDestination: _selectedDestination,
                      onDestinationChanged: (d) =>
                          setState(() => _selectedDestination = d),
                    ),
                    BudgetResultTab(
                      biaya: _biaya,
                      state: _state,
                      controllers: _controllers,
                      onEdit: () => _tabController.animateTo(0),
                      onBukaPeta: _bukaPeta,
                      onSimpan: _simpanKeRiwayat,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  String _rupiah(int value) {
    final digits = value.toString();
    return 'Rp${digits.replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (match) => '.')}';
  }

  Widget _buildChatDraftSummary() {
    final draft = _chatDraft!;
    final allocation = draft.allocation;
    final transport = _state['transport'] as String;
    final privateVehicle = transport == 'Mobil' || transport == 'Motor';
    final selectedVehicle = _state['selectedVehicle'] as VehicleEntry?;
    final selectedMake = _state['selectedMake'] as String?;
    final details = <String>[
      'Transport ${_rupiah(allocation.transport)}',
      if (allocation.lodgingTotal > 0)
        'Penginapan ${_rupiah(allocation.lodgingTotal)}',
      'Makan ${_rupiah(allocation.mealTotal)}',
      'Tiket ${_rupiah(allocation.tickets)}',
      'Oleh-oleh ${_rupiah(allocation.souvenirs)}',
      'Lainnya ${_rupiah(allocation.other)}',
    ];
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.fromLTRB(16, 8, 16, 4),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFFEAF3FF),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            draft.budget > 0
                ? 'Draft dari chat: ${_rupiah(draft.budget)} • ${draft.passengers} orang • ${draft.days} hari'
                : 'Draft dari chat: detail yang sudah dibahas terisi; lengkapi informasi yang belum disebut.',
            style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12),
          ),
          const SizedBox(height: 4),
          Text(details.join(' • '), style: const TextStyle(fontSize: 11)),
          Text(
            'Transportasi: $transport',
            style: const TextStyle(fontSize: 11),
          ),
          if (selectedVehicle != null)
            Text(
              'Kendaraan: ${selectedVehicle.displayName}',
              style: const TextStyle(fontSize: 11),
            ),
          if (selectedVehicle == null && selectedMake != null)
            Text(
              'Merek $selectedMake terisi. Pilih model kendaraan untuk menghitung BBM lebih akurat.',
              style: const TextStyle(fontSize: 11),
            ),
          if (transport == 'Belum dipilih')
            const Text(
              'Pilih transportasi sebelum menghitung budget.',
              style: TextStyle(color: Color(0xFFB64B35), fontSize: 11),
            ),
          if (_selectedDestination == null)
            const Text(
              'Pilih tujuan wisata sebelum menghitung budget.',
              style: TextStyle(color: Color(0xFFB64B35), fontSize: 11),
            ),
          if (privateVehicle)
            Text(
              _chatRouteEstimated
                  ? 'Jarak PP diambil dari rute jalan. Biaya tol adalah estimasi alokasi; periksa sebelum menghitung.'
                  : 'Sedang mencari rute jalan untuk mengisi jarak PP dan estimasi BBM. Biaya tol tetap perlu diperiksa.',
              style: const TextStyle(fontSize: 11),
            ),
        ],
      ),
    );
  }

  Widget _buildHeader() {
    return Stack(
      children: [
        Container(
          width: double.infinity,
          height: 200,
          decoration: const BoxDecoration(
            color: Color(0xFF007AFF),
            image: DecorationImage(
              image: AssetImage('assets/images/travel.jpg'),
              fit: BoxFit.cover,
            ),
          ),
        ),
        SafeArea(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const SizedBox(height: 32),
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(16),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.1),
                        blurRadius: 10,
                        offset: const Offset(0, 4),
                      ),
                    ],
                  ),
                  child: Row(
                    children: [
                      Column(
                        children: [
                          Container(
                            width: 12,
                            height: 12,
                            decoration: BoxDecoration(
                              color: const Color(
                                0xFF007AFF,
                              ).withValues(alpha: 0.2),
                              shape: BoxShape.circle,
                            ),
                            child: Center(
                              child: Container(
                                width: 6,
                                height: 6,
                                decoration: const BoxDecoration(
                                  color: Color(0xFF007AFF),
                                  shape: BoxShape.circle,
                                ),
                              ),
                            ),
                          ),
                          Container(
                            width: 2,
                            height: 24,
                            color: Colors.grey.shade300,
                          ),
                          const Icon(
                            Icons.location_on,
                            color: Colors.red,
                            size: 16,
                          ),
                        ],
                      ),
                      const SizedBox(width: 16),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            GestureDetector(
                              onTap: _displayLocationError
                                  ? _fetchCurrentLocation
                                  : null,
                              child: Row(
                                children: [
                                  if (!_displayLocationError)
                                    Icon(
                                      _chatDraft?.originQuery == null
                                          ? Icons.my_location
                                          : Icons.chat_bubble_outline,
                                      size: 12,
                                      color: Colors.green,
                                    )
                                  else
                                    const Icon(
                                      Icons.location_off,
                                      size: 12,
                                      color: Colors.red,
                                    ),
                                  const SizedBox(width: 4),
                                  Expanded(
                                    child: Text(
                                      _displayOrigin,
                                      style: TextStyle(
                                        color: _displayLocationError
                                            ? Colors.red
                                            : Colors.grey,
                                        fontSize: 12,
                                      ),
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                  if (_displayLocationError)
                                    const Icon(
                                      Icons.refresh,
                                      size: 12,
                                      color: Colors.blue,
                                    ),
                                ],
                              ),
                            ),
                            const Divider(height: 16),
                            Autocomplete<Destination>(
                              key: ValueKey(_resetKey),
                              initialValue: TextEditingValue(
                                text: _selectedDestination?.title ?? '',
                              ),
                              displayStringForOption: (o) => o.title,
                              optionsBuilder: (v) => v.text.isEmpty
                                  ? destinations
                                  : destinations.where(
                                      (o) => o.title.toLowerCase().contains(
                                        v.text.toLowerCase(),
                                      ),
                                    ),
                              onSelected: (s) =>
                                  setState(() => _selectedDestination = s),
                              fieldViewBuilder:
                                  (context, ctrl, node, onSubmit) => TextField(
                                    controller: ctrl,
                                    focusNode: node,
                                    style: const TextStyle(
                                      fontWeight: FontWeight.bold,
                                      fontSize: 14,
                                      color: Colors.black87,
                                    ),
                                    decoration: const InputDecoration(
                                      isDense: true,
                                      contentPadding: EdgeInsets.zero,
                                      border: InputBorder.none,
                                      hintText: 'Cari Tujuan...',
                                      hintStyle: TextStyle(
                                        fontWeight: FontWeight.normal,
                                        color: Colors.grey,
                                      ),
                                    ),
                                  ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildTabBar() {
    return Container(
      color: Colors.white,
      child: TabBar(
        controller: _tabController,
        labelColor: Colors.orange,
        unselectedLabelColor: Colors.grey,
        indicatorColor: Colors.orange,
        indicatorWeight: 3,
        tabs: const [
          Tab(text: 'Hitung Budget'),
          Tab(text: 'Hasil'),
        ],
      ),
    );
  }
}
