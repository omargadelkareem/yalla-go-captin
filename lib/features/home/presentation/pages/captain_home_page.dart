import 'dart:async';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter/services.dart';
import '../../../rides/presentation/pages/active_ride_page.dart';
import 'package:firebase_database/firebase_database.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';

import '../../../../core/session/captain_session.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../wallet/presentation/pages/wallet_top_up_page.dart';
import '../../../rides/presentation/pages/available_rides_page.dart';
import '../../../history/presentation/pages/ride_history_page.dart';
import '../../../wallet/presentation/pages/wallet_page.dart';
import '../../../more/presentation/pages/more_page.dart';
import '../../../profile/presentation/pages/captain_profile_page.dart';

class CaptainHomePage extends StatefulWidget {
  const CaptainHomePage({super.key});

  @override
  State<CaptainHomePage> createState() => _CaptainHomePageState();
}

class _CaptainHomePageState extends State<CaptainHomePage> {
  bool online = false;
  final _notifications = FlutterLocalNotificationsPlugin();
  final Set<String> _notified = {};
  Future<void> _initNotifications() async {
    try {
      await _notifications.initialize(const InitializationSettings(android: AndroidInitializationSettings('@mipmap/ic_launcher')));
      await _notifications.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>()?.requestNotificationsPermission();
    } catch (e) { debugPrint('Notification init: $e'); }
  }
  Future<void> _notifyRide(String id, Map data) async {
    final token = '$id-${data['retryAt'] ?? data['createdAt']}';
    if (!_notified.add(token)) return;
    try { await _notifications.show(token.hashCode & 0x7fffffff, 'رحلة جديدة', 'افتح يلا جو لقبول الرحلة', const NotificationDetails(android: AndroidNotificationDetails('captain_requests', 'طلبات الرحلات', importance: Importance.max, priority: Priority.high, playSound: true))); } catch (e) { debugPrint('Notification show: $e'); }
  }
  StreamSubscription<DatabaseEvent>? _ridesSubscription;
  Timer? _dispatchTimer;
  Map<dynamic, dynamic> _requests = {};
  final Set<String> _dismissed = {};
  bool _checking = false;
  bool _dialogOpen = false;
  bool _accepting = false;
  String? _dispatchError;

  void _syncDispatch() {
    debugPrint('Dispatch gate: online=$online activated=$activated vehicle=${CaptainSession.vehicleType} auth=${FirebaseAuth.instance.currentUser != null}');
    if (!online || !activated || FirebaseAuth.instance.currentUser == null) {
      _ridesSubscription?.cancel();
      _ridesSubscription = null;
      _dispatchTimer?.cancel();
      _dispatchTimer = null;
      _requests = {};
      return;
    }
    if (_ridesSubscription != null) return;
    _ridesSubscription = FirebaseDatabase.instance.ref('rideRequests')
        .orderByChild('status').equalTo('searching').onValue.listen((event) {
      final raw = event.snapshot.value;
      _requests = raw is Map ? Map<dynamic, dynamic>.from(raw) : {};
      debugPrint('Dispatch received: ${_requests.length} searching rides');
      if (mounted && _dispatchError != null) setState(() => _dispatchError = null);
      _checkRequests();
    }, onError: (Object error) {
      _requests = {};
      debugPrint('Ride dispatch Firebase: $error');
      if (mounted) setState(() => _dispatchError = 'تعذر استقبال الرحلات: $error');
    });
    _dispatchTimer = Timer.periodic(const Duration(seconds: 3), (_) => _checkRequests());
  }

  double _radius(num age) => age < 10000 ? 5000 : age < 20000 ? 8000 : age < 30000 ? 12000 : age < 45000 ? 20000 : 30000;
  String _requestToken(String id, Map data) => '$id-${data['retryAt'] ?? data['createdAt']}';

  Future<void> _checkRequests() async {
    if (!mounted || FirebaseAuth.instance.currentUser == null || !online || !activated || _checking || _dialogOpen ||
        _requests.isEmpty) return;
    _requests.removeWhere((id, raw) {
      if (raw is! Map) return true;
      final stamp = raw['retryAt'] ?? raw['createdAt'];
      return stamp is! num || DateTime.now().millisecondsSinceEpoch - stamp >= 60000;
    });
    if (_requests.isEmpty) return;
    _checking = true;
    try {
      if (!await Geolocator.isLocationServiceEnabled()) { debugPrint('Dispatch rejected: GPS disabled'); return; }
      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) permission = await Geolocator.requestPermission();
      if (permission == LocationPermission.denied || permission == LocationPermission.deniedForever) { debugPrint('Dispatch rejected: GPS permission'); return; }
      final pos = await Geolocator.getCurrentPosition(locationSettings: const LocationSettings(
        accuracy: LocationAccuracy.high, timeLimit: Duration(seconds: 12)));
      debugPrint('Dispatch GPS accuracy: ${pos.accuracy}');
      if (!mounted || !online || !activated || pos.accuracy > 150) return;
      final candidates = <MapEntry<String, Map>>[];
      for (final entry in _requests.entries) {
        final data = entry.value;
        debugPrint('Dispatch candidate ${entry.key}: vehicle=${data is Map ? data['vehicleType'] : null}');
        if (data is! Map || data['vehicleType'] != CaptainSession.vehicleType ||
            _dismissed.contains(_requestToken(entry.key.toString(), data))) continue;
        final pickup = data['pickup'];
        final stamp = data['retryAt'] ?? data['createdAt'];
        if (pickup is! Map || pickup['lat'] is! num || pickup['lng'] is! num || stamp is! num) { debugPrint('Dispatch rejected: invalid pickup or timestamp'); continue; }
        final age = DateTime.now().millisecondsSinceEpoch - stamp;
        debugPrint('Dispatch age ms: $age');
        if (age >= 60000) continue;
        final distance = Geolocator.distanceBetween(pos.latitude, pos.longitude,
            (pickup['lat'] as num).toDouble(), (pickup['lng'] as num).toDouble());
        debugPrint('Dispatch pickup distance meters: $distance');
        final radius = _radius(age);
        debugPrint('Dispatch radius meters: $radius');
        if (distance > radius) continue;
        candidates.add(MapEntry(entry.key.toString(), data));
      }
      if (candidates.isNotEmpty) {
        final candidate = candidates.first;
        await _notifyRide(candidate.key, candidate.value);
        if (mounted && ModalRoute.of(context)?.isCurrent == true && WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed) await _showRequest(candidate.key, candidate.value);
      }
    } catch (error) { debugPrint('Ride dispatch GPS: $error'); } finally { _checking = false; }
  }

  Future<void> _showRequest(String id, Map data) async {
    _dialogOpen = true;
    final ref = FirebaseDatabase.instance.ref('rideRequests/$id');
    final price = data['fixedPrice'] ?? data['indicativePrice'];
    if (price is! num || price <= 0) { _dialogOpen = false; return; }
    SystemSound.play(SystemSoundType.alert);
    HapticFeedback.heavyImpact();
    bool accepted = false;
    try {
      await showDialog<void>(context: context, barrierDismissible: false, builder: (ctx) =>
        StreamBuilder<DatabaseEvent>(stream: ref.onValue, builder: (ctx, snapshot) {
          final raw = snapshot.data?.snapshot.value;
          final stamp = raw is Map ? raw['retryAt'] ?? raw['createdAt'] : null;
          final available = raw is Map && raw['status'] == 'searching' && online && activated && stamp is num && DateTime.now().millisecondsSinceEpoch - stamp < 60000;
          return StatefulBuilder(builder: (ctx, refresh) => AlertDialog(
            backgroundColor: Colors.white,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(26)),
            title: const Column(children: [Icon(Icons.navigation_rounded, color: AppColors.turquoise, size: 36), SizedBox(height: 8), Text('رحلة جديدة', textAlign: TextAlign.center, style: TextStyle(color: AppColors.navy, fontWeight: FontWeight.w900))]),
            content: Column(mainAxisSize: MainAxisSize.min, children: [
              Text('${price.toStringAsFixed(0)} جنيه', style: const TextStyle(fontSize: 32, fontWeight: FontWeight.w900, color: AppColors.navy)),
              const SizedBox(height: 16),
              ListTile(contentPadding: EdgeInsets.zero, leading: const Icon(Icons.my_location, color: AppColors.turquoise), title: const Text('مكان الركوب', textDirection: TextDirection.rtl), subtitle: Text('${data['pickup']?['name'] ?? ''}', textDirection: TextDirection.rtl)),
              const SizedBox(height: 8),
              ListTile(contentPadding: EdgeInsets.zero, leading: const Icon(Icons.location_on, color: AppColors.navy), title: const Text('الوجهة', textDirection: TextDirection.rtl), subtitle: Text('${data['destination']?['name'] ?? ''}', textDirection: TextDirection.rtl)),
              Text('${data['distanceKm'] ?? '—'} كم • ${data['durationMinutes'] ?? '—'} دقيقة', style: const TextStyle(color: AppColors.textMuted)),
              if (!available) const Text('الطلب غير متاح الآن', style: TextStyle(color: Colors.red)),
            ]),
            actions: [
              TextButton(onPressed: _accepting ? null : () { _dismissed.add(_requestToken(id, data)); Navigator.pop(ctx); }, child: const Text('رفض / إغلاق')),
              FilledButton(onPressed: !available || _accepting ? null : () async {
                refresh(() => _accepting = true);
                try {
                  final result = await ref.runTransaction((raw) {
                    if (!online || !activated || raw is! Map || raw['status'] != 'searching') return Transaction.abort();
                    final stamp = raw['retryAt'] ?? raw['createdAt'];
                    if (stamp is! num || DateTime.now().millisecondsSinceEpoch - stamp >= 60000) return Transaction.abort();
                    return Transaction.success({...raw, 'status': 'accepted',
                      'acceptedDriverId': CaptainSession.phoneKey,
                      'acceptedDriverPhone': CaptainSession.phone ?? '', 'acceptedDriverName': CaptainSession.name ?? 'كابتن Yalla Go',
                      'acceptedVehicle': CaptainSession.vehicleModel ?? 'مركبة',
                      'acceptedDriverRating': CaptainSession.rating,
                      'acceptedPrice': price, 'acceptedAt': ServerValue.timestamp});
                  });
                  accepted = result.committed;
                  if (ctx.mounted) Navigator.pop(ctx);
                } catch (_) {
                  if (ctx.mounted) refresh(() => _accepting = false);
                } finally { _accepting = false; }
              }, child: const Text('قبول الرحلة')),
            ],
          ));
        }));
      _dismissed.add(_requestToken(id, data));
      if (accepted && mounted) await Navigator.push(context, MaterialPageRoute(builder: (_) => ActiveRidePage(rideId: id)));
    } finally { _dialogOpen = false; }
  }

  StreamSubscription<DatabaseEvent>? _captainSubscription;

  @override
  void initState() {
    super.initState();
    _initNotifications();
    final key = CaptainSession.phoneKey;
    if (key != null) {
      _captainSubscription = FirebaseDatabase.instance.ref('captains/$key').onValue.listen((event) {
        final raw = event.snapshot.value;
        if (raw is Map && CaptainSession.phoneKey == key && FirebaseAuth.instance.currentUser != null) {
          final data = Map<String, dynamic>.from(raw);
          CaptainSession.hydrate(key, data);
          if (mounted) { setState(() => online = data['isOnline'] == true); _syncDispatch(); }
        }
      });
    }
  }

  @override
  void dispose() {
    _captainSubscription?.cancel();
    _ridesSubscription?.cancel();
    _dispatchTimer?.cancel();
    super.dispose();
  }

  bool get approved => CaptainSession.status == 'approved';
  bool get activated => approved &&
      CaptainSession.initialTopUpCompleted &&
      CaptainSession.rideAccessEnabled;

  Future<void> _toggleOnline() async {
    if (FirebaseAuth.instance.currentUser == null || CaptainSession.phoneKey == null || !activated) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('استقبال الرحلات غير مفعل. راجع حالة الحساب والمحفظة')),
      );
      return;
    }
    final next = !online;
    setState(() => online = next);
    try {
      await FirebaseDatabase.instance
          .ref('captains/${CaptainSession.phoneKey}')
          .update({
        'isOnline': next,
        'lastOnlineAt': ServerValue.timestamp,
      });
      _syncDispatch();
    } catch (_) {
      if (mounted) setState(() => online = !next);
    }
  }

  void _openWallet() => Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => const WalletTopUpPage()),
      );

  void _open(Widget page) => Navigator.push(context, PageRouteBuilder<void>(pageBuilder: (_, __, ___) => page, transitionDuration: const Duration(milliseconds: 300), reverseTransitionDuration: const Duration(milliseconds: 240), transitionsBuilder: (_, animation, __, child) => FadeTransition(opacity: animation, child: SlideTransition(position: Tween<Offset>(begin: const Offset(0.045, 0), end: Offset.zero).animate(CurvedAnimation(parent: animation, curve: Curves.easeOutCubic)), child: child))));

  @override
  Widget build(BuildContext context) {
    final connected = online && activated;
    return Directionality(textDirection: TextDirection.rtl, child: Scaffold(
      backgroundColor: AppColors.background,
      body: SafeArea(child: Column(children: [
        Padding(padding: const EdgeInsets.fromLTRB(18,12,18,14), child: Row(children: [
          _HomeIcon(icon: Icons.menu_rounded, onTap: () => _open(const MorePage())),
          const SizedBox(width:12),
          Expanded(child: Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
            const Text('Yalla Go  /  CAPTAIN',textDirection:TextDirection.ltr,style:TextStyle(color:AppColors.turquoiseDark,fontSize:11,fontWeight:FontWeight.w900,letterSpacing:1)),
            Text('أهلاً، ${CaptainSession.name ?? 'كابتن'}',maxLines:1,overflow:TextOverflow.ellipsis,style:const TextStyle(color:AppColors.navy,fontSize:19,fontWeight:FontWeight.w900)),
          ])),
          _HomeIcon(icon:Icons.account_balance_wallet_outlined,onTap:()=>_open(const WalletPage())),
        ])),
        Expanded(child: Padding(padding:const EdgeInsets.symmetric(horizontal:12),child:ClipRRect(borderRadius:BorderRadius.circular(24),child:Stack(children:[
          const Positioned.fill(child:_MapBackground()),
          Positioned(top:12,right:12,left:12,child:AnimatedContainer(duration:const Duration(milliseconds:300),curve:Curves.easeInOutCubic,decoration:BoxDecoration(color:connected?AppColors.navy:const Color(0xFF344653),borderRadius:BorderRadius.circular(18)),child:Padding(padding:const EdgeInsets.all(12),child:Row(children:[
            Container(width:10,height:10,decoration:BoxDecoration(shape:BoxShape.circle,color:connected?const Color(0xFF56E29A):Colors.grey)),
            const SizedBox(width:10),
            Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
              AnimatedSwitcher(duration:const Duration(milliseconds:250),child:Text(connected?'أنت متصل الآن':'أنت غير متصل',key:ValueKey(connected),style:const TextStyle(color:Colors.white,fontWeight:FontWeight.w900,fontSize:15))),
              Text(connected?'في انتظار رحلة قريبة':activated?'ابدأ استقبال الرحلات':'راجع حالة تفعيل الحساب',style:const TextStyle(color:Colors.white70,fontSize:11)),
            ])),
            Switch(value:connected,onChanged:activated?(_)=>_toggleOnline():null,activeColor:AppColors.turquoise),
          ])))),
          if(_dispatchError!=null) Positioned(top:100,right:12,left:12,child:Material(color:Colors.white,borderRadius:BorderRadius.circular(12),child:Padding(padding:const EdgeInsets.all(10),child:Text(_dispatchError!,style:const TextStyle(color:Colors.red,fontSize:12))))),
        ])))),
        Padding(padding:const EdgeInsets.fromLTRB(16,14,16,8),child:Column(children:[
          Container(padding:const EdgeInsets.all(16),decoration:BoxDecoration(color:AppColors.navy,borderRadius:BorderRadius.circular(22)),child:Row(children:[
            Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
              const Text('رصيد المحفظة',style:TextStyle(color:Colors.white70,fontSize:12)),
              Text('${CaptainSession.walletBalance.toStringAsFixed(2)} ج',style:const TextStyle(color:Colors.white,fontSize:25,fontWeight:FontWeight.w900)),
            ])),
            FilledButton.icon(onPressed:_openWallet,style:FilledButton.styleFrom(backgroundColor:AppColors.turquoise,foregroundColor:AppColors.navy),icon:const Icon(Icons.add,size:19),label:const Text('شحن')),
          ])),
          const SizedBox(height:10),
          Row(children:[
            Expanded(child:_HomeStat(icon:Icons.route_outlined,label:'إجمالي الرحلات',value:'${CaptainSession.tripsCount}')),
            const SizedBox(width:10),
            Expanded(child:_HomeStat(icon:Icons.star_rounded,label:'التقييم',value:CaptainSession.rating.toStringAsFixed(1))),
          ]),
          const SizedBox(height:10),
          SizedBox(width:double.infinity,height:48,child:FilledButton.icon(
            onPressed:connected?()=>_open(const AvailableRidesPage()):activated?_toggleOnline:_openWallet,
            style:FilledButton.styleFrom(backgroundColor:AppColors.turquoise,foregroundColor:AppColors.navy,shape:RoundedRectangleBorder(borderRadius:BorderRadius.circular(15))),
            icon:Icon(connected?Icons.local_taxi_outlined:activated?Icons.power_settings_new:Icons.account_balance_wallet_outlined),
            label:Text(connected?'الرحلات المتاحة':activated?'ابدأ استقبال الرحلات':'مراجعة المحفظة',style:const TextStyle(fontWeight:FontWeight.w900)),
          )),
        ])),
      ])),
      bottomNavigationBar: SafeArea(top:false,child:Container(decoration:const BoxDecoration(color:Colors.white,border:Border(top:BorderSide(color:Color(0xFFE5EBEF)))),padding:const EdgeInsets.symmetric(vertical:6),child:Row(children:[
        _nav(Icons.map_outlined,'الرئيسية',true,(){}),
        _nav(Icons.history_rounded,'رحلاتي',false,()=>_open(const RideHistoryPage())),
        _nav(Icons.account_balance_wallet_outlined,'المحفظة',false,()=>_open(const WalletPage())),
        _nav(Icons.person_outline,'حسابي',false,()=>_open(const CaptainProfilePage())),
      ]))),
    ));
  }
  Widget _nav(IconData icon,String label,bool selected,VoidCallback tap)=>Expanded(child:InkWell(onTap:tap,child:Padding(padding:const EdgeInsets.symmetric(vertical:5),child:Column(mainAxisSize:MainAxisSize.min,children:[
    Icon(icon,color:selected?AppColors.turquoiseDark:AppColors.textMuted,size:24),
    const SizedBox(height:3),Text(label,style:TextStyle(fontSize:11,fontWeight:selected?FontWeight.w900:FontWeight.w600,color:selected?AppColors.turquoiseDark:AppColors.textMuted)),
  ]))));
}

class _HomeIcon extends StatelessWidget {
  const _HomeIcon({required this.icon,required this.onTap});
  final IconData icon;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context)=>Material(color:Colors.white,borderRadius:BorderRadius.circular(15),child:InkWell(onTap:onTap,borderRadius:BorderRadius.circular(15),child:SizedBox(width:46,height:46,child:Icon(icon,color:AppColors.navy))));
}

class _HomeStat extends StatelessWidget {
  const _HomeStat({required this.icon,required this.label,required this.value});
  final IconData icon;
  final String label,value;
  @override
  Widget build(BuildContext context)=>Container(padding:const EdgeInsets.all(12),decoration:BoxDecoration(color:Colors.white,borderRadius:BorderRadius.circular(16)),child:Row(children:[
    Icon(icon,color:AppColors.turquoiseDark,size:23),const SizedBox(width:9),Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
      Text(label,style:const TextStyle(color:AppColors.textMuted,fontSize:10)),Text(value,style:const TextStyle(color:AppColors.navy,fontSize:19,fontWeight:FontWeight.w900)),
    ]))
  ]));
}

class _CaptainMapMarker extends StatelessWidget {
  const _CaptainMapMarker();

  @override
  Widget build(BuildContext context) => Stack(
        alignment: Alignment.center,
        children: [
          Container(
            width: 94,
            height: 94,
            decoration: const BoxDecoration(
              color: Color(0x1F08B8C5),
              shape: BoxShape.circle,
            ),
          ),
          Container(
            width: 60,
            height: 60,
            decoration: const BoxDecoration(
              color: Color(0x3008B8C5),
              shape: BoxShape.circle,
            ),
          ),
          Container(
            width: 31,
            height: 31,
            decoration: BoxDecoration(
              color: AppColors.navy,
              shape: BoxShape.circle,
              border: Border.all(color: Colors.white, width: 4),
              boxShadow: const [
                BoxShadow(
                  color: Color(0x33062B46),
                  blurRadius: 12,
                  offset: Offset(0, 5),
                ),
              ],
            ),
            child: const Icon(
              Icons.navigation_rounded,
              size: 14,
              color: AppColors.turquoise,
            ),
          ),
        ],
      );
}

class _MapBackground extends StatefulWidget {
  const _MapBackground();

  @override
  State<_MapBackground> createState() => _MapBackgroundState();
}

class _MapBackgroundState extends State<_MapBackground> {
  Position? position;
  final MapController controller = MapController();
  bool ready = false;

  @override
  void initState() {
    super.initState();
    _locate();
  }

  Future<void> _locate() async {
    try {
      if (!await Geolocator.isLocationServiceEnabled()) return;
      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }
      if (permission == LocationPermission.denied ||
          permission == LocationPermission.deniedForever) return;
      final value = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
        ),
      );
      if (mounted && value.accuracy <= 150) {
        setState(() => position = value);
        if (ready) controller.move(LatLng(value.latitude, value.longitude), 16);
      }
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final center = position == null
        ? const LatLng(26.8, 30.8)
        : LatLng(position!.latitude, position!.longitude);
    return FlutterMap(
      mapController: controller,
      options: MapOptions(
        onMapReady: () { ready = true; if (position != null) controller.move(LatLng(position!.latitude, position!.longitude), 16); },
        initialCenter: center,
        initialZoom: position == null ? 6 : 16,
        minZoom: 4,
        maxZoom: 19,
      ),
      children: [
        TileLayer(
          urlTemplate:
              'https://maps.geoapify.com/v1/tile/dark-matter/{z}/{x}/{y}.png?apiKey=a8769512c31849feb34e29d5083b7ce9',
          userAgentPackageName: 'com.example.yalla_go_captain',
          maxNativeZoom: 19,
        ),
        if (position != null) MarkerLayer(
          markers: [
            Marker(
              point: center,
              width: 96,
              height: 96,
              child: const _CaptainMapMarker(),
            ),
          ],
        ),
        RichAttributionWidget(
          attributions: const [
            TextSourceAttribution('OpenStreetMap contributors'),
            TextSourceAttribution('Geoapify'),
          ],
        ),
      ],
    );
  }
}
