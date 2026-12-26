// SPDX-License-Identifier: AGPL-3.0-or-later
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:record/record.dart';
import 'package:path_provider/path_provider.dart';
import 'native_screens.dart';
import 'nekora_api.dart';

const storage = FlutterSecureStorage();
const rose = Color(0xffbd6190);
String messageId() => 'n${DateTime.now().microsecondsSinceEpoch}${Random.secure().nextInt(1<<32)}';
String displayError(Object e) => e is NekoraError ? e.message : 'No se pudo conectar con Nekora. Comprueba tu conexión.';
void main() { WidgetsFlutterBinding.ensureInitialized(); runApp(const NekoraApp()); }

class NekoraApp extends StatefulWidget {
  const NekoraApp({super.key});
  @override State<NekoraApp> createState() => _NekoraAppState();
}
class _NekoraAppState extends State<NekoraApp> {
  NekoraApi? api;
  Json? me;
  bool booting = true;
  @override void initState() { super.initState(); restore(); }
  Future<void> restore() async {
    try {
      final origin = await storage.read(key:'origin');
      final session = await storage.read(key:'session');
      if (origin != null && session != null) {
        final client = NekoraApi(serverOrigin(origin), session:session);
        try {
          final result = await client.me();
          if (mounted) setState(() { api=client; me=object(result['me']); });
          else client.close();
        } catch (_) { client.close(); }
      }
    } finally { if (mounted) setState(() => booting=false); }
  }
  Future<void> enter(NekoraApi next, Json user) async {
    await storage.write(key:'origin',value:next.origin.toString());
    await storage.write(key:'session',value:next.session);
    if (mounted) setState(() { api=next; me=user; });
  }
  Future<void> exit() async {
    final previous=api;
    if (previous!=null) {
      try { await previous.logout(); } catch (_) {}
      try { await CookieManager.instance().deleteCookie(url:WebUri(previous.origin.toString()),name:'nekora_session'); } catch (_) {}
      previous.close();
    }
    await storage.delete(key:'session');
    if (mounted) setState(() { api=null; me=null; });
  }
  @override Widget build(BuildContext context) => MaterialApp(
    title:'Nekora Social',debugShowCheckedModeBanner:false,
    theme:ThemeData(useMaterial3:true,colorScheme:ColorScheme.fromSeed(seedColor:rose),scaffoldBackgroundColor:const Color(0xfffff7fb)),
    darkTheme:ThemeData(useMaterial3:true,colorScheme:ColorScheme.fromSeed(seedColor:rose,brightness:Brightness.dark)),
    home:booting ? const Scaffold(body:Center(child:CircularProgressIndicator())) :
      api==null ? Login(onLogin:enter) : Home(api:api!,me:me!,logout:exit),
  );
}

class Login extends StatefulWidget {
  const Login({super.key,required this.onLogin});
  final Future<void> Function(NekoraApi,Json) onLogin;
  @override State<Login> createState()=>_LoginState();
}
class _LoginState extends State<Login> {
  final server=TextEditingController(text:const String.fromEnvironment('NEKORA_URL'));
  final handle=TextEditingController(),password=TextEditingController();
  bool busy=false,hide=true;
  String error='';
  @override void initState(){ super.initState(); storage.read(key:'origin').then((s){if(mounted&&server.text.isEmpty&&s!=null)server.text=s;}); }
  @override void dispose(){server.dispose();handle.dispose();password.dispose();super.dispose();}
  Future<void> login() async {
    if (busy) return;
    setState(() { busy=true;error=''; });
    NekoraApi? client;
    try {
      client=NekoraApi(serverOrigin(server.text));
      final health=await client.health();
      if(health['status']!='ok')throw const NekoraError('El servidor no está disponible.');
      final res=await client.login(handle.text.trim(),password.text);
      await widget.onLogin(client,object(res['me']));
      client=null;
    } catch(e){ if(mounted)setState(()=>error=displayError(e)); }
    finally{client?.close();if(mounted)setState(()=>busy=false);}
  }
  @override Widget build(BuildContext context)=>Scaffold(
    body:SafeArea(child:Center(child:SingleChildScrollView(padding:const EdgeInsets.all(26),child:ConstrainedBox(constraints:const BoxConstraints(maxWidth:420),child:Column(
      crossAxisAlignment:CrossAxisAlignment.stretch,children:[
        const Icon(Icons.pets_rounded,size:64,color:rose),
        const SizedBox(height:12),Text('Nekora Social',textAlign:TextAlign.center,style:Theme.of(context).textTheme.headlineMedium?.copyWith(fontWeight:FontWeight.w800)),
        const Text('Conecta con tu comunidad',textAlign:TextAlign.center),const SizedBox(height:28),
        TextField(controller:server,keyboardType:TextInputType.url,autocorrect:false,decoration:const InputDecoration(labelText:'Servidor Nekora (HTTPS)',prefixIcon:Icon(Icons.dns_outlined),border:OutlineInputBorder())),
        const SizedBox(height:12),
        TextField(controller:handle,autocorrect:false,decoration:const InputDecoration(labelText:'Usuario o correo',prefixIcon:Icon(Icons.person_outline),border:OutlineInputBorder())),
        const SizedBox(height:12),
        TextField(controller:password,obscureText:hide,onSubmitted:(_)=>login(),decoration:InputDecoration(labelText:'Contraseña',border:const OutlineInputBorder(),prefixIcon:const Icon(Icons.lock_outline),suffixIcon:IconButton(icon:Icon(hide?Icons.visibility_outlined:Icons.visibility_off_outlined),onPressed:()=>setState(()=>hide=!hide)))),
        if(error.isNotEmpty)Padding(padding:const EdgeInsets.symmetric(vertical:12),child:Text(error,style:TextStyle(color:Theme.of(context).colorScheme.error))),
        const SizedBox(height:20),
        FilledButton(onPressed:busy?null:login,child:Padding(padding:const EdgeInsets.all(12),child:Text(busy?'Conectando…':'Iniciar sesión'))),
        TextButton(onPressed:busy?null:() async {try {final uri=serverOrigin(server.text);if(mounted)Navigator.of(context).push(MaterialPageRoute(builder:(_)=>NekoraWeb(api:NekoraApi(uri),route:'/')));}catch(e){setState(()=>error=displayError(e));}},child:const Text('Crear cuenta o recuperar contraseña')),
      ]))))));
}

class Home extends StatefulWidget {
  const Home({super.key,required this.api,required this.me,required this.logout});
  final NekoraApi api;final Json me;final Future<void> Function() logout;
  @override State<Home> createState()=>_HomeState();
}
class _HomeState extends State<Home> with WidgetsBindingObserver {
  List<Json> rooms=[],users=[],bots=[],catalog=[];
  Timer? timer;bool loading=true,busy=false,active=true;
  String error='',query='';int tab=0;
  int? oldUnread;bool notificationsEnabled=false;
  static const notifyChannel=MethodChannel('app.nekora.mobile/notifications');
  @override void initState(){super.initState();WidgetsBinding.instance.addObserver(this);storage.read(key:'notifications').then((v){if(mounted)setState(()=>notificationsEnabled=v=='1');});refresh(full:true);timer=Timer.periodic(const Duration(seconds:3),(_){if(active)refresh();});}
  @override void dispose(){timer?.cancel();WidgetsBinding.instance.removeObserver(this);super.dispose();}
  @override void didChangeAppLifecycleState(AppLifecycleState state){active=state==AppLifecycleState.resumed;if(active)refresh(full:true);}
  Future<void> refresh({bool full=false}) async {
    if(busy)return;busy=true;
    try{
      if(full||users.isEmpty){final state=await widget.api.state();if(!mounted)return;await updateNotifications(rows(state['rooms']));if(!mounted)return;setState((){rooms=rows(state['rooms']);users=rows(state['users']);bots=rows(state['bots']);catalog=rows(state['botCatalog']);loading=false;error='';});}
      else {final results=await widget.api.inbox();if(!mounted)return;await updateNotifications(results);if(!mounted)return;setState((){rooms=results;loading=false;error='';});}
    }catch(e){if(mounted)setState((){loading=false;error=displayError(e);});}
    finally{busy=false;}
  }
  Future<void> updateNotifications(List<Json> next)async{
    final n=next.fold<int>(0,(sum,r)=>sum+number(r['unread'])),previous=oldUnread;
    oldUnread=n;
    if(notificationsEnabled&&previous!=null&&n>previous&&active){try{await notifyChannel.invokeMethod<bool>('show',{'count':n});}catch(_){}}
  }
  Future<void> toggleNotifications()async{
    final value=!notificationsEnabled;
    await storage.write(key:'notifications',value:value?'1':'0');
    if(mounted)setState(()=>notificationsEnabled=value);
    if(value){try{await notifyChannel.invokeMethod<bool>('permission');}catch(_){}}
    if(mounted)toast(context,value?'Avisos activados mientras la app está abierta.':'Avisos desactivados.');
  }
  String roomTitle(Json r){
    if(r['type']=='dm'){final other=(r['members'] is List?r['members'] as List:[]).where((id)=>id!=widget.me['id']).firstOrNull;return str([...users,...bots].where((x)=>x['id']==other).firstOrNull?['name']).isEmpty?'Chat privado':str([...users,...bots].where((x)=>x['id']==other).firstOrNull?['name']);}
    return str(r['name']).isEmpty?'Nekora':str(r['name']);
  }
  void web(String route)=>Navigator.of(context).push(MaterialPageRoute(builder:(_)=>NekoraWeb(api:widget.api,route:route)));
  void friends()=>Navigator.of(context).push(MaterialPageRoute(builder:(_)=>NativeFriends(api:widget.api,openChat:open)));
  void social()=>Navigator.of(context).push(MaterialPageRoute(builder:(_)=>NativeFeed(api:widget.api,me:widget.me,openWeb:web)));
  void botStudio()=>Navigator.of(context).push(MaterialPageRoute(builder:(_)=>NativeBots(api:widget.api)));
  void profile()=>Navigator.of(context).push(MaterialPageRoute(builder:(_)=>NativeProfile(api:widget.api,logout:widget.logout,openWeb:web)));
  Future<void> newGroup()async{
    final action=await showModalBottomSheet<String>(context:context,builder:(ctx)=>SafeArea(child:Column(mainAxisSize:MainAxisSize.min,children:[
      ListTile(leading:const Icon(Icons.group_add),title:const Text('Crear grupo'),onTap:()=>Navigator.pop(ctx,'create')),
      ListTile(leading:const Icon(Icons.link),title:const Text('Unirse con código'),onTap:()=>Navigator.pop(ctx,'join'))
    ])));
    if(!mounted||action==null)return;
    final value=await askText(context,action=='create'?'Nombre del grupo':'Código de invitación',max:60);
    if(value==null||value.isEmpty)return;
    try{final result=await widget.api.request('POST',action=='create'?'/api/rooms':'/api/rooms/join',body:action=='create'?{'type':'group','name':value}:{'code':value});
      await refresh(full:true);if(mounted)await open(object(result['room']));
    }catch(e){if(mounted)toast(context,displayError(e));}
  }
  Future<void> open(Json room) async {
    active=false;
    await Navigator.of(context).push(MaterialPageRoute(builder:(_)=>Chat(api:widget.api,me:widget.me,room:room,title:roomTitle(room),people:[...users,...bots],bots:bots,catalog:catalog)));
    if(mounted){active=true;refresh(full:true);}
  }
  @override Widget build(BuildContext context){
    final sorted=[...rooms]..sort((a,b)=>number(object(b['last'])['time']).compareTo(number(object(a['last'])['time'])));
    final list=sorted.where((r)=>roomTitle(r).toLowerCase().contains(query.toLowerCase())&&(tab!=1||r['type']=='group')).toList();
    final unread=rooms.fold<int>(0,(sum,r)=>sum+number(r['unread']));
    final title=tab==1?'Comunidades':'Mensajes';
    return Scaffold(
      appBar:AppBar(title:Text('Nekora · $title',style:const TextStyle(fontWeight:FontWeight.w700)),actions:[
        IconButton(tooltip:'Actualizar',icon:const Icon(Icons.refresh),onPressed:()=>refresh(full:true)),
        PopupMenuButton<String>(onSelected:(v){if(v=='logout')widget.logout();else if(v=='license')showLicensePage(context:context,applicationName:'Nekora Social');else if(v=='/friends')friends();else if(v=='/profile')profile();else if(v=='notifications')toggleNotifications();else if(v=='/bots')botStudio();else web(v);},itemBuilder:(_)=>[
          PopupMenuItem(value:'notifications',child:Text(notificationsEnabled?'Desactivar avisos':'Activar avisos')) ,
          const PopupMenuItem(value:'/friends',child:Text('Amigos')),PopupMenuItem(value:'/profile',child:Text('Mi perfil')),
          PopupMenuItem(value:'/bots',child:Text('Estudio de bots')),PopupMenuItem(value:'license',child:Text('Licencias')),
          PopupMenuItem(value:'logout',child:Text('Cerrar sesión'))])]),
      body:Column(children:[
        Padding(padding:const EdgeInsets.fromLTRB(16,8,16,4),child:SearchBar(hintText:'Buscar conversación',leading:const Icon(Icons.search),onChanged:(v)=>setState(()=>query=v))),
        if(error.isNotEmpty)ListTile(leading:const Icon(Icons.wifi_off),title:Text(error),trailing:TextButton(onPressed:()=>refresh(full:true),child:const Text('Reintentar'))),
        Expanded(child:loading?const Center(child:CircularProgressIndicator()):list.isEmpty?const Center(child:Text('No hay conversaciones.')):RefreshIndicator(onRefresh:()=>refresh(full:true),child:ListView.builder(itemCount:list.length,itemBuilder:(_,i){
          final r=list[i],last=object(r['last']),n=number(r['unread']);
          final name=roomTitle(r),preview=str(last['text']).isEmpty?(str(last['kind']).isEmpty?'Toca para abrir':'Archivo compartido'):str(last['text']);
          return ListTile(contentPadding:const EdgeInsets.symmetric(horizontal:16,vertical:3),leading:Avatar(name:name,group:r['type']=='group'),title:Text(name,maxLines:1,overflow:TextOverflow.ellipsis,style:TextStyle(fontWeight:n>0?FontWeight.w800:FontWeight.w600)),subtitle:Text(preview,maxLines:1,overflow:TextOverflow.ellipsis),trailing:n>0?Badge(label:Text(n>99?'99+':'$n')):null,onTap:()=>open(r));
        }))) ]),
      floatingActionButton:FloatingActionButton(onPressed:()=>tab==1?newGroup():friends(),tooltip:tab==1?'Crear o unirse a grupo':'Nuevo chat',child:const Icon(Icons.add_comment_outlined)),
      bottomNavigationBar:NavigationBar(selectedIndex:tab,onDestinationSelected:(i){if(i<2){setState(()=>tab=i);}else if(i==2){social();}else{profile();}},destinations:[
        NavigationDestination(icon:Badge(isLabelVisible:unread>0,label:Text(unread>99?'99+':'$unread'),child:const Icon(Icons.chat_bubble_outline)),selectedIcon:const Icon(Icons.chat_bubble),label:'Chats'),
        const NavigationDestination(icon:Icon(Icons.groups_outlined),selectedIcon:Icon(Icons.groups),label:'Grupos'),
        const NavigationDestination(icon:Icon(Icons.dynamic_feed_outlined),label:'Social'),
        const NavigationDestination(icon:Icon(Icons.person_outline),label:'Perfil'),
      ]),
    );
  }
}

class Avatar extends StatelessWidget {
  const Avatar({super.key,required this.name,this.group=false});
  final String name;final bool group;
  @override Widget build(BuildContext context)=>CircleAvatar(radius:24,backgroundColor:Theme.of(context).colorScheme.secondaryContainer,child:group?const Icon(Icons.groups_2_outlined):Text(name.isEmpty?'?':name.characters.first.toUpperCase(),style:const TextStyle(fontWeight:FontWeight.w700)));
}

class Chat extends StatefulWidget {
  const Chat({super.key,required this.api,required this.me,required this.room,required this.title,required this.people,required this.bots,required this.catalog});
  final NekoraApi api;final Json me,room;final String title;final List<Json> people,bots,catalog;
  @override State<Chat> createState()=>_ChatState();
}
class _ChatState extends State<Chat> with WidgetsBindingObserver {
  final input=TextEditingController(),scroll=ScrollController();final focus=FocusNode();
  List<Json> messages=[];Timer? timer;bool loading=true,polling=false,sending=false,active=true;
  String? version,firstUnread;String error='';Json? reply,attachment,stickerAudio,stickerMotion;double? uploadProgress;
  bool sticker=false,recording=false;String? savedStickerId;int? voiceDuration;DateTime? voiceStarted;
  final recorder=AudioRecorder();
  String get rid=>str(widget.room['id']);
  @override void initState(){super.initState();WidgetsBinding.instance.addObserver(this);load();timer=Timer.periodic(const Duration(seconds:2),(_){if(active)load();});}
  @override void dispose(){timer?.cancel();WidgetsBinding.instance.removeObserver(this);input.dispose();scroll.dispose();focus.dispose();recorder.dispose();super.dispose();}
  @override void didChangeAppLifecycleState(AppLifecycleState s){active=s==AppLifecycleState.resumed;if(active)load();}
  String person(dynamic id)=>str(widget.people.where((x)=>x['id']==id).firstOrNull?['name']).isEmpty?(id==widget.me['id']?'Tú':'Nekora'):str(widget.people.where((x)=>x['id']==id).firstOrNull?['name']);
  Future<void> load()async{
    if(polling)return;polling=true;
    try{
      final response=await widget.api.messages(rid,version:version);
      if(!mounted)return;
      if(response['unchanged']==true)return;
      final next=rows(response['messages']),wasEmpty=messages.isEmpty,nearEnd=!scroll.hasClients||scroll.position.extentAfter<120;
      final lastChanged=messages.lastOrNull?['id']!=next.lastOrNull?['id'];
      setState((){messages=next;version=str(response['version']);firstUnread??=response['firstUnread'] as String?;loading=false;error='';});
      if(wasEmpty||(lastChanged&&nearEnd))bottom();
    }catch(e){if(mounted)setState((){loading=false;error=displayError(e);});}
    finally{polling=false;}
  }
  void bottom()=>WidgetsBinding.instance.addPostFrameCallback((_){if(mounted&&scroll.hasClients)scroll.jumpTo(scroll.position.maxScrollExtent);});
  String? pendingId;
  Future<void> send()async{
    final text=input.text.trim(),media=attachment;
    if(sending||recording||uploadProgress!=null||(text.isEmpty&&media==null&&savedStickerId==null))return;
    setState(()=>sending=true);
    pendingId??=messageId();
    try{
      await widget.api.send(rid,text,pendingId!,media:media,replyTo:reply==null?null:str(reply!['id']),sticker:sticker,savedStickerId:savedStickerId,stickerAudio:stickerAudio,stickerMotion:stickerMotion,voiceDuration:voiceDuration);
      if(!mounted)return;setState((){input.clear();clearMedia();reply=null;pendingId=null;version=null;error='';});
      await load();bottom();
    }catch(e){if(mounted)setState(()=>error=displayError(e));}
    finally{if(mounted)setState(()=>sending=false);}
  }
  Future<void> attach()async{
    if(sending||recording||uploadProgress!=null)return;
    try{
      final result=await FilePicker.platform.pickFiles();
      final f=result?.files.single;if(f?.path==null)return;
      if(!mounted)return;setState(()=>uploadProgress=0);
      final media=await widget.api.upload(File(f!.path!),f.name,(n){if(mounted)setState(()=>uploadProgress=n);});
      if(mounted)setState((){clearMedia();attachment=media;});
    }catch(e){if(mounted)setState(()=>error=displayError(e));}
    finally{if(mounted)setState(()=>uploadProgress=null);}
  }
  void clearMedia(){attachment=null;sticker=false;stickerAudio=null;stickerMotion=null;savedStickerId=null;voiceDuration=null;}
  Future<void> voice()async{
    if(sending||uploadProgress!=null)return;
    try{
      if(recording){
        final path=await recorder.stop(),duration=DateTime.now().difference(voiceStarted??DateTime.now()).inSeconds.clamp(1,7200).toInt();
        if(mounted)setState((){recording=false;uploadProgress=0;});
        if(path!=null){
          try{final media=await widget.api.upload(File(path),'nota-de-voz.m4a',(n){if(mounted)setState(()=>uploadProgress=n);});if(mounted)setState((){clearMedia();attachment=media;voiceDuration=duration;});}
          finally{try{await File(path).delete();}catch(_){}}
        }
      }else{
        if(!await recorder.hasPermission())throw const NekoraError('Permite el acceso al micrófono para grabar.');
        final dir=await getTemporaryDirectory(),path='${dir.path}/${messageId()}.m4a';
        await recorder.start(const RecordConfig(encoder:AudioEncoder.aacLc),path:path);
        if(mounted)setState((){recording=true;voiceStarted=DateTime.now();});
      }
    }catch(e){if(mounted)setState((){recording=false;error=displayError(e);});}
    finally{if(mounted)setState(()=>uploadProgress=null);}
  }
  Future<void> stickerPicker()async{
    if(sending||recording||uploadProgress!=null)return;
    try{
      final result=await widget.api.request('GET','/api/stickers/saved');
      if(!mounted)return;
      final items=rows(result['items']);
      final chosen=await showModalBottomSheet<Json>(context:context,builder:(ctx)=>SafeArea(child:SizedBox(height:360,child:Column(children:[
        ListTile(title:const Text('Mis stickers'),trailing:IconButton(tooltip:'Crear sticker',onPressed:()=>Navigator.pop(ctx,{'create':true}),icon:const Icon(Icons.add))),
        Expanded(child:items.isEmpty?const Center(child:Text('Guarda stickers desde un mensaje o crea uno.')):GridView.count(crossAxisCount:4,padding:const EdgeInsets.all(8),children:items.map((i)=>InkWell(onTap:()=>Navigator.pop(ctx,i),child:NekoraImage(api:widget.api,source:object(i['media'])['data'],fit:BoxFit.contain))).toList()))
      ]))));
      if(chosen==null||!mounted)return;
      if(chosen['create']==true){
        setState(()=>uploadProgress=0);
        final media=await chooseMedia(widget.api);if(media==null)return;
        Json result=media;
        Json? sound,motion;
        if(media['kind']=='video'){final converted=await widget.api.request('POST','/api/stickers/convert',body:{'media':media,'sound':true},timeout:180);result=object(converted['media']);sound=converted['stickerAudio']==null?null:object(converted['stickerAudio']);motion=converted['stickerMotion']==null?null:object(converted['stickerMotion']);}
        else if(media['kind']!='image'){throw const NekoraError('Selecciona una imagen o vídeo.');}
        if(mounted)setState((){clearMedia();attachment=result;sticker=true;stickerAudio=sound;stickerMotion=motion;});
      }else{setState((){clearMedia();savedStickerId=str(chosen['id']);attachment={'name':'Sticker guardado'};sticker=true;});}
    }catch(e){if(mounted)setState(()=>error=displayError(e));}
    finally{if(mounted)setState(()=>uploadProgress=null);}
  }
  Future<void> messageOptions(Json m)async{
    if(m['deleted']==true||widget.room['type']=='system')return;
    final own=m['sender']==widget.me['id']&&m['bot']!=true,admin=widget.room['admins'] is List&&(widget.room['admins'] as List).contains(widget.me['id']);
    final selected=await showModalBottomSheet<String>(context:context,builder:(ctx)=>SafeArea(child:Column(mainAxisSize:MainAxisSize.min,children:[
      Wrap(children:['❤️','👍','😂','😮','😢','🔥','✨'].map((e)=>TextButton(onPressed:()=>Navigator.pop(ctx,'react:$e'),child:Text(e,style:const TextStyle(fontSize:23)))).toList()),
      ListTile(leading:const Icon(Icons.reply),title:const Text('Responder'),onTap:()=>Navigator.pop(ctx,'reply')),
      if(m['sticker']==true)ListTile(leading:const Icon(Icons.bookmark_add_outlined),title:const Text('Guardar sticker'),onTap:()=>Navigator.pop(ctx,'save')),
      if(own)ListTile(leading:const Icon(Icons.edit_outlined),title:const Text('Editar'),onTap:()=>Navigator.pop(ctx,'edit')),
      if(admin)ListTile(leading:const Icon(Icons.push_pin_outlined),title:const Text('Fijar o desfijar'),onTap:()=>Navigator.pop(ctx,'pin')),
      if(own||admin)ListTile(leading:const Icon(Icons.delete_outline),title:const Text('Eliminar'),onTap:()=>Navigator.pop(ctx,'delete')),
    ])));
    if(!mounted||selected==null)return;
    if(selected=='reply'){setState(()=>reply=m);focus.requestFocus();return;}
    try{
      if(selected=='save'){await widget.api.request('POST','/api/stickers/save-message',body:{'messageId':m['id']});if(mounted)toast(context,'Sticker guardado');return;}
      final body=<String,dynamic>{'id':m['id'],'action':selected};
      if(selected.startsWith('react:')){body['action']='react';body['emoji']=selected.substring(6);}
      if(selected=='edit'){final value=await askText(context,'Editar mensaje',value:str(m['text']),max:4000);if(value==null||value.isEmpty)return;body['text']=value;}
      if(selected=='delete'){if(!mounted)return;final confirm=await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(title:const Text('¿Eliminar mensaje?'),actions:[TextButton(onPressed:()=>Navigator.pop(ctx,false),child:const Text('Cancelar')),FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:const Text('Eliminar'))]));if(confirm!=true)return;}
      await widget.api.request('POST','/api/messages/action',body:body);version=null;await load();
    }catch(e){if(mounted)setState(()=>error=displayError(e));}
  }
  Future<void> groupInfo()async{
    final room=widget.room,admin=room['admins'] is List&&(room['admins'] as List).contains(widget.me['id']);
    final members=room['members'] is List?room['members'] as List:[];
    final action=await showModalBottomSheet<String>(context:context,builder:(ctx)=>SafeArea(child:SizedBox(height:420,child:ListView(children:[
      ListTile(title:Text(widget.title),subtitle:Text('${members.length} miembros')),
      if(admin)ListTile(leading:const Icon(Icons.link),title:const Text('Código de invitación'),onTap:()=>Navigator.pop(ctx,'invite')),
      if(admin)ListTile(leading:const Icon(Icons.settings_outlined),title:const Text('Editar grupo'),onTap:()=>Navigator.pop(ctx,'edit')),
      if(admin)ListTile(leading:const Icon(Icons.smart_toy_outlined),title:const Text('Instalar o administrar bots'),onTap:()=>Navigator.pop(ctx,'bots')),
      ...members.map((uid)=>ListTile(leading:Avatar(name:person(uid)),title:Text(person(uid)),subtitle:Text(admin&&((room['admins'] as List).contains(uid))?'Administrador':''))),
    ]))));
    if(action==null||!mounted)return;
    try{
      if(action=='invite'){final res=await widget.api.request('POST','/api/rooms/invite',body:{'roomId':rid});if(mounted)await showDialog<void>(context:context,builder:(ctx)=>AlertDialog(title:const Text('Código de invitación'),content:SelectableText(str(res['code'])),actions:[TextButton(onPressed:()=>Navigator.pop(ctx),child:const Text('Cerrar'))]));}
      else if(action=='edit'){final title=await askText(context,'Nombre del grupo',value:widget.title,max:60);if(title!=null&&title.isNotEmpty)await widget.api.request('POST','/api/rooms/settings',body:{'roomId':rid,'name':title,'description':str(room['description'])});}
      else if(action=='bots'&&mounted)Navigator.of(context).push(MaterialPageRoute(builder:(_)=>NativeBots(api:widget.api,initialRoom:rid)));
    }catch(e){if(mounted)setState(()=>error=displayError(e));}
  }
  Future<void> emoji()async{
    final selected=await showModalBottomSheet<String>(context:context,builder:(ctx)=>SafeArea(child:Padding(padding:const EdgeInsets.all(18),child:Wrap(spacing:8,runSpacing:6,children:['🌸','🐱','💗','✨','😂','🥹','😍','❤️','👍','😭','🔥','🎀','🫶','💜','😎','🤗','😅','🌙','⭐','🎉'].map((e)=>TextButton(onPressed:()=>Navigator.pop(ctx,e),child:Text(e,style:const TextStyle(fontSize:26)))).toList()))));
    if(selected!=null){input.text+=selected;focus.requestFocus();}
  }
  Future<void> commandMenu([String? botId])async{
    final installed=widget.room['bots'] is List?widget.room['bots'] as List:[];
    final available=widget.bots.where((b)=>installed.contains(b['id'])&&(botId==null||b['id']==botId)).toList();
    final command=await showModalBottomSheet<String>(context:context,isScrollControlled:true,builder:(ctx)=>SafeArea(child:SizedBox(height:MediaQuery.sizeOf(ctx).height*.75,child:Column(children:[
      const SizedBox(height:12),Text('Categorías de comandos',style:Theme.of(ctx).textTheme.titleLarge),
      Expanded(child:ListView(children:available.map((b)=>ExpansionTile(initiallyExpanded:available.length==1,title:Text(str(b['name'])),children:widget.catalog.where((cat)=>(b['categories'] is List&&(b['categories'] as List).contains(cat['id']))||cat['id']=='general').map((cat){
        final commands=<String>{...((cat['commands'] is List)?(cat['commands'] as List).whereType<String>():<String>[]),if(b['id']=='nekora-bot-oficial')...((cat['officialCommands'] is List)?(cat['officialCommands'] as List).whereType<String>():<String>[])};
        return ExpansionTile(title:Text('${str(cat['icon'])} ${str(cat['name'])}'),children:[Padding(padding:const EdgeInsets.all(12),child:Wrap(spacing:6,runSpacing:6,children:commands.map((c)=>ActionChip(label:Text(str(b['prefix'])+c),onPressed:()=>Navigator.pop(ctx,str(b['prefix'])+c+' '))).toList()))]);
      }).toList())).toList()))]))));
    if(command!=null&&mounted){input.text=command;focus.requestFocus();}
  }
  void webChat()=>Navigator.of(context).push(MaterialPageRoute(builder:(_)=>NekoraWeb(api:widget.api,route:'/chats')));
  Widget bubble(Json m){
    final mine=m['sender']==widget.me['id'],media=object(m['media']),text=str(m['text']),name=person(m['sender']),uri=widget.api.mediaUri(media['data']),reaction=str(m['reactionAsset']);
    final isImage=media['kind']=='image'&&(uri!=null||str(media['data']).startsWith('data:image/'));
    return Align(alignment:mine?Alignment.centerRight:Alignment.centerLeft,child:GestureDetector(onLongPress:()=>messageOptions(m),child:Container(
      constraints:BoxConstraints(maxWidth:MediaQuery.sizeOf(context).width*.80),
      margin:const EdgeInsets.symmetric(vertical:4,horizontal:12),padding:const EdgeInsets.all(11),
      decoration:BoxDecoration(color:mine?Theme.of(context).colorScheme.primaryContainer:Theme.of(context).colorScheme.surfaceContainerHighest,borderRadius:BorderRadius.circular(17)),
      child:Column(crossAxisAlignment:CrossAxisAlignment.start,mainAxisSize:MainAxisSize.min,children:[
        if(!mine)Text(name+(m['bot']==true?' · BOT':''),style:TextStyle(color:Theme.of(context).colorScheme.primary,fontWeight:FontWeight.w700,fontSize:12)),
        if(m['deleted']==true)const Text('Mensaje eliminado') else ...[
          if(m['replyTo']!=null)const Text('↪ Respuesta',style:TextStyle(fontSize:12)),
          if(text.isNotEmpty)SelectableText(text),
          if(isImage)Padding(padding:const EdgeInsets.only(top:6),child:ClipRRect(borderRadius:BorderRadius.circular(12),child:NekoraImage(api:widget.api,source:media['data'],width:220,fit:BoxFit.contain))),
          if(reaction.isNotEmpty&&RegExp(r'^[a-z][a-z0-9-]{1,25}$').hasMatch(reaction))Image.network(widget.api.path('/assets/nekora-reactions/$reaction.gif').toString(),width:180,errorBuilder:(_,__,___)=>const SizedBox.shrink()),
          if(m['stickerAudio']!=null||m['stickerMotion']!=null)TextButton.icon(onPressed:(){final sound=widget.api.mediaUri(object(m['stickerMotion']??m['stickerAudio'])['data']);if(sound!=null)Navigator.of(context).push(MaterialPageRoute(builder:(_)=>NekoraWeb(api:widget.api,route:sound.path+(sound.hasQuery?'?${sound.query}':''))));else webChat();},icon:const Icon(Icons.volume_up_outlined),label:const Text('Reproducir sticker')),
          if(media.isNotEmpty&&!isImage)TextButton.icon(onPressed:uri==null?webChat:()=>Navigator.of(context).push(MaterialPageRoute(builder:(_)=>NekoraWeb(api:widget.api,route:uri.path+(uri.hasQuery?'?${uri.query}':'')))),icon:Icon(media['kind']=='audio'?Icons.play_circle_outline:media['kind']=='video'?Icons.video_file_outlined:Icons.attach_file),label:Text(str(media['name']).isEmpty?'Abrir archivo':str(media['name']))),
          if(m['pinned']==true)const Text('📌 Fijado',style:TextStyle(fontSize:11)),
          if(object(m['reactions']).isNotEmpty)Text(object(m['reactions']).values.join(' ')),
          if(m['menu']==true)OutlinedButton.icon(onPressed:()=>commandMenu(str(m['sender'])),icon:const Icon(Icons.folder_outlined),label:const Text('Categorías')),
        ],
        const SizedBox(height:3),Row(mainAxisSize:MainAxisSize.min,children:[Text(TimeOfDay.fromDateTime(DateTime.fromMillisecondsSinceEpoch(number(m['time']))).format(context),style:Theme.of(context).textTheme.labelSmall),if(m['deleted']!=true)InkWell(onTap:()=>messageOptions(m),child:const Padding(padding:EdgeInsets.only(left:12),child:Icon(Icons.more_horiz,size:18)))]),
      ]),
    )));
  }
  @override Widget build(BuildContext context)=>Scaffold(
    appBar:AppBar(title:Text(widget.title,maxLines:1,overflow:TextOverflow.ellipsis),actions:[
      IconButton(tooltip:'Comandos',onPressed:()=>commandMenu(),icon:const Icon(Icons.smart_toy_outlined)),
      if(widget.room['type']=='group')IconButton(tooltip:'Información del grupo',onPressed:groupInfo,icon:const Icon(Icons.groups_outlined)),
      PopupMenuButton<String>(onSelected:(v){if(v=='reload'){version=null;load();}else{webChat();}},itemBuilder:(_)=>const[PopupMenuItem(value:'reload',child:Text('Actualizar')),PopupMenuItem(value:'web',child:Text('Todas las opciones del chat'))]),
    ]),
    body:Column(children:[
      if(error.isNotEmpty)ListTile(title:Text(error),trailing:IconButton(onPressed:(){version=null;load();},icon:const Icon(Icons.refresh))),
      Expanded(child:loading?const Center(child:CircularProgressIndicator()):ListView.builder(controller:scroll,itemCount:messages.length,itemBuilder:(_,i)=>Column(children:[
        if(messages[i]['id']==firstUnread)const Padding(padding:EdgeInsets.all(8),child:Text('Mensajes nuevos',style:TextStyle(color:rose,fontWeight:FontWeight.bold))),
        bubble(messages[i]),
      ]))),
      if(reply!=null)ListTile(dense:true,title:Text('Respondiendo a ${person(reply!['sender'])}'),subtitle:Text(str(reply!['text']),maxLines:1,overflow:TextOverflow.ellipsis),trailing:IconButton(onPressed:()=>setState(()=>reply=null),icon:const Icon(Icons.close))),
      if(attachment!=null)ListTile(dense:true,leading:const Icon(Icons.attachment),title:Text(str(attachment!['name'])),trailing:IconButton(onPressed:()=>setState(clearMedia),icon:const Icon(Icons.close))),
      if(recording)const ListTile(dense:true,leading:Icon(Icons.fiber_manual_record,color:Colors.red),title:Text('Grabando nota de voz… pulsa el micrófono para parar.')),
      if(uploadProgress!=null)LinearProgressIndicator(value:uploadProgress),
      if(widget.room['type']!='system')SafeArea(top:false,child:Padding(padding:const EdgeInsets.fromLTRB(6,5,6,5),child:Row(children:[
        IconButton(visualDensity:VisualDensity.compact,tooltip:'Emojis',onPressed:emoji,icon:const Icon(Icons.emoji_emotions_outlined)),
        IconButton(visualDensity:VisualDensity.compact,tooltip:'Stickers',onPressed:stickerPicker,icon:const Icon(Icons.sticky_note_2_outlined)),
        IconButton(visualDensity:VisualDensity.compact,tooltip:'Adjuntar',onPressed:attach,icon:const Icon(Icons.add_circle_outline)),
        Expanded(child:TextField(controller:input,focusNode:focus,onChanged:(_){if(!sending)pendingId=null;},minLines:1,maxLines:4,maxLength:4000,decoration:InputDecoration(counterText:'',hintText:'Mensaje',filled:true,border:OutlineInputBorder(borderRadius:BorderRadius.circular(25),borderSide:BorderSide.none)))),
        IconButton(tooltip:recording?'Detener grabación':'Grabar nota de voz',onPressed:voice,icon:Icon(recording?Icons.stop_circle:Icons.mic_none,color:recording?Colors.red:null)),
        IconButton.filled(tooltip:'Enviar',onPressed:sending||recording?null:send,icon:sending?const SizedBox(width:20,height:20,child:CircularProgressIndicator(strokeWidth:2)):const Icon(Icons.send_rounded)),
      ]))),
    ]),
  );
}

// The original Nekora web handles remaining server features without a Fluxer SDK,
// external telemetry or credentials sent to an unrelated origin.
class NekoraWeb extends StatefulWidget {
  const NekoraWeb({super.key,required this.api,required this.route});
  final NekoraApi api; final String route;
  @override State<NekoraWeb> createState()=>_NekoraWebState();
}
class _NekoraWebState extends State<NekoraWeb> {
  bool ready=false;String error='';InAppWebViewController? controller;
  @override void initState(){super.initState();prepare();}
  Future<void> prepare()async{
    try{
      if(widget.api.session!=null)await CookieManager.instance().setCookie(url:WebUri(widget.api.origin.toString()),name:'nekora_session',value:widget.api.session!,isHttpOnly:true,isSecure:true,path:'/',sameSite:HTTPCookieSameSitePolicy.STRICT);
      if(mounted)setState(()=>ready=true);
    }catch(e){if(mounted)setState(()=>error='No se pudo abrir Nekora.');}
  }
  @override Widget build(BuildContext context)=>Scaffold(
    appBar:AppBar(title:const Text('Nekora Social'),actions:[IconButton(onPressed:()=>controller?.reload(),icon:const Icon(Icons.refresh),tooltip:'Recargar')]),
    body:error.isNotEmpty?Center(child:Text(error)):!ready?const Center(child:CircularProgressIndicator()):InAppWebView(
      initialUrlRequest:URLRequest(url:WebUri(widget.api.path(widget.route).toString())),
      initialSettings:InAppWebViewSettings(useShouldOverrideUrlLoading:true,javaScriptEnabled:true,mediaPlaybackRequiresUserGesture:true,allowFileAccessFromFileURLs:false,allowUniversalAccessFromFileURLs:false,mixedContentMode:MixedContentMode.MIXED_CONTENT_NEVER_ALLOW),
      onWebViewCreated:(c)=>controller=c,
      shouldOverrideUrlLoading:(c,action)async{
        final uri=Uri.tryParse(action.request.url?.toString()??'');
        return uri!=null&&uri.scheme=='https'&&uri.origin==widget.api.origin.origin?NavigationActionPolicy.ALLOW:NavigationActionPolicy.CANCEL;
      },
    ),
  );
}
