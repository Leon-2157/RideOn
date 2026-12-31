import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:page_toko/screens/home/store_vouchers.dart';
import 'package:page_toko/widgets/voucher_banner.dart';

void main(){
 testWidgets('beranda membuka formulir dan pratinjau otomatis hingga ringkasan',(tester)async{
 await tester.pumpWidget(const MaterialApp(home:Scaffold(body:SingleChildScrollView(child:StoreVoucherCard()))));
 await tester.tap(find.text('Buat Voucher'));
 await tester.pumpAndSettle();
 expect(find.byType(VoucherBanner),findsOneWidget);
 final fields=find.byType(TextFormField);
 for(final pair in ['Makan Siang','20','20000','50000','500000'].asMap().entries){
 final field=fields.at(pair.key);
 await tester.ensureVisible(field);
 await tester.enterText(field,pair.value);
 await tester.pump();
 }
 FocusManager.instance.primaryFocus?.unfocus();
 await tester.pumpAndSettle();
 final next=find.text('Cek Ringkasan');
 await tester.ensureVisible(next);
 await tester.tap(next);
 await tester.pumpAndSettle();
 expect(find.text('Terbitkan Voucher'),findsOneWidget);
 expect(find.byType(VoucherBanner),findsOneWidget);
 expect(find.textContaining('20%'),findsOneWidget);
 expect(find.textContaining('50.000'),findsOneWidget);
 });
 testWidgets('geser manual dan buka voucher kedua',(tester)async{
 final entries=[for(var i=0;i<2;i++){'id':'$i','title':'Promo $i','percentage':true,'amount':10,'cap':20000,'minimum':50000}];
 String? seen;
 await tester.pumpWidget(MaterialApp(home:Scaffold(body:Center(child:SizedBox(width:300,child:VoucherSlides(entries,resolve:(s)=>s,onTap:(v)=>seen=v['id']))))));
 await tester.fling(find.byType(PageView),const Offset(-250,0),600);
 await tester.pumpAndSettle();
 await tester.tap(find.text('Promo 1'));
 expect(seen,'1');
 });
}
