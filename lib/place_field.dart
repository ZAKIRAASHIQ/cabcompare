import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

// Set at build time from the PLACES_KEY repository secret.
const placesKey = String.fromEnvironment('PLACES_KEY');

class Suggestion {
  final String label;
  final String? placeId;
  final double? lat;
  final double? lng;
  Suggestion(this.label, {this.placeId, this.lat, this.lng});
}

Future<List<Suggestion>> fetchSuggestions(String q) async {
  if (placesKey.isNotEmpty) {
    final res = await http.post(
      Uri.https('places.googleapis.com', '/v1/places:autocomplete'),
      headers: {'Content-Type': 'application/json', 'X-Goog-Api-Key': placesKey},
      body: jsonEncode({
        'input': q,
        'includedRegionCodes': ['in'],
        'locationBias': {
          'circle': {
            'center': {'latitude': 13.0827, 'longitude': 80.2707},
            'radius': 50000.0
          }
        }
      }),
    );
    if (res.statusCode == 200) {
      final data = jsonDecode(utf8.decode(res.bodyBytes));
      final out = <Suggestion>[];
      for (final s in (data['suggestions'] ?? [])) {
        final p = s['placePrediction'];
        if (p != null) {
          out.add(Suggestion(p['text']['text'], placeId: p['placeId']));
        }
      }
      return out;
    }
  }
  // Free OpenStreetMap search, used when there is no working Google key.
  final res = await http.get(
    Uri.https('photon.komoot.io', '/api/',
        {'q': q, 'limit': '5', 'lat': '13.0827', 'lon': '80.2707'}),
    headers: {'User-Agent': 'cab_compare test app'},
  );
  if (res.statusCode != 200) return [];
  final data = jsonDecode(utf8.decode(res.bodyBytes));
  final out = <Suggestion>[];
  for (final f in data['features']) {
    final p = f['properties'];
    final parts = <String>{};
    for (final k in ['name', 'street', 'district', 'city', 'state']) {
      if (p[k] != null) parts.add(p[k].toString());
    }
    final c = f['geometry']['coordinates'];
    out.add(Suggestion(parts.join(', '),
        lat: (c[1] as num).toDouble(), lng: (c[0] as num).toDouble()));
  }
  return out;
}

class PlaceField extends StatefulWidget {
  final TextEditingController controller;
  final String label;
  final IconData icon;
  final void Function(String label, double lat, double lng) onPicked;
  const PlaceField(
      {super.key,
      required this.controller,
      required this.label,
      required this.icon,
      required this.onPicked});
  @override
  State<PlaceField> createState() => _PlaceFieldState();
}

class _PlaceFieldState extends State<PlaceField> {
  Timer? timer;
  List<Suggestion> items = [];
  int latest = 0;

  @override
  void dispose() {
    timer?.cancel();
    super.dispose();
  }

  void _changed(String text) {
    timer?.cancel();
    final ticket = ++latest;
    if (text.trim().length < 3) {
      setState(() => items = []);
      return;
    }
    timer = Timer(const Duration(milliseconds: 500), () async {
      List<Suggestion> found = [];
      try {
        found = await fetchSuggestions(text.trim());
      } catch (_) {}
      if (mounted && ticket == latest) setState(() => items = found);
    });
  }

  Future<void> _pick(Suggestion s) async {
    latest++;
    timer?.cancel();
    widget.controller.text = s.label;
    FocusScope.of(context).unfocus();
    setState(() => items = []);
    var lat = s.lat;
    var lng = s.lng;
    if (s.placeId != null) {
      try {
        final res = await http.get(
          Uri.https('places.googleapis.com', '/v1/places/' + s.placeId!),
          headers: {'X-Goog-Api-Key': placesKey, 'X-Goog-FieldMask': 'location'},
        );
        final loc = jsonDecode(res.body)['location'];
        lat = (loc['latitude'] as num).toDouble();
        lng = (loc['longitude'] as num).toDouble();
      } catch (_) {}
    }
    if (lat != null && lng != null) widget.onPicked(s.label, lat, lng);
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          controller: widget.controller,
          onChanged: _changed,
          decoration: InputDecoration(
            labelText: widget.label,
            prefixIcon: Icon(widget.icon),
            border: const OutlineInputBorder(),
          ),
        ),
        for (final s in items)
          ListTile(
            dense: true,
            leading: const Icon(Icons.place_outlined),
            title: Text(s.label),
            onTap: () => _pick(s),
          ),
        if (items.isNotEmpty)
          Text(
            items.first.placeId != null
                ? 'Powered by Google'
                : 'Search data from OpenStreetMap contributors',
            textAlign: TextAlign.right,
            style: const TextStyle(fontSize: 11),
          ),
      ],
    );
  }
}
