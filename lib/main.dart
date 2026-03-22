import 'dart:convert';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:http/http.dart' as http;
import 'package:flutter_polyline_points/flutter_polyline_points.dart';


const String googleApiKey = "AIzaSyA2MN1SkE0KjcUHfjqgpgY3qOaFK4MZDLs";

void main() => runApp(const PlannGoApp());

class PlannGoApp extends StatelessWidget {
  const PlannGoApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'PlannGo',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        primarySwatch: Colors.blue,
        elevatedButtonTheme: ElevatedButtonThemeData(
          style: ElevatedButton.styleFrom(
            backgroundColor: Colors.blueAccent,
            foregroundColor: Colors.white,
          ),
        ),
      ),
      home: const LocationSearchScreen(),
    );
  }
}

// --- DATA MODEL ---
class PlaceItem {
  final String name;
  final String address;
  final double rating;

  PlaceItem({required this.name, required this.address, required this.rating});
}


class LocationSearchScreen extends StatefulWidget {
  const LocationSearchScreen({super.key});

  @override
  State<LocationSearchScreen> createState() => _LocationSearchScreenState();
}

class _LocationSearchScreenState extends State<LocationSearchScreen> {
  String _startLocation = '';
  String _endLocation = '';
  bool _isLoading = false;

  Future<List<String>> _getSuggestions(String query) async {
    if (query.isEmpty) return [];
    final url = 'https://maps.googleapis.com/maps/api/place/autocomplete/json?input=$query&components=country:lk&key=$googleApiKey';
    try {
      final response = await http.get(Uri.parse(url));
      if (response.statusCode == 200) {
        final data = json.decode(response.body);
        return (data['predictions'] as List).map((p) => p['description'] as String).toList();
      }
    } catch (e) {
      debugPrint(e.toString());
    }
    return [];
  }

  Future<LatLng?> _getCoordinates(String address) async {
    final url = 'https://maps.googleapis.com/maps/api/geocode/json?address=${Uri.encodeComponent(address)}&key=$googleApiKey';
    try {
      final response = await http.get(Uri.parse(url));
      if (response.statusCode == 200) {
        final data = json.decode(response.body);
        if (data['status'] == 'OK' && data['results'].isNotEmpty) {
          final loc = data['results'][0]['geometry']['location'];
          return LatLng(loc['lat'], loc['lng']);
        }
      }
    } catch (e) {
      debugPrint(e.toString());
    }
    return null;
  }

  Future<void> _planTrip() async {
    if (_startLocation.isEmpty || _endLocation.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text("Please select both locations")));
      return;
    }

    setState(() => _isLoading = true);
    LatLng? startCoords = await _getCoordinates(_startLocation);
    LatLng? endCoords = await _getCoordinates(_endLocation);
    setState(() => _isLoading = false);

    if (startCoords != null && endCoords != null && mounted) {
      Navigator.push(
        context,
        MaterialPageRoute(
          builder: (context) => TripDashboardScreen(
            startLocation: startCoords,
            endLocation: endCoords,
            startName: _startLocation,
            endName: _endLocation,
          ),
        ),
      );
    } else {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text("Could not find locations. Try again.")));
    }
  }

  Widget _buildSearchField(String label, IconData icon, Function(String) onSelected) {
    return Autocomplete<String>(
      optionsBuilder: (TextEditingValue textEditingValue) => _getSuggestions(textEditingValue.text),
      onSelected: onSelected,
      fieldViewBuilder: (context, controller, focusNode, onFieldSubmitted) {
        return TextField(
          controller: controller,
          focusNode: focusNode,
          decoration: InputDecoration(
            labelText: label,
            prefixIcon: Icon(icon, color: Colors.blueAccent),
            border: const OutlineInputBorder(),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Plan Your Trip'), backgroundColor: Colors.blueAccent),
      body: Padding(
        padding: const EdgeInsets.all(16.0),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Text("Where do you want to go?", style: TextStyle(fontSize: 24, fontWeight: FontWeight.bold)),
            const SizedBox(height: 30),
            _buildSearchField('Start Location (Type to search...)', Icons.my_location, (val) => _startLocation = val),
            const SizedBox(height: 20),
            _buildSearchField('Destination (Type to search...)', Icons.location_on, (val) => _endLocation = val),
            const SizedBox(height: 40),
            SizedBox(
              width: double.infinity,
              height: 50,
              child: ElevatedButton(
                onPressed: _isLoading ? null : _planTrip,
                child: _isLoading
                    ? const CircularProgressIndicator(color: Colors.white)
                    : const Text('Find Routes & Places', style: TextStyle(fontSize: 18)),
              ),
            )
          ],
        ),
      ),
    );
  }
}


class TripDashboardScreen extends StatefulWidget {
  final LatLng startLocation;
  final LatLng endLocation;
  final String startName;
  final String endName;

  const TripDashboardScreen({
    super.key, required this.startLocation, required this.endLocation, required this.startName, required this.endName,
  });

  @override
  State<TripDashboardScreen> createState() => _TripDashboardScreenState();
}

class _TripDashboardScreenState extends State<TripDashboardScreen> {
  bool _isLoadingData = true;
  Set<Polyline> _polylines = {};
  Set<Marker> _markers = {};

  List<PlaceItem> _hotels = [];
  List<PlaceItem> _attractions = [];

  @override
  void initState() {
    super.initState();
    _fetchTripData();
  }

  Future<void> _fetchTripData() async {
    // 1. Plot Route
    PolylinePoints polylinePoints = PolylinePoints(apiKey: googleApiKey);
    PolylineResult result = await polylinePoints.getRouteBetweenCoordinates(
        request: PolylineRequest(
          origin: PointLatLng(widget.startLocation.latitude, widget.startLocation.longitude),
          destination: PointLatLng(widget.endLocation.latitude, widget.endLocation.longitude),
          mode: TravelMode.driving,
        )
    );

    if (result.points.isNotEmpty) {
      _polylines.add(Polyline(
        polylineId: const PolylineId('route'),
        color: Colors.blueAccent, width: 5,
        points: result.points.map((p) => LatLng(p.latitude, p.longitude)).toList(),
      ));
    }

    // Add Start/End Markers
    _markers.add(Marker(markerId: const MarkerId('start'), position: widget.startLocation, icon: BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueGreen)));
    _markers.add(Marker(markerId: const MarkerId('end'), position: widget.endLocation, icon: BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueRed)));

    // 2. Fetch Places around Midpoint
    LatLng midpoint = LatLng(
      (widget.startLocation.latitude + widget.endLocation.latitude) / 2,
      (widget.startLocation.longitude + widget.endLocation.longitude) / 2,
    );

    await Future.wait([
      _fetchPlaces(midpoint, 'lodging').then((places) => _hotels = places),
      _fetchPlaces(midpoint, 'tourist_attraction').then((places) => _attractions = places),
    ]);

    setState(() => _isLoadingData = false);
  }

  Future<List<PlaceItem>> _fetchPlaces(LatLng center, String type) async {
    final url = 'https://maps.googleapis.com/maps/api/place/nearbysearch/json?location=${center.latitude},${center.longitude}&radius=5000&type=$type&key=$googleApiKey';
    try {
      final response = await http.get(Uri.parse(url));
      if (response.statusCode == 200) {
        final data = json.decode(response.body);
        return (data['results'] as List).map((place) => PlaceItem(
          name: place['name'],
          address: place['vicinity'] ?? 'Address not available',
          rating: place['rating'] != null ? (place['rating'] as num).toDouble() : 0.0,
        )).toList();
      }
    } catch (e) { debugPrint(e.toString()); }
    return [];
  }

  @override
  Widget build(BuildContext context) {
    if (_isLoadingData) {
      return Scaffold(
        appBar: AppBar(title: const Text('Building Your Trip...'), backgroundColor: Colors.blueAccent),
        body: const Center(child: CircularProgressIndicator()),
      );
    }

    return DefaultTabController(
      length: 4,
      child: Scaffold(
        appBar: AppBar(
          title: Text('${widget.startName.split(',')[0]} to ${widget.endName.split(',')[0]}'),
          backgroundColor: Colors.blueAccent,
          bottom: const TabBar(
            isScrollable: true,
            indicatorColor: Colors.white,
            tabs: [
              Tab(icon: Icon(Icons.map), text: "Route Map"),
              Tab(icon: Icon(Icons.hotel), text: "Hotels"),
              Tab(icon: Icon(Icons.camera_alt), text: "Places to Watch"),
              Tab(icon: Icon(Icons.directions_car), text: "Hire Vehicle"),
            ],
          ),
        ),
        body: TabBarView(
          physics: const NeverScrollableScrollPhysics(), // Prevents map swipe issues
          children: [
            // TAB 1: MAP
            GoogleMap(
              initialCameraPosition: CameraPosition(target: widget.startLocation, zoom: 10),
              markers: _markers,
              polylines: _polylines,
              onMapCreated: (controller) {
                LatLngBounds bounds = LatLngBounds(
                  southwest: LatLng(min(widget.startLocation.latitude, widget.endLocation.latitude), min(widget.startLocation.longitude, widget.endLocation.longitude)),
                  northeast: LatLng(max(widget.startLocation.latitude, widget.endLocation.latitude), max(widget.startLocation.longitude, widget.endLocation.longitude)),
                );
                controller.animateCamera(CameraUpdate.newLatLngBounds(bounds, 50));
              },
            ),

            // TAB 2: HOTELS LIST
            _buildPlacesList(_hotels, Icons.hotel, Colors.orange),

            // TAB 3: ATTRACTIONS LIST
            _buildPlacesList(_attractions, Icons.camera_alt, Colors.purple),

            // TAB 4: VEHICLE HIRE
            _buildVehicleHireTab(),
          ],
        ),
      ),
    );
  }

  // Helper to build the lists of hotels and places
  Widget _buildPlacesList(List<PlaceItem> places, IconData icon, Color iconColor) {
    if (places.isEmpty) return const Center(child: Text("No places found in this area."));
    return ListView.builder(
      itemCount: places.length,
      itemBuilder: (context, index) {
        final place = places[index];
        return Card(
          margin: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
          child: ListTile(
            leading: CircleAvatar(backgroundColor: iconColor.withOpacity(0.2), child: Icon(icon, color: iconColor)),
            title: Text(place.name, style: const TextStyle(fontWeight: FontWeight.bold)),
            subtitle: Text(place.address),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.star, color: Colors.amber, size: 16),
                Text(' ${place.rating}'),
              ],
            ),
          ),
        );
      },
    );
  }

  // Helper to build the Vehicle Hire page
  Widget _buildVehicleHireTab() {
    final vehicles = [
      {'type': 'Three Wheel (Tuk Tuk)', 'icon': Icons.electric_rickshaw, 'price': 'LKR 150 / km', 'seats': '3'},
      {'type': 'Standard Car', 'icon': Icons.directions_car, 'price': 'LKR 200 / km', 'seats': '4'},
      {'type': 'Passenger Van', 'icon': Icons.airport_shuttle, 'price': 'LKR 300 / km', 'seats': '10'},
      {'type': 'Motorbike', 'icon': Icons.two_wheeler, 'price': 'LKR 80 / km', 'seats': '1'},
    ];

    return ListView.builder(
      padding: const EdgeInsets.all(10),
      itemCount: vehicles.length,
      itemBuilder: (context, index) {
        final v = vehicles[index];
        return Card(
          elevation: 3,
          margin: const EdgeInsets.only(bottom: 12),
          child: Padding(
            padding: const EdgeInsets.all(16.0),
            child: Row(
              children: [
                Icon(v['icon'] as IconData, size: 50, color: Colors.blueGrey),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(v['type'] as String, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                      const SizedBox(height: 4),
                      Text('Est. Price: ${v['price']}'),
                      Text('Capacity: ${v['seats']} Seats'),
                    ],
                  ),
                ),
                ElevatedButton(
                  onPressed: () {
                    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text("Booking requested for ${v['type']}!")));
                  },
                  child: const Text("Hire"),
                )
              ],
            ),
          ),
        );
      },
    );
  }
}