import 'package:flutter_test/flutter_test.dart';
import 'package:jalanyok2/features/plan/presentation/pages/map_screen.dart';

void main() {
  test('OSRM GeoJSON route keeps latitude and longitude in map order', () {
    final route = parseRouteJson('''
      {
        "code": "Ok",
        "routes": [{
          "distance": 4180.5,
          "duration": 720.0,
          "geometry": {"coordinates": [
            [106.827153, -6.175392],
            [106.8388, -6.185]
          ]}
        }]
      }
    ''');

    expect(route.points.length, 2);
    expect(route.points.first.latitude, -6.175392);
    expect(route.points.first.longitude, 106.827153);
    expect(route.distanceMeters, 4180.5);
    expect(route.durationSeconds, 720);
  });

  test('missing road route is reported instead of drawing a direct line', () {
    expect(
      () => parseRouteJson('{"code":"NoRoute","routes":[]}'),
      throwsFormatException,
    );
  });
}
