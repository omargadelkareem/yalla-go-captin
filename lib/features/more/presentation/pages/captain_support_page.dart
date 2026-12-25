import 'package:flutter/material.dart';
import 'package:firebase_database/firebase_database.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../../../core/theme/app_colors.dart';

class CaptainSupportPage extends StatelessWidget {
  const CaptainSupportPage({super.key});
  Future<void> contact(BuildContext context) async {
    try {
      final snap=await FirebaseDatabase.instance.ref('appSettings/supportPhone').get();
      final phone=(snap.value?.toString()??'').replaceAll(RegExp(r'[^0-9+]'),'');
      if(phone.isEmpty||!await launchUrl(Uri(scheme:'tel',path:phone)))throw StateError('unavailable');
    } catch (_) {if(context.mounted)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('رقم الدعم غير متاح حالياً')));}
  }
  @override
  Widget build(BuildContext context)=>Directionality(textDirection:TextDirection.rtl,child:Scaffold(backgroundColor:AppColors.background,appBar:AppBar(title:const Text('المساعدة والدعم')),body:ListView(padding:const EdgeInsets.all(18),children:[
    Container(padding:const EdgeInsets.all(24),decoration:BoxDecoration(color:AppColors.navy,borderRadius:BorderRadius.circular(24)),child:Column(children:[
      const Icon(Icons.support_agent,size:48,color:AppColors.turquoise),const SizedBox(height:10),const Text('إزاي نقدر نساعدك؟',style:TextStyle(color:Colors.white,fontSize:22,fontWeight:FontWeight.w900)),const SizedBox(height:8),const Text('فريق يلا جو لمساعدتك في مشاكل الحساب والرحلات والمحفظة',textAlign:TextAlign.center,style:TextStyle(color:Colors.white70)),const SizedBox(height:18),FilledButton.icon(onPressed:()=>contact(context),icon:const Icon(Icons.call),label:const Text('اتصل بالدعم'))
    ])),const SizedBox(height:20),const Text('الأسئلة الشائعة',style:TextStyle(fontSize:18,fontWeight:FontWeight.w900)),
    faq('ليه مش بتوصلني رحلات؟','تأكد من تفعيل الحساب واستقبال الرحلات وتشغيل الموقع والإشعارات والاتصال بالإنترنت.'),
    faq('إزاي أشحن المحفظة؟','افتح المحفظة واختر شحن المحفظة واتبع تعليمات التحويل وانتظر مراجعة الإدارة.'),
    faq('إمتى بتتخصم رسوم الرحلة؟','عند إتمام الرحلة، وتظهر الرسوم في حركة المحفظة.'),
    faq('إزاي أعدل بيانات المركبة؟','تواصل مع الدعم لتحديث بيانات المركبة والمستندات.'),
    faq('عندي مشكلة في رحلة','احتفظ برقم الرحلة وتواصل مع الدعم لمراجعتها.')
  ])));
  Widget faq(String title,String body)=>Container(margin:const EdgeInsets.only(top:10),decoration:BoxDecoration(color:Colors.white,borderRadius:BorderRadius.circular(16)),child:ExpansionTile(title:Text(title,style:const TextStyle(fontWeight:FontWeight.w800)),children:[Padding(padding:const EdgeInsets.all(16),child:Text(body))]));
}
