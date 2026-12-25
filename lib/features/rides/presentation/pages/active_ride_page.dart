import 'dart:async';
import 'dart:convert';
import 'package:firebase_database/firebase_database.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';
import 'package:http/http.dart' as http;
import '../../../../core/session/captain_session.dart';
import '../../../../core/widgets/ride_chat_page.dart';
import '../../../../core/theme/app_colors.dart';

class ActiveRidePage extends StatefulWidget {
  const ActiveRidePage({super.key, required this.rideId});
  final String rideId;
  @override
  State<ActiveRidePage> createState() => _ActiveRidePageState();
}

class _ActiveRidePageState extends State<ActiveRidePage> {
  static const apiKey = String.fromEnvironment('GEOAPIFY_API_KEY', defaultValue: 'a8769512c31849feb34e29d5083b7ce9');
  final map = MapController();
  late final DatabaseReference ref;
  StreamSubscription<DatabaseEvent>? rideSub;
  StreamSubscription<Position>? gpsSub;
  Map data = {};
  LatLng? position;
  List<LatLng> route = [];
  String? error;
  String? routeError;
  bool busy = false, ready = false, routing = false;
  DateTime? lastRoute;
  String? lastStatus;
  double? remainingKm, minutes;
  int routeGeneration = 0;
  String get status => data['status']?.toString() ?? '';
  double get fare => ((data['acceptedPrice'] ?? data['fixedPrice'] ?? data['indicativePrice'] ?? 0) as num).toDouble();
  LatLng? point(String key) {
    final p = data[key];
    if (p is Map && p['lat'] is num && p['lng'] is num) {
      return LatLng((p['lat'] as num).toDouble(), (p['lng'] as num).toDouble());
    }
    return null;
  }
  LatLng? get target => point(status == 'in_progress' ? 'destination' : 'pickup');
  @override
  void initState() {
    super.initState();
    ref = FirebaseDatabase.instance.ref('rideRequests/${widget.rideId}');
    rideSub = ref.onValue.listen((event) {
      if (!mounted) return;
      final raw = event.snapshot.value;
      if (raw is! Map) { setState(() => error = 'الرحلة غير متاحة'); return; }
      final changed = raw['status'] != lastStatus;
      setState(() {
        data = raw;
        lastStatus = status;
        if (changed) { route = []; remainingKm = null; minutes = null; lastRoute = null; routeGeneration++; }
      });
      if (status == 'completed' || status == 'cancelled') { gpsSub?.cancel(); return; }
      if (changed) _route();
    }, onError: (Object e) { if (mounted) setState(() => error = 'تعذر تحميل الرحلة: $e'); });
    _gps();
  }
  Future<void> _gps() async {
    try {
      if (!await Geolocator.isLocationServiceEnabled()) throw StateError('فعّل GPS');
      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) permission = await Geolocator.requestPermission();
      if (permission == LocationPermission.denied || permission == LocationPermission.deniedForever) throw StateError('اسمح بصلاحية الموقع');
      if (!mounted) return;
      gpsSub = Geolocator.getPositionStream(locationSettings: const LocationSettings(accuracy: LocationAccuracy.high, distanceFilter: 10)).listen((p) {
        if (!mounted || p.accuracy > 100 || status == 'completed' || status == 'cancelled') return;
        setState(() => position = LatLng(p.latitude, p.longitude));
        if (ready && route.isEmpty) map.move(position!, 15);
        _route();
        if (data['acceptedDriverId'] == CaptainSession.phoneKey) {
          ref.child('captainLocation').set({'lat': p.latitude, 'lng': p.longitude, 'updatedAt': ServerValue.timestamp}).catchError((Object e) { debugPrint('Location sync: $e'); });
        }
      }, onError: (Object e) { if (mounted) setState(() => error = 'تعذر تحديث الموقع'); });
    } catch (e) { if (mounted) setState(() => error = e.toString()); }
  }
  Future<void> _route() async {
    final from = position, to = target;
    if (from == null || to == null || routing || !['accepted','arrived','in_progress'].contains(status)) return;
    if (lastRoute != null && DateTime.now().difference(lastRoute!).inSeconds < 15) return;
    routing = true;
    lastRoute = DateTime.now();
    final generation = routeGeneration;
    try {
      final uri = Uri.https('api.geoapify.com', '/v1/routing', {
        'waypoints': '${from.latitude},${from.longitude}|${to.latitude},${to.longitude}',
        'mode': 'drive', 'apiKey': apiKey,
      });
      final response = await http.get(uri).timeout(const Duration(seconds: 12));
      if (response.statusCode != 200) throw StateError('routing failed');
      final feature = jsonDecode(response.body)['features'][0];
      final geometry = feature['geometry'];
      final coords = geometry['type'] == 'LineString' ? [geometry['coordinates']] : geometry['coordinates'];
      final points = <LatLng>[];
      for (final segment in coords) {
        for (final c in segment) { points.add(LatLng((c[1] as num).toDouble(), (c[0] as num).toDouble())); }
      }
      if (!mounted || generation != routeGeneration) return;
      final props = feature['properties'];
      setState(() { route = points; remainingKm = (props['distance'] as num).toDouble()/1000; minutes = (props['time'] as num).toDouble()/60; routeError = null; });
      if (ready && points.length > 1) map.fitCamera(CameraFit.bounds(bounds: LatLngBounds.fromPoints(points), padding: const EdgeInsets.all(48)));
    } catch (_) { if (mounted && generation == routeGeneration) setState(() => routeError = 'تعذر تحميل المسار، سيتم إعادة المحاولة'); }
    finally { routing = false; if (mounted && generation != routeGeneration) _route(); }
  }
  Future<void> _action() async {
    if (busy) return;
    setState(() { busy = true; error = null; });
    try {
      if (status == 'accepted') {
        await ref.update({'status':'arrived','arrivedAt':ServerValue.timestamp});
      } else if (status == 'arrived') {
        await ref.update({'status':'in_progress','startedAt':ServerValue.timestamp});
      } else if (status == 'in_progress') {
        await _finish();
      }
    } catch (e) { if (mounted) setState(() => error = 'تعذر تنفيذ العملية: $e'); }
    finally { if (mounted) setState(() => busy = false); }
  }
  Future<void> _finish() async {
    final key = CaptainSession.phoneKey;
    if (key == null || data['acceptedDriverId'] != key || fare <= 0) throw StateError('بيانات الرحلة غير صحيحة');
    final fee = (fare * 15).round() / 100;
    final captain = FirebaseDatabase.instance.ref('captains/$key');
    final result = await captain.runTransaction((raw) {
      if (raw is! Map) return Transaction.abort();
      final d = Map<String,dynamic>.from(raw);
      final fees = Map<String,dynamic>.from(d['processedRideFees'] as Map? ?? {});
      if (fees.containsKey(widget.rideId)) return Transaction.success(d);
      final balance = (d['walletBalance'] as num?)?.toDouble() ?? 0;
      if (balance < fee) return Transaction.abort();
      d['walletBalance'] = ((balance-fee)*100).round()/100;
      d['tripsCount'] = ((d['tripsCount'] as num?)?.toInt() ?? 0)+1;
      fees[widget.rideId] = fee;
      d['processedRideFees'] = fees;
      return Transaction.success(d);
    });
    if (!result.committed) throw StateError('الرصيد غير كافٍ أو تعذر خصم رسوم الرحلة');
    await FirebaseDatabase.instance.ref('walletTransactions/$key/${widget.rideId}').set({
      'type':'ride_fee','rideId':widget.rideId,'amount':-fee,'label':'رسوم الرحلة','createdAt':ServerValue.timestamp,
    });
    await ref.update({'status':'completed','completedAt':ServerValue.timestamp,'finalFare':fare,'platformFee':fee});
    final raw = result.snapshot.value;
    if (raw is Map) {
      CaptainSession.walletBalance = (raw['walletBalance'] as num).toDouble();
      CaptainSession.tripsCount = (raw['tripsCount'] as num).toInt();
    }
  }
  @override
  void dispose() { rideSub?.cancel(); gpsSub?.cancel(); map.dispose(); super.dispose(); }
  @override
  Widget build(BuildContext context) {
    final to = target;
    final done = status == 'completed' || status == 'cancelled';
    final title = status == 'accepted' ? 'في الطريق إلى الراكب' : status == 'arrived' ? 'في انتظار الراكب' : status == 'in_progress' ? 'في الطريق إلى الوجهة' : status == 'completed' ? 'تمت الرحلة' : status == 'cancelled' ? 'تم إلغاء الرحلة' : 'الرحلة الحالية';
    return Scaffold(backgroundColor: Colors.white, body: SafeArea(child: Column(children: [
      Expanded(child: Stack(children: [
        FlutterMap(mapController: map, options: MapOptions(initialCenter: position ?? to ?? const LatLng(26.8,30.8), initialZoom: to == null ? 6 : 15, onMapReady: () { ready = true; if (route.length > 1) map.fitCamera(CameraFit.bounds(bounds: LatLngBounds.fromPoints(route), padding: const EdgeInsets.all(48))); else if (position != null) map.move(position!,15); }), children: [
          TileLayer(urlTemplate: 'https://maps.geoapify.com/v1/tile/dark-matter/{z}/{x}/{y}.png?apiKey=$apiKey', userAgentPackageName: 'com.example.yalla_go_captain', maxNativeZoom: 19),
          if (route.isNotEmpty) PolylineLayer(polylines: [Polyline(points: route, strokeWidth: 6, color: AppColors.turquoise)]),
          MarkerLayer(markers: [
            if (position != null) Marker(point: position!, width: 46, height: 46, child: const CircleAvatar(backgroundColor: AppColors.turquoise, child: Icon(Icons.navigation, color: Colors.white))),
            if (to != null) Marker(point: to, width: 46, height: 46, child: const Icon(Icons.location_on, color: Colors.orange, size: 44)),
          ]),
          RichAttributionWidget(attributions: const [TextSourceAttribution('OpenStreetMap contributors'), TextSourceAttribution('Geoapify')]),
        ]),
        Positioned(top: 12,left: 16,right: 16,child: Container(padding: const EdgeInsets.all(14), decoration: BoxDecoration(color: AppColors.navy,borderRadius: BorderRadius.circular(16)),child: Text(title,textAlign: TextAlign.center,style: const TextStyle(color: Colors.white,fontSize: 17,fontWeight: FontWeight.bold)))),
        if (routeError != null) Positioned(bottom: 35,left: 12,right: 12,child: Material(color: Colors.white,child: Text(routeError!,textAlign: TextAlign.center))),
        Positioned(right: 16,bottom: 52,child: FloatingActionButton.small(heroTag: 'activeGps',onPressed: () { if (position != null && ready) map.move(position!,16); },child: const Icon(Icons.my_location))),
      ])),
      Padding(padding: const EdgeInsets.all(18),child: Directionality(textDirection: TextDirection.rtl,child: Column(crossAxisAlignment: CrossAxisAlignment.stretch,children: [
        ListTile(contentPadding: EdgeInsets.zero,leading: const CircleAvatar(child: Icon(Icons.person)),title: Text(data['riderName']?.toString() ?? 'الراكب',style: const TextStyle(fontWeight: FontWeight.bold)),subtitle: Text(data['riderPhone']?.toString() ?? '')),
        Text((data[status == 'in_progress' ? 'destination' : 'pickup'] as Map?)?['name']?.toString() ?? 'جاري تحميل الموقع',maxLines: 2,overflow: TextOverflow.ellipsis),
        if (!done) Row(children: [Expanded(child: OutlinedButton.icon(onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => RideChatPage(rideId: widget.rideId, role: 'captain'))), icon: const Icon(Icons.chat_bubble_outline), label: const Text('رسالة'))), const SizedBox(width: 10), Expanded(child: FilledButton.icon(onPressed: () => callRideContact(context, data['riderPhone']?.toString() ?? ''), icon: const Icon(Icons.call), label: const Text('اتصال')))]),
        const Divider(),
        Row(mainAxisAlignment: MainAxisAlignment.spaceBetween,children: [
          _metric('المسافة المتبقية',remainingKm == null ? '—' : '${remainingKm!.toStringAsFixed(1)} كم'),
          _metric('الوقت',minutes == null ? '—' : '${minutes!.ceil()} د'),
          _metric('الأجرة','${fare.toStringAsFixed(2)} ج'),
        ]),
        if (error != null) Padding(padding: const EdgeInsets.only(top: 8),child: Text(error!,style: const TextStyle(color: Colors.red))),
        const SizedBox(height: 16),
        FilledButton(style: FilledButton.styleFrom(backgroundColor: AppColors.navy,minimumSize: const Size.fromHeight(54)),onPressed: busy || status.isEmpty ? null : done ? () => Navigator.pop(context) : _action,child: Text(busy ? 'جاري التنفيذ...' : done ? 'العودة للرئيسية' : status == 'accepted' ? 'وصلت إلى الراكب' : status == 'arrived' ? 'بدء الرحلة' : 'إنهاء الرحلة')),
      ]))),
    ])));
  }
  Widget _metric(String label,String value) => Column(children: [Text(label,style: const TextStyle(fontSize: 11,color: Colors.grey)),Text(value,style: const TextStyle(fontSize: 17,fontWeight: FontWeight.bold,color: AppColors.navy))]);
}
