import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_database/firebase_database.dart';
import '../../../auth/presentation/pages/phone_login_page.dart';
import 'package:flutter/material.dart';
import 'captain_support_page.dart';
import '../../../../core/session/captain_session.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../profile/presentation/pages/captain_profile_page.dart';
import '../../../wallet/presentation/pages/wallet_page.dart';
import '../../../history/presentation/pages/ride_history_page.dart';

class MorePage extends StatelessWidget {
  const MorePage({super.key});

  Widget tile(BuildContext context,IconData icon,String title,VoidCallback onTap)=>Container(
    margin:const EdgeInsets.only(bottom:9),
    decoration:BoxDecoration(color:Colors.white,borderRadius:BorderRadius.circular(16)),
    child:ListTile(onTap:onTap,leading:const Icon(Icons.chevron_left_rounded),trailing:Icon(icon,color:AppColors.turquoiseDark),title:Text(title,textDirection:TextDirection.rtl,textAlign:TextAlign.right,style:const TextStyle(fontWeight:FontWeight.w800))),
  );

  @override
  Widget build(BuildContext context)=>Scaffold(
    backgroundColor:AppColors.background,
    appBar:AppBar(title:const Text('المزيد'),backgroundColor:Colors.transparent),
    body:ListView(padding:const EdgeInsets.all(18),children:[
      Container(padding:const EdgeInsets.all(22),margin:const EdgeInsets.only(bottom:20),decoration:BoxDecoration(color:AppColors.navy,borderRadius:BorderRadius.circular(24)),child:Row(textDirection:TextDirection.rtl,children:[const CircleAvatar(radius:28,child:Icon(Icons.person)),const SizedBox(width:12),Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.end,children:[Text(CaptainSession.name??'كابتن يلا جو',textDirection:TextDirection.rtl,style:const TextStyle(color:Colors.white,fontSize:20,fontWeight:FontWeight.w900)),Text(CaptainSession.phone??'',style:const TextStyle(color:Colors.white70))]))])),
      tile(context,Icons.person_outline_rounded,'حسابي',()=>Navigator.push(context,MaterialPageRoute(builder:(_)=>const CaptainProfilePage()))),
      tile(context,Icons.account_balance_wallet_outlined,'المحفظة',()=>Navigator.push(context,MaterialPageRoute(builder:(_)=>const WalletPage()))),
      tile(context,Icons.history_rounded,'سجل الرحلات',()=>Navigator.push(context,MaterialPageRoute(builder:(_)=>const RideHistoryPage()))),
      tile(context,Icons.help_outline_rounded,'المساعدة والدعم',()=>Navigator.push(context,MaterialPageRoute(builder:(_)=>const CaptainSupportPage()))),
      const SizedBox(height:12),
      OutlinedButton.icon(
        onPressed:() async {
          final key = CaptainSession.phoneKey;
          if (key != null) {
            try {
              await FirebaseDatabase.instance.ref('captains/$key').update({'isOnline': false}).timeout(const Duration(seconds: 5));
            } catch (_) {}
          }
          await FirebaseAuth.instance.signOut();
          await CaptainSession.logout();
          if(context.mounted) Navigator.of(context).pushAndRemoveUntil(MaterialPageRoute(builder: (_) => const PhoneLoginPage()), (_) => false);
        },
        icon:const Icon(Icons.logout_rounded),label:const Text('تسجيل الخروج'),
        style:OutlinedButton.styleFrom(foregroundColor:Colors.red.shade700,minimumSize:const Size.fromHeight(52)),
      ),
    ]),
  );
}
