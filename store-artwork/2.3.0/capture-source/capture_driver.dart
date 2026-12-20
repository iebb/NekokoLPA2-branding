import 'dart:convert';
import 'dart:io';
import 'package:vm_service/vm_service_io.dart';
Future<void> main(List<String> args) async {
  final lines=File(args[0]).readAsLinesSync();
  String? uri;
  for (final line in lines) {
    try {
      final events=jsonDecode(line);
      if(events is List) for(final e in events) {
        if(e is Map && e['event']=='app.debugPort') uri=e['params']['wsUri'] as String?;
      }
    } catch(_) {}
  }
  if(uri==null) throw StateError('Capture app VM service not ready');
  final service=await vmServiceConnectUri(uri!);
  try {
    final vm=await service.getVM();
    final isolate=vm.isolates!.firstWhere((i)=>i.name=='main',orElse:()=>vm.isolates!.first);
    final output=Directory(args[1]);output.createSync(recursive:true);
    for(final scene in ['profiles','download','settings','dark']) {
      final result=await service.callServiceExtension('ext.store.capture',isolateId:isolate.id,args:{'scene':scene});
      final data=result.json!;
      File('${output.path}/$scene.png').writeAsBytesSync(base64Decode(data['png'] as String));
      if(args.length>2 && args[2].startsWith('ios:')) {
        final shot=await Process.run('/usr/bin/xcrun',['simctl','io',args[2].substring(4),'screenshot','--type=png','${output.path}/$scene.png']);
        if(shot.exitCode!=0) throw StateError('Native simulator screenshot failed');
      }
      print('CAPTURED $scene ${File('${output.path}/$scene.png').lengthSync()} bytes');
    }
  } finally {await service.dispose();}
}
