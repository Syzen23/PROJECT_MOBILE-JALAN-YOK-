import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart' as http;
import 'package:jalanyok2/core/models/destination_model.dart';
import 'package:url_launcher/url_launcher.dart';

class RouteData {
  const RouteData(this.points, this.distanceMeters, this.durationSeconds);

  final List<LatLng> points;
  final double distanceMeters;
  final double durationSeconds;
}

// Parsing rute di isolate agar peta tetap responsif untuk jalur panjang.
RouteData parseRouteJson(String responseBody) {
  final data = json.decode(responseBody);
  if (data['code'] != 'Ok' ||
      data['routes'] is! List ||
      (data['routes'] as List).isEmpty) {
    throw const FormatException('Rute jalan tidak ditemukan.');
  }
  final route = data['routes'][0] as Map<String, dynamic>;
  final coordinates = route['geometry']?['coordinates'] as List<dynamic>?;
  if (coordinates == null || coordinates.length < 2) {
    throw const FormatException('Rute jalan tidak ditemukan.');
  }
  final points = coordinates
      .map(
        (coord) =>
            LatLng((coord[1] as num).toDouble(), (coord[0] as num).toDouble()),
      )
      .toList();
  return RouteData(
    points,
    (route['distance'] as num).toDouble(),
    (route['duration'] as num).toDouble(),
  );
}

class MapScreen extends StatefulWidget {
  final Destination destination;
  final String? originQuery;

  const MapScreen({super.key, required this.destination, this.originQuery});

  @override
  State<MapScreen> createState() => _MapScreenState();
}

class _MapScreenState extends State<MapScreen> {
  final MapController _mapController = MapController();
  LatLng? _currentPosition;
  LatLng? _destinationPosition;
  RouteData? _route;
  bool _isLoading = true;
  String _errorMessage = '';

  @override
  void initState() {
    super.initState();
    _initMapData();
  }

  Future<void> _initMapData() async {
    setState(() {
      _isLoading = true;
      _errorMessage = '';
    });
    try {
      if (widget.originQuery?.trim().isNotEmpty == true) {
        _currentPosition = await _geocodeDestination(
          '${widget.originQuery}, Indonesia',
        );
        if (_currentPosition == null) {
          throw const FormatException(
            'Lokasi awal dari chat tidak ditemukan di peta.',
          );
        }
        await Future.delayed(const Duration(milliseconds: 1100));
      } else {
        final position = await _determinePosition();
        _currentPosition = LatLng(position.latitude, position.longitude);
      }

      _destinationPosition = await _geocodeDestination(
        '${widget.destination.title}, Indonesia',
      );
      if (_destinationPosition == null) {
        throw const FormatException('Lokasi tujuan tidak ditemukan di peta.');
      }
      _route = await _fetchRoute(_currentPosition!, _destinationPosition!);
      if (!mounted) return;
      setState(() {
        _isLoading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _errorMessage = e is FormatException
            ? e.message
            : e is LocationServiceDisabledException
            ? 'Aktifkan GPS untuk menampilkan rute dari lokasi Anda.'
            : e is PermissionDeniedException
            ? 'Izinkan akses lokasi untuk menampilkan rute.'
            : 'Rute belum dapat dimuat. Periksa koneksi lalu coba lagi.';
        _isLoading = false;
      });
    }
  }

  Future<Position> _determinePosition() async {
    bool serviceEnabled;
    LocationPermission permission;

    serviceEnabled = await Geolocator.isLocationServiceEnabled();
    if (!serviceEnabled) {
      throw const FormatException(
        'Aktifkan GPS untuk menampilkan rute dari lokasi Anda.',
      );
    }

    permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
      if (permission == LocationPermission.denied) {
        throw const FormatException(
          'Izinkan akses lokasi untuk menampilkan rute.',
        );
      }
    }

    if (permission == LocationPermission.deniedForever) {
      throw const FormatException(
        'Izin lokasi ditolak permanen. Buka pengaturan aplikasi.',
      );
    }

    try {
      return await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          timeLimit: Duration(seconds: 12),
        ),
      );
    } catch (e) {
      final lastKnown = await Geolocator.getLastKnownPosition();
      if (lastKnown != null) return lastKnown;
      rethrow;
    }
  }

  Future<LatLng?> _geocodeDestination(String query) async {
    final url = Uri.parse(
      'https://nominatim.openstreetmap.org/search?q=${Uri.encodeComponent(query)}&format=json&limit=1',
    );
    try {
      final response = await http
          .get(url, headers: {'User-Agent': 'JalanYokApp/1.0'})
          .timeout(const Duration(seconds: 10));
      if (response.statusCode == 200) {
        final List data = json.decode(response.body);
        if (data.isNotEmpty) {
          return LatLng(
            double.parse(data[0]['lat']),
            double.parse(data[0]['lon']),
          );
        }
      }
    } catch (e) {
      debugPrint("Geocoding error: $e");
    }
    return null;
  }

  Future<RouteData> _fetchRoute(LatLng start, LatLng end) async {
    final url = Uri.parse(
      'https://router.project-osrm.org/route/v1/driving/'
      '${start.longitude},${start.latitude};${end.longitude},${end.latitude}'
      '?overview=full&geometries=geojson',
    );
    final response = await http.get(url).timeout(const Duration(seconds: 20));
    if (response.statusCode != 200) {
      throw const FormatException('Layanan rute sedang tidak tersedia.');
    }
    return compute(parseRouteJson, response.body);
  }

  void _fitRoute() {
    final route = _route;
    if (route == null) return;
    _mapController.fitCamera(
      CameraFit.coordinates(
        coordinates: route.points,
        padding: const EdgeInsets.fromLTRB(32, 90, 32, 200),
        maxZoom: 15,
      ),
    );
  }

  String get _distanceText {
    final meters = _route!.distanceMeters;
    return meters < 1000
        ? '${meters.round()} m'
        : '${(meters / 1000).toStringAsFixed(1)} km';
  }

  String get _durationText {
    final minutes = (_route!.durationSeconds / 60).ceil();
    if (minutes < 60) return '$minutes menit';
    final hours = minutes ~/ 60;
    final remainder = minutes % 60;
    return remainder == 0 ? '$hours jam' : '$hours jam $remainder menit';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text(
          'Rute Perjalanan',
          style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18),
        ),
        backgroundColor: Colors.white,
        foregroundColor: Colors.black,
        elevation: 1,
      ),
      body: _isLoading
          ? const Center(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  CircularProgressIndicator(color: Color(0xFF007AFF)),
                  SizedBox(height: 16),
                  Text(
                    'Menyiapkan peta dan rute...',
                    style: TextStyle(color: Colors.grey),
                  ),
                ],
              ),
            )
          : _errorMessage.isNotEmpty
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      Icons.route_outlined,
                      size: 48,
                      color: Color(0xFF007AFF),
                    ),
                    const SizedBox(height: 12),
                    Text(_errorMessage, textAlign: TextAlign.center),
                    const SizedBox(height: 16),
                    FilledButton.icon(
                      onPressed: _initMapData,
                      icon: const Icon(Icons.refresh),
                      label: const Text('Coba lagi'),
                    ),
                  ],
                ),
              ),
            )
          : _buildRouteMap(),
    );
  }

  Widget _buildRouteMap() {
    final route = _route!;
    return Stack(
      children: [
        FlutterMap(
          mapController: _mapController,
          options: MapOptions(
            initialCameraFit: CameraFit.coordinates(
              coordinates: route.points,
              padding: const EdgeInsets.fromLTRB(32, 90, 32, 200),
              maxZoom: 15,
            ),
          ),
          children: [
            ColorFiltered(
              colorFilter: const ColorFilter.matrix([
                -0.78,
                0,
                0,
                0,
                195,
                0,
                -0.78,
                0,
                0,
                195,
                0,
                0,
                -0.78,
                0,
                195,
                0,
                0,
                0,
                1,
                0,
              ]),
              child: TileLayer(
                urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                userAgentPackageName: 'com.mobile1.jalanyok',
              ),
            ),
            PolylineLayer(
              polylines: [
                Polyline(
                  points: route.points,
                  color: const Color(0xFF32C9FF),
                  strokeWidth: 7,
                  borderColor: const Color(0xFF10263A),
                  borderStrokeWidth: 4,
                ),
              ],
            ),
            MarkerLayer(
              markers: [
                Marker(
                  point: _currentPosition!,
                  width: 48,
                  height: 48,
                  child: Container(
                    decoration: BoxDecoration(
                      color: const Color(0xFF007AFF),
                      shape: BoxShape.circle,
                      border: Border.all(color: Colors.white, width: 3),
                      boxShadow: const [
                        BoxShadow(color: Colors.black54, blurRadius: 8),
                      ],
                    ),
                    child: const Icon(
                      Icons.navigation,
                      color: Colors.white,
                      size: 25,
                    ),
                  ),
                ),
                Marker(
                  point: _destinationPosition!,
                  width: 48,
                  height: 48,
                  child: const Icon(
                    Icons.location_on,
                    color: Color(0xFFFF5A57),
                    size: 46,
                    shadows: [Shadow(color: Colors.black87, blurRadius: 8)],
                  ),
                ),
              ],
            ),
          ],
        ),
        Positioned(
          top: 16,
          left: 16,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
            decoration: BoxDecoration(
              color: const Color(0xE91B2532),
              borderRadius: BorderRadius.circular(20),
            ),
            child: const Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.alt_route, color: Color(0xFF32C9FF), size: 18),
                SizedBox(width: 8),
                Text(
                  'RUTE PERJALANAN',
                  style: TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.bold,
                    fontSize: 12,
                    letterSpacing: 1,
                  ),
                ),
              ],
            ),
          ),
        ),
        Positioned(
          right: 16,
          top: 16,
          child: FloatingActionButton.small(
            heroTag: 'fitRoute',
            tooltip: 'Tampilkan seluruh rute',
            onPressed: _fitRoute,
            backgroundColor: const Color(0xFF1B2532),
            foregroundColor: Colors.white,
            child: const Icon(Icons.zoom_out_map),
          ),
        ),
        Positioned(
          right: 8,
          bottom: 157,
          child: Container(
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: .9),
              borderRadius: BorderRadius.circular(5),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                InkWell(
                  onTap: () => launchUrl(
                    Uri.parse('https://www.openstreetmap.org/copyright'),
                  ),
                  child: const Padding(
                    padding: EdgeInsets.all(5),
                    child: Text(
                      '© OpenStreetMap contributors',
                      style: TextStyle(fontSize: 9),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        Positioned(
          left: 16,
          right: 16,
          bottom: 16,
          child: Container(
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              color: const Color(0xFF17212E),
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: const Color(0xFF334456)),
              boxShadow: const [
                BoxShadow(
                  color: Colors.black38,
                  blurRadius: 14,
                  offset: Offset(0, 6),
                ),
              ],
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text(
                  'MENUJU TUJUAN',
                  style: TextStyle(
                    color: Color(0xFF32C9FF),
                    fontSize: 11,
                    fontWeight: FontWeight.bold,
                    letterSpacing: 1,
                  ),
                ),
                const SizedBox(height: 5),
                Text(
                  widget.destination.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 17,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 11),
                Row(
                  children: [
                    const Icon(Icons.route, size: 18, color: Color(0xFF32C9FF)),
                    const SizedBox(width: 6),
                    Text(
                      _distanceText,
                      style: const TextStyle(color: Colors.white),
                    ),
                    const SizedBox(width: 22),
                    const Icon(
                      Icons.schedule,
                      size: 18,
                      color: Color(0xFF32C9FF),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      _durationText,
                      style: const TextStyle(color: Colors.white),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
