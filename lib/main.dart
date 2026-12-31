import 'package:flutter/material.dart';
import 'package:geocoding/geocoding.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';
import 'place_field.dart';

void main() => runApp(const CabCompareApp());

class CabCompareApp extends StatelessWidget {
  const CabCompareApp({super.key});
  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Cab Compare',
      theme: ThemeData(colorSchemeSeed: Colors.indigo, useMaterial3: true),
      home: const HomeScreen(),
    );
  }
}

enum Vehicle { bike, auto, cab, suv }

class RideApp {
  final String id;
  final String name;
  final String package;
  const RideApp(this.id, this.name, this.package);
}

const rideApps = [
  RideApp('uber', 'Uber', 'com.ubercab'),
  RideApp('ola', 'Ola', 'com.olacabs.customer'),
  RideApp('rapido', 'Rapido', 'com.rapido.passenger'),
];

class Place {
  final String text;
  final double lat;
  final double lng;
  Place(this.text, this.lat, this.lng);
}

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});
  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final pickupCtrl = TextEditingController();
  final dropCtrl = TextEditingController();
  Vehicle vehicle = Vehicle.cab;
  Set<String> chosenApps = {'uber', 'ola', 'rapido'};
  bool busy = false;
  final picked = <String, Place>{};

  @override
  void initState() {
    super.initState();
    _loadPrefs();
  }

  Future<void> _loadPrefs() async {
    final prefs = await SharedPreferences.getInstance();
    final saved = prefs.getStringList('chosenApps');
    if (saved != null) chosenApps = saved.toSet();
    if (mounted) setState(() {});
  }

  Future<void> _savePrefs() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList('chosenApps', chosenApps.toList());
  }

  Future<Place?> _lookup(String text) async {
    final known = picked[text];
    if (known != null) return known;
    try {
      final results = await locationFromAddress(text);
      if (results.isEmpty) return null;
      return Place(text, results.first.latitude, results.first.longitude);
    } catch (_) {
      return null;
    }
  }

  Uri _buildLink(RideApp app, Place from, Place to) {
    switch (app.id) {
      case 'uber':
        return Uri.parse(
          'https://m.uber.com/ul/?action=setPickup'
          '&pickup[latitude]=${from.lat}&pickup[longitude]=${from.lng}'
          '&pickup[nickname]=${Uri.encodeComponent(from.text)}'
          '&dropoff[latitude]=${to.lat}&dropoff[longitude]=${to.lng}'
          '&dropoff[nickname]=${Uri.encodeComponent(to.text)}',
        );
      case 'ola':
        return Uri.parse(
          'https://olawebcdn.com/assets/ola-universal-link.html'
          '?lat=${from.lat}&lng=${from.lng}'
          '&drop_lat=${to.lat}&drop_lng=${to.lng}'
          '&category=${_olaCategory()}',
        );
      default:
        return Uri.parse(
          'https://rapido.bike/?pickup_lat=${from.lat}&pickup_lng=${from.lng}'
          '&drop_lat=${to.lat}&drop_lng=${to.lng}',
        );
    }
  }

  String _olaCategory() {
    switch (vehicle) {
      case Vehicle.bike:
        return 'bike';
      case Vehicle.auto:
        return 'auto';
      case Vehicle.suv:
        return 'suv';
      case Vehicle.cab:
        return 'mini';
    }
  }

  Future<void> _open(RideApp app) async {
    if (pickupCtrl.text.trim().isEmpty || dropCtrl.text.trim().isEmpty) {
      _snack('Enter pickup and drop first');
      return;
    }
    setState(() => busy = true);
    final from = await _lookup(pickupCtrl.text.trim());
    final to = await _lookup(dropCtrl.text.trim());
    setState(() => busy = false);
    if (from == null || to == null) {
      _snack('Could not find one of the places. Try adding the area name.');
      return;
    }
    final ok = await launchUrl(
      _buildLink(app, from, to),
      mode: LaunchMode.externalApplication,
    );
    if (!ok) _snack('Could not open ${app.name}');
  }

  void _snack(String msg) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Cab Compare')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          PlaceField(
            controller: pickupCtrl,
            label: 'Pickup',
            icon: Icons.my_location,
            onPicked: (text, lat, lng) =>
                picked[text.trim()] = Place(text.trim(), lat, lng),
          ),
          const SizedBox(height: 12),
          PlaceField(
            controller: dropCtrl,
            label: 'Drop',
            icon: Icons.location_on,
            onPicked: (text, lat, lng) =>
                picked[text.trim()] = Place(text.trim(), lat, lng),
          ),
          const SizedBox(height: 20),
          const Text('Vehicle', style: TextStyle(fontWeight: FontWeight.bold)),
          const SizedBox(height: 8),
          SegmentedButton<Vehicle>(
            segments: const [
              ButtonSegment(value: Vehicle.bike, label: Text('Bike')),
              ButtonSegment(value: Vehicle.auto, label: Text('Auto')),
              ButtonSegment(value: Vehicle.cab, label: Text('Cab')),
              ButtonSegment(value: Vehicle.suv, label: Text('SUV')),
            ],
            selected: {vehicle},
            onSelectionChanged: (s) => setState(() => vehicle = s.first),
          ),
          const SizedBox(height: 20),
          const Text('My ride apps',
              style: TextStyle(fontWeight: FontWeight.bold)),
          ...rideApps.map((app) => CheckboxListTile(
                title: Text(app.name),
                value: chosenApps.contains(app.id),
                onChanged: (v) {
                  setState(() {
                    v == true
                        ? chosenApps.add(app.id)
                        : chosenApps.remove(app.id);
                  });
                  _savePrefs();
                },
              )),
          const SizedBox(height: 12),
          if (busy) const Center(child: CircularProgressIndicator()),
          ...rideApps.where((a) => chosenApps.contains(a.id)).map(
                (app) => Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: FilledButton.icon(
                    onPressed: busy ? null : () => _open(app),
                    icon: const Icon(Icons.open_in_new),
                    label: Text('Open ${app.name}'),
                  ),
                ),
              ),
        ],
      ),
    );
  }
}
