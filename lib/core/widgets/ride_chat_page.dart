import 'package:flutter/material.dart';
import 'package:firebase_database/firebase_database.dart';
import 'package:url_launcher/url_launcher.dart';

Future<void> callRideContact(BuildContext context, String phone) async {
  try {
    if (phone.trim().isEmpty || !await launchUrl(Uri(scheme: 'tel', path: phone))) {
      throw StateError('No dialer');
    }
  } catch (_) {
    if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('تعذر فتح الاتصال')));
  }
}

class RideChatPage extends StatefulWidget {
  const RideChatPage({super.key, required this.rideId, required this.role});
  final String rideId, role;
  @override
  State<RideChatPage> createState() => _RideChatPageState();
}
class _RideChatPageState extends State<RideChatPage> {
  final controller = TextEditingController();
  bool sending = false;
  DatabaseReference get ref => FirebaseDatabase.instance.ref('rideRequests/${widget.rideId}');
  Future<void> send() async {
    final message = controller.text.trim();
    if (sending || message.isEmpty || message.length > 500) return;
    setState(() => sending = true);
    try {
      final status = (await ref.child('status').get()).value;
      if (!['accepted','arrived','in_progress'].contains(status)) throw StateError('Ride closed');
      await ref.child('messages').push().set({'text':message,'role':widget.role,'createdAt':ServerValue.timestamp});
      controller.clear();
    } catch (_) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('تعذر إرسال الرسالة')));
    } finally { if (mounted) setState(() => sending = false); }
  }
  @override
  void dispose() { controller.dispose(); super.dispose(); }
  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: const Color(0xFFF4F7F9),
    appBar: AppBar(title: const Text('محادثة الرحلة')),
    body: SafeArea(child: Column(children: [
      Expanded(child: StreamBuilder<DatabaseEvent>(stream: ref.child('messages').limitToLast(100).onValue,builder:(context,snapshot){
        if(snapshot.hasError) return const Center(child:Text('تعذر تحميل المحادثة'));
        final messages = snapshot.data?.snapshot.children.toList().reversed.toList() ?? [];
        return ListView.builder(reverse:true,padding:const EdgeInsets.all(16),itemCount:messages.length,itemBuilder:(context,i){
          final m = messages[i].value;
          if(m is! Map) return const SizedBox.shrink();
          final mine = m['role']==widget.role;
          return Align(alignment:mine?Alignment.centerRight:Alignment.centerLeft,child:Container(margin:const EdgeInsets.symmetric(vertical:4),padding:const EdgeInsets.all(12),constraints:const BoxConstraints(maxWidth:280),decoration:BoxDecoration(color:mine?const Color(0xFF062B46):Colors.white,borderRadius:BorderRadius.circular(16)),child:Text(m['text']?.toString()??'',style:TextStyle(color:mine?Colors.white:Colors.black87))));
        });
      })),
      Padding(padding:const EdgeInsets.all(12),child:Row(children:[
        Expanded(child:TextField(controller:controller,maxLength:500,decoration:const InputDecoration(hintText:'اكتب رسالة',counterText:''))),
        IconButton(onPressed:sending?null:send,icon:const Icon(Icons.send_rounded)),
      ])),
    ])),
  );
}
