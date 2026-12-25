import 'package:firebase_database/firebase_database.dart';
import 'package:flutter/material.dart';
import '../../../../core/session/captain_session.dart';
import '../../../../core/theme/app_colors.dart';
import 'wallet_top_up_page.dart';

class WalletPage extends StatelessWidget {
  const WalletPage({super.key});

  @override
  Widget build(BuildContext context) {
    final key=CaptainSession.phoneKey;
    return Directionality(textDirection: TextDirection.rtl, child: Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(title: const Text('المحفظة'),backgroundColor:Colors.transparent),
      body: key==null ? const SizedBox() : StreamBuilder<DatabaseEvent>(
        stream: FirebaseDatabase.instance.ref('captains/$key').onValue,
        builder:(context,snapshot){
          if(snapshot.hasError) return const Center(child:Text('تعذر تحميل الرصيد'));
          if(!snapshot.hasData) return const Center(child:CircularProgressIndicator());
          final raw=snapshot.data?.snapshot.value;
          final data=raw is Map ? Map<String,dynamic>.from(raw) : <String,dynamic>{};
          final balance=(data['walletBalance'] as num?)?.toDouble()??CaptainSession.walletBalance;
          return ListView(padding:const EdgeInsets.all(18),children:[
            Container(
              padding:const EdgeInsets.all(22),
              decoration:BoxDecoration(color:AppColors.navy,borderRadius:BorderRadius.circular(24)),
              child:Column(crossAxisAlignment:CrossAxisAlignment.end,children:[
                const Text('الرصيد الحالي',textDirection:TextDirection.rtl,style:TextStyle(color:Colors.white70)),
                const SizedBox(height:6),
                Text('${balance.toStringAsFixed(2)} جنيه',textDirection:TextDirection.rtl,style:const TextStyle(color:Colors.white,fontSize:30,fontWeight:FontWeight.w900)),
                const SizedBox(height:16),
                SizedBox(width:double.infinity,child:FilledButton.icon(
                  onPressed:()=>Navigator.push(context,MaterialPageRoute(builder:(_)=>const WalletTopUpPage())),
                  icon:const Icon(Icons.add_rounded),label:const Text('شحن المحفظة'),
                )),
              ]),
            ),
            const SizedBox(height:18),
            const Text('حركة المحفظة',textDirection:TextDirection.rtl,style:TextStyle(fontSize:18,fontWeight:FontWeight.w900,color:AppColors.textDark)),
            const SizedBox(height:10),
            StreamBuilder<DatabaseEvent>(
              stream:FirebaseDatabase.instance.ref('walletTransactions/$key').onValue,
              builder:(context,txSnap){
                if(txSnap.hasError)return const Text('تعذر تحميل حركة المحفظة');
                if(!txSnap.hasData)return const Center(child:CircularProgressIndicator());
                final tx=<Map<String,dynamic>>[];
                final v=txSnap.data?.snapshot.value;
                if(v is Map){v.forEach((id,x){if(x is Map){final m=Map<String,dynamic>.from(x);m['_key']=id.toString();tx.add(m);}});}
                tx.sort((a,b)=>((b['createdAt'] as num?)??0).compareTo((a['createdAt'] as num?)??0));
                if(tx.isEmpty)return const Padding(padding:EdgeInsets.only(top:30),child:Center(child:Text('لا توجد حركات حتى الآن',style:TextStyle(color:AppColors.textMuted))));
                final credits=tx.fold<double>(0,(sum,t)=>sum+(((t['amount'] as num?)??0)>0?(t['amount'] as num).toDouble():0));
                final debits=tx.fold<double>(0,(sum,t)=>sum+(((t['amount'] as num?)??0)<0?-(t['amount'] as num).toDouble():0));
                return Column(children:[Row(children:[Expanded(child:_summary('إضافات مسجلة',credits,AppColors.turquoiseDark)),const SizedBox(width:10),Expanded(child:_summary('خصومات مسجلة',debits,Colors.red))]),const SizedBox(height:14),...tx.map((t){
                  final amount=(t['amount'] as num?)?.toDouble()??0;
                  return Container(margin:const EdgeInsets.only(bottom:9),padding:const EdgeInsets.all(15),decoration:BoxDecoration(color:Colors.white,borderRadius:BorderRadius.circular(16)),child:Row(textDirection:TextDirection.rtl,children:[
                    CircleAvatar(backgroundColor:amount<0?Colors.red.shade50:Colors.green.shade50,child:Icon(amount<0?Icons.arrow_upward:Icons.arrow_downward,color:amount<0?Colors.red:AppColors.turquoiseDark)),const SizedBox(width:10),
                    Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Text(t['label']?.toString()??'حركة محفظة',style:const TextStyle(fontWeight:FontWeight.w800)),Text(_date(t['createdAt']),style:const TextStyle(fontSize:11,color:AppColors.textMuted))])),
                    Text('${amount>0?'+':''}${amount.toStringAsFixed(2)} ج',style:TextStyle(fontWeight:FontWeight.w900,color:amount<0?Colors.red.shade700:AppColors.turquoiseDark)),
                  ]));
                }).toList()]);
              },
            ),
          ]);
        },
      ),
    ));
  }
  String _date(dynamic value){if(value is! num)return '—';final d=DateTime.fromMillisecondsSinceEpoch(value.toInt());return '${d.day}/${d.month}/${d.year}  ${d.hour.toString().padLeft(2,'0')}:${d.minute.toString().padLeft(2,'0')}';}
  Widget _summary(String label,double value,Color color)=>Container(padding:const EdgeInsets.all(14),decoration:BoxDecoration(color:Colors.white,borderRadius:BorderRadius.circular(16)),child:Column(children:[Text(label,style:const TextStyle(fontSize:12)),Text('${value.toStringAsFixed(2)} ج',style:TextStyle(color:color,fontSize:19,fontWeight:FontWeight.w900))]));
}
