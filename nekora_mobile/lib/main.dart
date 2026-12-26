// SPDX-License-Identifier: AGPL-3.0-or-later
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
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
      await CookieManager.instance().deleteCookie(url:WebUri(previous.origin.toString()),name:'nekora_session');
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
  @override void initState(){super.initState();WidgetsBinding.instance.addObserver(this);refresh(full:true);timer=Timer.periodic(const Duration(seconds:3),(_){if(active)refresh();});}
  @override void dispose(){timer?.cancel();WidgetsBinding.instance.removeObserver(this);super.dispose();}
  @override void didChangeAppLifecycleState(AppLifecycleState state){active=state==AppLifecycleState.resumed;if(active)refresh(full:true);}
  Future<void> refresh({bool full=false}) async {
    if(busy)return;busy=true;
    try{
      if(full||users.isEmpty){final state=await widget.api.state();if(!mounted)return;setState((){rooms=rows(state['rooms']);users=rows(state['users']);bots=rows(state['bots']);catalog=rows(state['botCatalog']);loading=false;error='';});}
      else {final results=await widget.api.inbox();if(!mounted)return;setState((){rooms=results;loading=false;error='';});}
    }catch(e){if(mounted)setState((){loading=false;error=displayError(e);});}
    finally{busy=false;}
  }
  String roomTitle(Json r){
    if(r['type']=='dm'){final other=(r['members'] is List?r['members'] as List:[]).where((id)=>id!=widget.me['id']).firstOrNull;return str([...users,...bots].where((x)=>x['id']==other).firstOrNull?['name']).isEmpty?'Chat privado':str([...users,...bots].where((x)=>x['id']==other).firstOrNull?['name']);}
    return str(r['name']).isEmpty?'Nekora':str(r['name']);
  }
  void web(String route)=>Navigator.of(context).push(MaterialPageRoute(builder:(_)=>NekoraWeb(api:widget.api,route:route)));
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
        PopupMenuButton<String>(onSelected:(v){if(v=='logout')widget.logout();else if(v=='license')showLicensePage(context:context,applicationName:'Nekora Social');else web(v);},itemBuilder:(_)=>const[
          PopupMenuItem(value:'/friends',child:Text('Amigos')),PopupMenuItem(value:'/profile',child:Text('Mi perfil')),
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
      floatingActionButton:FloatingActionButton(onPressed:()=>web(tab==1?'/servers':'/friends'),tooltip:tab==1?'Crear o unirse a grupo':'Nuevo chat',child:const Icon(Icons.add_comment_outlined)),
      bottomNavigationBar:NavigationBar(selectedIndex:tab,onDestinationSelected:(i){if(i<2){setState(()=>tab=i);}else if(i==2){web('/home');}else{web('/profile');}},destinations:[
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
  String? version,firstUnread;String error='';Json? reply,attachment;double? uploadProgress;
  String get rid=>str(widget.room['id']);
  @override void initState(){super.initState();WidgetsBinding.instance.addObserver(this);load();timer=Timer.periodic(const Duration(seconds:2),(_){if(active)load();});}
  @override void dispose(){timer?.cancel();WidgetsBinding.instance.removeObserver(this);input.dispose();scroll.dispose();focus.dispose();super.dispose();}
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
    if(sending||uploadProgress!=null||(text.isEmpty&&media==null))return;
    setState(()=>sending=true);
    pendingId??=messageId();
    try{
      await widget.api.send(rid,text,pendingId!,media:media,replyTo:reply==null?null:str(reply!['id']));
      if(!mounted)return;setState((){input.clear();attachment=null;reply=null;pendingId=null;version=null;error='';});
      await load();bottom();
    }catch(e){if(mounted)setState(()=>error=displayError(e));}
    finally{if(mounted)setState(()=>sending=false);}
  }
  Future<void> attach()async{
    if(sending||uploadProgress!=null)return;
    try{
      final result=await FilePicker.platform.pickFiles();
      final f=result?.files.single;if(f?.path==null)return;
      if(!mounted)return;setState(()=>uploadProgress=0);
      final media=await widget.api.upload(File(f!.path!),f.name,(n){if(mounted)setState(()=>uploadProgress=n);});
      if(mounted)setState(()=>attachment=media);
    }catch(e){if(mounted)setState(()=>error=displayError(e));}
    finally{if(mounted)setState(()=>uploadProgress=null);}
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
    final isImage=media['kind']=='image'&&uri!=null;
    return Align(alignment:mine?Alignment.centerRight:Alignment.centerLeft,child:GestureDetector(onLongPress:()=>setState(()=>reply=m),child:Container(
      constraints:BoxConstraints(maxWidth:MediaQuery.sizeOf(context).width*.80),
      margin:const EdgeInsets.symmetric(vertical:4,horizontal:12),padding:const EdgeInsets.all(11),
      decoration:BoxDecoration(color:mine?Theme.of(context).colorScheme.primaryContainer:Theme.of(context).colorScheme.surfaceContainerHighest,borderRadius:BorderRadius.circular(17)),
      child:Column(crossAxisAlignment:CrossAxisAlignment.start,mainAxisSize:MainAxisSize.min,children:[
        if(!mine)Text(name+(m['bot']==true?' · BOT':''),style:TextStyle(color:Theme.of(context).colorScheme.primary,fontWeight:FontWeight.w700,fontSize:12)),
        if(m['deleted']==true)const Text('Mensaje eliminado') else ...[
          if(m['replyTo']!=null)const Text('↪ Respuesta',style:TextStyle(fontSize:12)),
          if(text.isNotEmpty)SelectableText(text),
          if(isImage)Padding(padding:const EdgeInsets.only(top:6),child:ClipRRect(borderRadius:BorderRadius.circular(12),child:Image.network(uri.toString(),headers:widget.api.headers,width:220,fit:BoxFit.contain,errorBuilder:(_,__,___)=>const Text('Imagen no disponible')))),
          if(reaction.isNotEmpty&&RegExp(r'^[a-z][a-z0-9-]{1,25}$').hasMatch(reaction))Image.network(widget.api.path('/assets/nekora-reactions/$reaction.gif').toString(),width:180,errorBuilder:(_,__,___)=>const SizedBox.shrink()),
          if(media.isNotEmpty&&!isImage)TextButton.icon(onPressed:uri==null?webChat:()=>Navigator.of(context).push(MaterialPageRoute(builder:(_)=>NekoraWeb(api:widget.api,route:uri.path+(uri.hasQuery?'?${uri.query}':'')))),icon:Icon(media['kind']=='audio'?Icons.play_circle_outline:media['kind']=='video'?Icons.video_file_outlined:Icons.attach_file),label:Text(str(media['name']).isEmpty?'Abrir archivo':str(media['name']))),
          if(m['menu']==true)OutlinedButton.icon(onPressed:()=>commandMenu(str(m['sender'])),icon:const Icon(Icons.folder_outlined),label:const Text('Categorías')),
        ],
        const SizedBox(height:3),Text(TimeOfDay.fromDateTime(DateTime.fromMillisecondsSinceEpoch(number(m['time']))).format(context),style:Theme.of(context).textTheme.labelSmall),
      ]),
    )));
  }
  @override Widget build(BuildContext context)=>Scaffold(
    appBar:AppBar(title:Text(widget.title,maxLines:1,overflow:TextOverflow.ellipsis),actions:[
      IconButton(tooltip:'Comandos',onPressed:()=>commandMenu(),icon:const Icon(Icons.smart_toy_outlined)),
      PopupMenuButton<String>(onSelected:(v){if(v=='reload'){version=null;load();}else{webChat();}},itemBuilder:(_)=>const[PopupMenuItem(value:'reload',child:Text('Actualizar')),PopupMenuItem(value:'web',child:Text('Todas las opciones del chat'))]),
    ]),
    body:Column(children:[
      if(error.isNotEmpty)ListTile(title:Text(error),trailing:IconButton(onPressed:(){version=null;load();},icon:const Icon(Icons.refresh))),
      Expanded(child:loading?const Center(child:CircularProgressIndicator()):ListView.builder(controller:scroll,itemCount:messages.length,itemBuilder:(_,i)=>Column(children:[
        if(messages[i]['id']==firstUnread)const Padding(padding:EdgeInsets.all(8),child:Text('Mensajes nuevos',style:TextStyle(color:rose,fontWeight:FontWeight.bold))),
        bubble(messages[i]),
      ]))),
      if(reply!=null)ListTile(dense:true,title:Text('Respondiendo a ${person(reply!['sender'])}'),subtitle:Text(str(reply!['text']),maxLines:1,overflow:TextOverflow.ellipsis),trailing:IconButton(onPressed:()=>setState(()=>reply=null),icon:const Icon(Icons.close))),
      if(attachment!=null)ListTile(dense:true,leading:const Icon(Icons.attachment),title:Text(str(attachment!['name'])),trailing:IconButton(onPressed:()=>setState(()=>attachment=null),icon:const Icon(Icons.close))),
      if(uploadProgress!=null)LinearProgressIndicator(value:uploadProgress),
      if(widget.room['type']!='system')SafeArea(top:false,child:Padding(padding:const EdgeInsets.fromLTRB(6,5,6,5),child:Row(children:[
        IconButton(tooltip:'Emojis',onPressed:emoji,icon:const Icon(Icons.emoji_emotions_outlined)),
        IconButton(tooltip:'Adjuntar',onPressed:attach,icon:const Icon(Icons.add_circle_outline)),
        Expanded(child:TextField(controller:input,focusNode:focus,onChanged:(_){if(!sending)pendingId=null;},minLines:1,maxLines:4,maxLength:4000,decoration:InputDecoration(counterText:'',hintText:'Mensaje',filled:true,border:OutlineInputBorder(borderRadius:BorderRadius.circular(25),borderSide:BorderSide.none)))),
        IconButton(tooltip:'Stickers, notas de voz y más',onPressed:webChat,icon:const Icon(Icons.mic_none)),
        IconButton.filled(tooltip:'Enviar',onPressed:sending?null:send,icon:sending?const SizedBox(width:20,height:20,child:CircularProgressIndicator(strokeWidth:2)):const Icon(Icons.send_rounded)),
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
