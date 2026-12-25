import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:firebase_database/firebase_database.dart';
import '../../../../core/session/captain_session.dart';
import '../../../../core/theme/app_colors.dart';

class CaptainProfilePage extends StatelessWidget {
  const CaptainProfilePage({super.key});
  Widget section(String title, List<Widget> children) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
    Padding(padding: const EdgeInsets.symmetric(vertical: 12), child: Text(title, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w900))),
    Container(decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(20)), child: Column(children: children)),
  ]);
  Widget item(IconData icon, String label, String value) => ListTile(leading: Icon(icon,color:AppColors.turquoiseDark), title: Text(label,style: const TextStyle(fontSize:12,color:AppColors.textMuted)), subtitle: Text(value,style:const TextStyle(fontWeight:FontWeight.w800,color:AppColors.navy)));
  @override
  Widget build(BuildContext context) {
    final key = CaptainSession.phoneKey;
    return Directionality(textDirection: TextDirection.rtl, child: Scaffold(backgroundColor:AppColors.background,appBar:AppBar(title:const Text('حسابي')),body:key==null?const Center(child:Text('سجل الدخول أولاً')):StreamBuilder<DatabaseEvent>(
      stream:FirebaseDatabase.instance.ref('captains/$key').onValue,
      builder:(context,snapshot){
        if(snapshot.hasError)return const Center(child:Text('تعذر تحميل بيانات الحساب'));
        final raw=snapshot.data?.snapshot.value;
        if(raw is! Map)return const Center(child:CircularProgressIndicator());
        final d=raw;
        String val(String k)=>d[k]?.toString()??'—';
        ImageProvider? photo;
        try { if(d['profilePhotoBase64'] is String) photo=MemoryImage(base64Decode(d['profilePhotoBase64'])); } catch (_) {}
        final status= {'approved':'حساب معتمد','pending':'قيد المراجعة','rejected':'مرفوض','suspended':'موقوف'}[d['status']]??'غير محدد';
        return ListView(padding:const EdgeInsets.all(18),children:[
          Container(padding:const EdgeInsets.all(22),decoration:BoxDecoration(color:AppColors.navy,borderRadius:BorderRadius.circular(26)),child:Column(children:[
            CircleAvatar(radius:42,backgroundColor:Colors.white,backgroundImage:photo,child:photo==null?const Icon(Icons.person,size:40,color:AppColors.navy):null),
            const SizedBox(height:12),Text(val('name'),style:const TextStyle(color:Colors.white,fontSize:23,fontWeight:FontWeight.w900)),
            Text(status,style:const TextStyle(color:AppColors.turquoise,fontWeight:FontWeight.bold)),
            const SizedBox(height:18),Row(mainAxisAlignment:MainAxisAlignment.spaceEvenly,children:[
              _stat('التقييم',((d['rating'] as num?)??5).toStringAsFixed(1)),_stat('الرحلات',val('tripsCount')),
            ])
          ])),
          section('البيانات الشخصية',[item(Icons.person_outline,'الاسم الكامل',val('name')),item(Icons.phone_outlined,'رقم الهاتف',val('phone')),item(Icons.badge_outlined,'الرقم القومي',val('nationalId'))]),
          section('بيانات المركبة',[item(Icons.directions_car_outlined,'نوع المركبة',d['vehicleType']=='motorcycle'?'موتوسيكل':'سيارة'),item(Icons.car_rental,'الموديل',val('vehicleModel')),item(Icons.pin_outlined,'رقم اللوحة',val('plateNumber'))]),
          section('حالة الحساب',[item(Icons.verified_user_outlined,'المستندات',d['documentsComplete']==true?'مكتملة':'غير مكتملة'),item(Icons.check_circle_outline,'رسوم التسجيل',d['activationPaid']==true?'مدفوعة':'غير مدفوعة'),item(Icons.account_balance_wallet_outlined,'الشحن الأول',d['initialTopUpCompleted']==true?'مكتمل':'غير مكتمل'),item(Icons.power_settings_new,'استقبال الرحلات',d['rideAccessEnabled']==true?'مفعل':'غير مفعل')]),
          const SizedBox(height:12),const Text('لتعديل بيانات الهوية أو المركبة تواصل مع الدعم.',textAlign:TextAlign.center,style:TextStyle(color:AppColors.textMuted))
        ]);
      })));
  }
  Widget _stat(String label,String value)=>Column(children:[Text(value,style:const TextStyle(color:Colors.white,fontSize:24,fontWeight:FontWeight.w900)),Text(label,style:const TextStyle(color:Colors.white70))]);
}
