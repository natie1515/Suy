// SPDX-License-Identifier: AGPL-3.0-or-later
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'nekora_api.dart';

String errorText(Object e)=>e is NekoraError?e.message:'No se pudo completar la operación.';
void toast(BuildContext context,String text)=>ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(text)));
Future<String?> askText(BuildContext context,String title,{String value='',int max=250}) async {
  final controller=TextEditingController(text:value);
  final result=await showDialog<String>(context:context,builder:(ctx)=>AlertDialog(title:Text(title),content:TextField(controller:controller,autofocus:true,maxLength:max,maxLines:3),actions:[TextButton(onPressed:()=>Navigator.pop(ctx),child:const Text('Cancelar')),FilledButton(onPressed:()=>Navigator.pop(ctx,controller.text.trim()),child:const Text('Aceptar'))]));
  controller.dispose();return result;
}
class NekoraImage extends StatelessWidget {
 const NekoraImage({super.key,required this.api,required this.source,this.height,this.width,this.fit=BoxFit.cover});
 final NekoraApi api;final dynamic source;final double? height,width;final BoxFit fit;
 @override Widget build(BuildContext context){
  final s=str(source),uri=api.mediaUri(source);
  Widget placeholder()=>SizedBox(height:height,width:width,child:const Center(child:Icon(Icons.image_not_supported_outlined)));
  if(uri!=null)return Image.network(uri.toString(),headers:api.headers,height:height,width:width,fit:fit,errorBuilder:(_,__,___)=>placeholder());
  if(RegExp(r'^data:image/(png|jpeg|webp|gif);base64,').hasMatch(s)&&s.length<7500000){
    try{return Image.memory(Uint8List.fromList(base64Decode(s.substring(s.indexOf(',')+1))),height:height,width:width,fit:fit,errorBuilder:(_,__,___)=>placeholder());}catch(_){}
  }
  return placeholder();
 }
}
class NativeAvatar extends StatelessWidget{
 const NativeAvatar({super.key,required this.api,required this.person,this.radius=23});
 final NekoraApi api;final Json person;final double radius;
 @override Widget build(BuildContext context)=>CircleAvatar(radius:radius,child:str(person['avatar']).isNotEmpty?ClipOval(child:NekoraImage(api:api,source:person['avatar'],height:radius*2,width:radius*2)):Text(str(person['name']).isEmpty?'?':str(person['name']).characters.first.toUpperCase()));
}
Future<Json?> chooseMedia(NekoraApi api)async{
 final selected=await FilePicker.platform.pickFiles();
 final file=selected?.files.single;if(file?.path==null)return null;
 return api.upload(File(file!.path!),file.name,(_){});
}

class NativeFeed extends StatefulWidget{
 const NativeFeed({super.key,required this.api,required this.me,required this.openWeb});
 final NekoraApi api;final Json me;final void Function(String) openWeb;
 @override State<NativeFeed> createState()=>_NativeFeedState();
}
class _NativeFeedState extends State<NativeFeed>{
 List<Json> posts=[],stories=[],people=[];bool loading=true,busy=false;String error='';
 @override void initState(){super.initState();load();}
 Future<void> load()async{
  try{final data=await widget.api.state();if(mounted)setState((){posts=rows(data['posts']);stories=rows(data['stories']);people=rows(data['users']);loading=false;error='';});}
  catch(e){if(mounted)setState((){loading=false;error=errorText(e);});}
 }
 Json person(dynamic uid)=>people.where((p)=>p['id']==uid).firstOrNull??{'name':'Nekora'};
 Future<void> act(String path,Json body)async{if(busy)return;setState(()=>busy=true);try{await widget.api.request('POST',path,body:body);await load();}catch(e){if(mounted)toast(context,errorText(e));}finally{if(mounted)setState(()=>busy=false);}}
 Future<void> compose(bool story)async{
  final result=await showModalBottomSheet<Json>(context:context,isScrollControlled:true,builder:(_)=>NativeComposer(api:widget.api,story:story));
  if(result!=null&&mounted)await act(story?'/api/stories':'/api/posts',result);
 }
 Future<void> viewStory(Json s)async{
  try{await widget.api.request('POST','/api/stories/view',body:{'id':s['id']});}catch(_){}
  if(!mounted)return;
  final mine=s['author']==widget.me['id'],media=object(s['media']);
  await showDialog<void>(context:context,builder:(ctx)=>AlertDialog(title:Text(str(person(s['author'])['name'])),content:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,children:[if(media['kind']=='image')NekoraImage(api:widget.api,source:media['data'],height:320,fit:BoxFit.contain),if(media['kind']=='video'||s['sound']!=null)TextButton(onPressed:(){Navigator.pop(ctx);widget.openWeb('/home');},child:const Text('Reproducir historia en Nekora')),if(str(s['text']).isNotEmpty)Text(str(s['text']))])),actions:[if(!mine)TextButton(onPressed:()async{Navigator.pop(ctx);final reply=await askText(context,'Responder historia',max:1000);if(reply!=null&&reply.isNotEmpty)await act('/api/stories/reply',{'id':s['id'],'text':reply});},child:const Text('Responder')),if(mine)TextButton(onPressed:(){Navigator.pop(ctx);act('/api/stories/delete',{'id':s['id']});},child:const Text('Eliminar')),TextButton(onPressed:()=>Navigator.pop(ctx),child:const Text('Cerrar'))]));
  await load();
 }
 @override Widget build(BuildContext context)=>Scaffold(appBar:AppBar(title:const Text('Social'),actions:[IconButton(onPressed:()=>widget.openWeb('/clips'),icon:const Icon(Icons.movie_outlined),tooltip:'Clips'),IconButton(onPressed:load,icon:const Icon(Icons.refresh))]),floatingActionButton:FloatingActionButton(onPressed:()=>compose(false),child:const Icon(Icons.add)),body:loading?const Center(child:CircularProgressIndicator()):RefreshIndicator(onRefresh:load,child:ListView(padding:const EdgeInsets.only(bottom:90),children:[
  if(error.isNotEmpty)ListTile(title:Text(error),trailing:TextButton(onPressed:load,child:const Text('Reintentar'))),
  SizedBox(height:104,child:ListView(scrollDirection:Axis.horizontal,padding:const EdgeInsets.symmetric(horizontal:12),children:[
    InkWell(onTap:()=>compose(true),child:const SizedBox(width:76,child:Column(mainAxisAlignment:MainAxisAlignment.center,children:[CircleAvatar(radius:26,child:Icon(Icons.add)),Text('Mi historia',maxLines:1)]))),
    ...stories.map((s)=>InkWell(onTap:()=>viewStory(s),child:SizedBox(width:86,child:Column(mainAxisAlignment:MainAxisAlignment.center,children:[Container(padding:const EdgeInsets.all(3),decoration:BoxDecoration(shape:BoxShape.circle,border:Border.all(color:s['seen']==true?Colors.grey:Theme.of(context).colorScheme.primary,width:2)),child:NativeAvatar(api:widget.api,person:person(s['author']))),Text(str(person(s['author'])['name']),maxLines:1,overflow:TextOverflow.ellipsis)]))))
  ])),
  if(posts.isEmpty)const Center(child:Padding(padding:EdgeInsets.all(40),child:Text('Todavía no hay publicaciones.'))),
  ...posts.map((p){final author=person(p['author']),likes=p['likes'] is List?p['likes'] as List:[],comments=rows(p['comments']),media=object(p['media']),own=p['author']==widget.me['id'];return Card(margin:const EdgeInsets.symmetric(horizontal:12,vertical:6),child:Padding(padding:const EdgeInsets.all(14),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
    ListTile(contentPadding:EdgeInsets.zero,leading:NativeAvatar(api:widget.api,person:author),title:Text(str(author['name'])),subtitle:Text('@${str(author['handle'])}'),trailing:own?PopupMenuButton<String>(onSelected:(v)async{if(v=='delete'){await act('/api/post/delete',{'id':p['id']});}else{final t=await askText(context,'Editar publicación',value:str(p['text']),max:2500);if(t!=null)await act('/api/post/edit',{'id':p['id'],'text':t});}},itemBuilder:(_)=>const[PopupMenuItem(value:'edit',child:Text('Editar')),PopupMenuItem(value:'delete',child:Text('Eliminar'))]):null),
    if(str(p['text']).isNotEmpty)Text(str(p['text'])),
    if(media['kind']=='image')ClipRRect(borderRadius:BorderRadius.circular(12),child:NekoraImage(api:widget.api,source:media['data'],height:220,width:double.infinity,fit:BoxFit.contain)),
    if(media.isNotEmpty&&media['kind']!='image')TextButton.icon(onPressed:()=>widget.openWeb('/home'),icon:const Icon(Icons.play_circle_outline),label:Text(str(media['name']).isEmpty?'Abrir archivo':str(media['name']))),
    Row(children:[TextButton.icon(onPressed:busy?null:()=>act('/api/like',{'id':p['id']}),icon:Icon(likes.contains(widget.me['id'])?Icons.favorite:Icons.favorite_border),label:Text('${likes.length}')),TextButton.icon(onPressed:()async{final t=await askText(context,'Comentar',max:500);if(t!=null&&t.isNotEmpty)await act('/api/comment',{'id':p['id'],'text':t});},icon:const Icon(Icons.chat_bubble_outline),label:Text('${comments.length}'))]),
    ...comments.take(5).map((c)=>Padding(padding:const EdgeInsets.symmetric(vertical:3),child:Text('${str(person(c['author'])['name'])}: ${str(c['text'])}'))),
  ])));})
 ])));
}

class NativeComposer extends StatefulWidget{
 const NativeComposer({super.key,required this.api,required this.story});final NekoraApi api;final bool story;
 @override State<NativeComposer> createState()=>_NativeComposerState();
}
class _NativeComposerState extends State<NativeComposer>{
 final input=TextEditingController();Json? attachment;bool busy=false,friends=false;
 @override void dispose(){input.dispose();super.dispose();}
 Future<void> attach()async{setState(()=>busy=true);try{final result=await chooseMedia(widget.api);if(result!=null&&widget.story&&!['image','video'].contains(result['kind']))throw const NekoraError('Selecciona una imagen o vídeo.');if(mounted&&result!=null)setState(()=>attachment=result);}catch(e){if(mounted)toast(context,errorText(e));}finally{if(mounted)setState(()=>busy=false);}}
 @override Widget build(BuildContext context)=>Padding(padding:EdgeInsets.fromLTRB(18,20,18,MediaQuery.viewInsetsOf(context).bottom+20),child:Column(mainAxisSize:MainAxisSize.min,children:[Text(widget.story?'Nueva historia':'Nueva publicación',style:Theme.of(context).textTheme.titleLarge),TextField(controller:input,maxLength:widget.story?200:2500,maxLines:4,decoration:const InputDecoration(hintText:'¿Qué quieres compartir?')),if(attachment!=null)ListTile(title:Text(str(attachment!['name'])),trailing:IconButton(onPressed:()=>setState(()=>attachment=null),icon:const Icon(Icons.close))),if(!widget.story)SwitchListTile(title:const Text('Solo amigos'),value:friends,onChanged:(v)=>setState(()=>friends=v)),Row(children:[TextButton.icon(onPressed:busy?null:attach,icon:const Icon(Icons.attach_file),label:Text(busy?'Subiendo…':'Adjuntar')),const Spacer(),FilledButton(onPressed:busy?null:(){if(input.text.trim().isNotEmpty||attachment!=null)Navigator.pop(context,{'text':input.text.trim(),if(attachment!=null)'media':attachment,if(!widget.story)'visibility':friends?'friends':'public'});},child:const Text('Publicar'))])]));
}

class NativeFriends extends StatefulWidget{
 const NativeFriends({super.key,required this.api,required this.openChat});final NekoraApi api;final Future<void> Function(Json) openChat;
 @override State<NativeFriends> createState()=>_NativeFriendsState();
}
class _NativeFriendsState extends State<NativeFriends>{
 List<Json> people=[];Set<String> following={};String query='',uid='';bool loading=true;
 @override void initState(){super.initState();load();}
 Future<void> load()async{try{final data=await widget.api.state(),me=object(data['me']);if(mounted)setState((){uid=str(me['id']);people=rows(data['users']);following=(me['following'] is List?(me['following'] as List).whereType<String>():<String>[]).toSet();loading=false;});}catch(e){if(mounted){setState(()=>loading=false);toast(context,errorText(e));}}}
 @override Widget build(BuildContext context)=>Scaffold(appBar:AppBar(title:const Text('Amigos y usuarios')),body:Column(children:[Padding(padding:const EdgeInsets.all(12),child:SearchBar(hintText:'Buscar usuarios',leading:const Icon(Icons.search),onChanged:(v)=>setState(()=>query=v.toLowerCase()))),Expanded(child:loading?const Center(child:CircularProgressIndicator()):ListView(children:people.where((p)=>p['id']!=uid&&('${p['name']} ${p['handle']}').toLowerCase().contains(query)).map((p)=>ListTile(leading:NativeAvatar(api:widget.api,person:p),title:Text(str(p['name'])),subtitle:Text('@${str(p['handle'])}'),trailing:Wrap(children:[IconButton(tooltip:following.contains(p['id'])?'Dejar de seguir':'Seguir',onPressed:()async{try{await widget.api.request('POST','/api/follow',body:{'id':p['id']});await load();}catch(e){if(mounted)toast(context,errorText(e));}},icon:Icon(following.contains(p['id'])?Icons.person_remove_outlined:Icons.person_add_alt_1_outlined)),IconButton(tooltip:'Mensaje',onPressed:()async{try{final res=await widget.api.request('POST','/api/rooms',body:{'type':'dm','other':p['id']});await widget.openChat(object(res['room']));}catch(e){if(mounted)toast(context,errorText(e));}},icon:const Icon(Icons.chat_bubble_outline))]))).toList()))]));
}

class NativeProfile extends StatefulWidget{
 const NativeProfile({super.key,required this.api,required this.logout,required this.openWeb});final NekoraApi api;final Future<void> Function() logout;final void Function(String) openWeb;
 @override State<NativeProfile> createState()=>_NativeProfileState();
}
class _NativeProfileState extends State<NativeProfile>{
 Json me={};bool loading=true;@override void initState(){super.initState();load();}
 Future<void> load()async{try{final res=await widget.api.me();if(mounted)setState((){me=object(res['me']);loading=false;});}catch(e){if(mounted){setState(()=>loading=false);toast(context,errorText(e));}}}
 Future<void> edit()async{
  final result=await showDialog<Json>(context:context,builder:(_)=>ProfileEditor(api:widget.api,me:me));
  if(result==null||!mounted)return;
  try{await widget.api.request('PATCH','/api/profile',body:result);await load();}catch(e){if(mounted)toast(context,errorText(e));}
 }
 Future<void> decorations()async{
  try{final res=await widget.api.request('GET','/api/deco/owned'),catalog=object(res['catalog']);if(!mounted)return;final choices=await showDialog<Json>(context:context,builder:(_)=>DecorationEditor(catalog:catalog,me:me));if(choices!=null){await widget.api.request('POST','/api/profile/decorations',body:choices);await load();}}catch(e){if(mounted)toast(context,errorText(e));}
 }
 @override Widget build(BuildContext context)=>Scaffold(appBar:AppBar(title:const Text('Mi perfil')),body:loading?const Center(child:CircularProgressIndicator()):ListView(padding:const EdgeInsets.all(18),children:[
  Center(child:NativeAvatar(api:widget.api,person:me,radius:45)),const SizedBox(height:10),Text(str(me['name']),textAlign:TextAlign.center,style:Theme.of(context).textTheme.headlineSmall),Text('@${str(me['handle'])}',textAlign:TextAlign.center),if(str(me['bio']).isNotEmpty)Text(str(me['bio']),textAlign:TextAlign.center),const SizedBox(height:15),
  ListTile(leading:const Icon(Icons.edit_outlined),title:const Text('Editar perfil'),onTap:edit),
  ListTile(leading:const Icon(Icons.auto_awesome),title:const Text('Decoraciones y marcos'),onTap:decorations),
  ListTile(leading:const Icon(Icons.palette_outlined),title:const Text('Nombre, temas y estado'),onTap:()=>widget.openWeb('/profile')),
  ListTile(leading:const Icon(Icons.smart_toy_outlined),title:const Text('Estudio de bots'),onTap:()=>Navigator.of(context).push(MaterialPageRoute(builder:(_)=>NativeBots(api:widget.api)))),
  if(me['role']=='owner')ListTile(leading:const Icon(Icons.admin_panel_settings_outlined),title:const Text('Administración'),onTap:()=>widget.openWeb('/profile')),
  ListTile(leading:const Icon(Icons.info_outline),title:const Text('Licencias'),onTap:()=>showLicensePage(context:context,applicationName:'Nekora Social')),
  ListTile(leading:const Icon(Icons.logout),title:const Text('Cerrar sesión'),onTap:()async{Navigator.of(context).pop();await widget.logout();})
 ]));
}
class ProfileEditor extends StatefulWidget{
 const ProfileEditor({super.key,required this.api,required this.me});final NekoraApi api;final Json me;@override State<ProfileEditor> createState()=>_ProfileEditorState();
}
class _ProfileEditorState extends State<ProfileEditor>{
 late final Map<String,TextEditingController> fields;late String avatar,cover;late bool announcements;
 @override void initState(){super.initState();fields={for(final k in ['name','handle','bio','pronouns','website'])k:TextEditingController(text:str(widget.me[k]))};avatar=str(widget.me['avatar']);cover=str(widget.me['cover']);announcements=widget.me['announcements']==true;}
 @override void dispose(){for(final c in fields.values)c.dispose();super.dispose();}
 Future<void> image(bool isCover)async{try{final m=await chooseMedia(widget.api);if(m!=null&&m['kind']=='image'&&mounted)setState((){if(isCover)cover=str(m['data']);else avatar=str(m['data']);});else if(m!=null&&mounted)toast(context,'Selecciona una imagen.');}catch(e){if(mounted)toast(context,errorText(e));}}
 @override Widget build(BuildContext context)=>AlertDialog(title:const Text('Editar perfil'),content:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,children:[
  ...fields.entries.map((e)=>TextField(controller:e.value,decoration:InputDecoration(labelText:const {'name':'Nombre','handle':'Usuario','bio':'Biografía','pronouns':'Pronombres','website':'Sitio web'}[e.key]))),
  TextButton.icon(onPressed:()=>image(false),icon:const Icon(Icons.image),label:const Text('Cambiar avatar')),TextButton.icon(onPressed:()=>image(true),icon:const Icon(Icons.image_outlined),label:const Text('Cambiar portada')),SwitchListTile(value:announcements,title:const Text('Recibir anuncios'),onChanged:(v)=>setState(()=>announcements=v))
 ])),actions:[TextButton(onPressed:()=>Navigator.pop(context),child:const Text('Cancelar')),FilledButton(onPressed:()=>Navigator.pop(context,{for(final entry in fields.entries)entry.key:entry.value.text,'avatar':avatar,'cover':cover,'announcements':announcements}),child:const Text('Guardar'))]);
}
class DecorationEditor extends StatefulWidget{
 const DecorationEditor({super.key,required this.catalog,required this.me});final Json catalog,me;@override State<DecorationEditor> createState()=>_DecorationEditorState();
}
class _DecorationEditorState extends State<DecorationEditor>{
 late Map<String,String> values;@override void initState(){super.initState();values={for(final k in ['deco','frame','plate'])k:str(widget.me[k])};}
 @override Widget build(BuildContext context)=>AlertDialog(title:const Text('Decoraciones'),content:Column(mainAxisSize:MainAxisSize.min,children:['deco','frame','plate'].map((k){
 final options=rows(widget.catalog[k=='deco'?'avatar':k]);final ids=options.map((x)=>str(x['id'])).toSet();return DropdownButtonFormField<String>(value:ids.contains(values[k])?values[k]:'',decoration:InputDecoration(labelText:const {'deco':'Avatar','frame':'Marco','plate':'Placa'}[k]),items:[const DropdownMenuItem(value:'',child:Text('Ninguno')),...options.map((x)=>DropdownMenuItem(value:str(x['id']),child:Text(str(x['name']).isEmpty?str(x['id']):str(x['name']))))],onChanged:(v)=>setState(()=>values[k]=v??''));}).toList()),actions:[TextButton(onPressed:()=>Navigator.pop(context),child:const Text('Cancelar')),FilledButton(onPressed:()=>Navigator.pop(context,Map<String,dynamic>.from(values)),child:const Text('Aplicar'))]);
}

class NativeBots extends StatefulWidget{
 const NativeBots({super.key,required this.api,this.initialRoom});final NekoraApi api;final String? initialRoom;
 @override State<NativeBots> createState()=>_NativeBotsState();
}
class _NativeBotsState extends State<NativeBots>{
 List<Json> bots=[],rooms=[],catalog=[];String uid='';bool loading=true,busy=false;
 @override void initState(){super.initState();load();}
 Future<void> load()async{try{final data=await widget.api.state();if(mounted)setState((){uid=str(object(data['me'])['id']);bots=rows(data['bots']).where((b)=>b['owner']==uid||b['id']=='nekora-bot-oficial').toList();rooms=rows(data['rooms']).where((r)=>r['type']=='group'&&r['admins'] is List&&(r['admins'] as List).contains(uid)).toList();catalog=rows(data['botCatalog']);loading=false;});}catch(e){if(mounted){setState(()=>loading=false);toast(context,errorText(e));}}}
 Future<void> tokenDialog(String token)async{if(!mounted||token.isEmpty)return;await showDialog<void>(context:context,builder:(ctx)=>AlertDialog(title:const Text('Token privado del bot'),content:Column(mainAxisSize:MainAxisSize.min,children:[const Text('Guárdalo en un lugar seguro. No lo compartas ni lo publiques.'),const SizedBox(height:12),SelectableText(token)]),actions:[TextButton(onPressed:()=>Navigator.pop(ctx),child:const Text('Cerrar'))]));}
 Future<void> create()async{
  final data=await showDialog<Json>(context:context,builder:(_)=>BotEditor(catalog:catalog));
  if(data==null||!mounted)return;setState(()=>busy=true);
  try{final result=await widget.api.request('POST','/api/bots',body:data);await tokenDialog(str(result['token']));await load();}catch(e){if(mounted)toast(context,errorText(e));}finally{if(mounted)setState(()=>busy=false);}
 }
 Future<void> config(Json bot)async{
  final data=await showDialog<Json>(context:context,builder:(_)=>BotEditor(catalog:catalog,bot:bot));
  if(data==null||!mounted)return;setState(()=>busy=true);
  try{await widget.api.request('POST','/api/bots/config',body:{'id':bot['id'],...data});await load();}catch(e){if(mounted)toast(context,errorText(e));}finally{if(mounted)setState(()=>busy=false);}
 }
 Future<void> install(Json bot)async{
  if(rooms.isEmpty){toast(context,'Necesitas administrar un grupo.');return;}
  final choice=await showDialog<Json>(context:context,builder:(ctx)=>AlertDialog(title:Text('Grupos · ${str(bot['name'])}'),content:SizedBox(width:350,child:ListView(shrinkWrap:true,children:rooms.map((r){final installed=r['bots'] is List&&(r['bots'] as List).contains(bot['id']);return ListTile(title:Text(str(r['name'])),trailing:Icon(installed?Icons.remove_circle_outline:Icons.add_circle_outline),subtitle:Text(installed?'Quitar bot':'Instalar bot'),onTap:()=>Navigator.pop(ctx,{'roomId':r['id'],'remove':installed}));}).toList())),actions:[TextButton(onPressed:()=>Navigator.pop(ctx),child:const Text('Cerrar'))]));
  if(choice==null||!mounted)return;
  try{await widget.api.request('POST','/api/bots/install',body:{'id':bot['id'],...choice});await load();if(mounted)toast(context,'Grupo actualizado');}catch(e){if(mounted)toast(context,errorText(e));}
 }
 Future<void> rotate(Json bot)async{
  final confirm=await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(title:const Text('¿Renovar token?'),content:const Text('El token anterior dejará de funcionar.'),actions:[TextButton(onPressed:()=>Navigator.pop(ctx,false),child:const Text('Cancelar')),FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:const Text('Renovar'))]));
  if(confirm!=true||!mounted)return;try{final result=await widget.api.request('POST','/api/bots/config',body:{'id':bot['id'],'rotate':true});await tokenDialog(str(result['token']));}catch(e){if(mounted)toast(context,errorText(e));}
 }
 @override Widget build(BuildContext context)=>Scaffold(appBar:AppBar(title:const Text('Estudio de bots'),actions:[IconButton(onPressed:load,icon:const Icon(Icons.refresh))]),floatingActionButton:FloatingActionButton(onPressed:busy?null:create,child:const Icon(Icons.add)),body:loading?const Center(child:CircularProgressIndicator()):ListView(padding:const EdgeInsets.fromLTRB(12,12,12,88),children:bots.map((b)=>Card(child:Column(children:[ListTile(leading:NativeAvatar(api:widget.api,person:b),title:Text(str(b['name'])),subtitle:Text('Prefijo: ${str(b['prefix'])} · ${b['enabled']==true?'Activo':'Desactivado'}')),Wrap(spacing:8,children:[TextButton.icon(onPressed:()=>install(b),icon:const Icon(Icons.group_add_outlined),label:const Text('Grupos')),if(b['owner']==uid)TextButton.icon(onPressed:busy?null:()=>config(b),icon:const Icon(Icons.settings_outlined),label:const Text('Configurar')),if(b['owner']==uid)TextButton.icon(onPressed:()=>rotate(b),icon:const Icon(Icons.key_outlined),label:const Text('Token privado'))])]))).toList()));
}
class BotEditor extends StatefulWidget{
 const BotEditor({super.key,required this.catalog,this.bot});final List<Json> catalog;final Json? bot;@override State<BotEditor> createState()=>_BotEditorState();
}
class _BotEditorState extends State<BotEditor>{
 late final TextEditingController name,prefix,commands;late bool enabled,external;late Set<String> categories;
 @override void initState(){super.initState();final b=widget.bot??{};name=TextEditingController(text:str(b['name']));prefix=TextEditingController(text:str(b['prefix']).isEmpty?'.':str(b['prefix']));commands=TextEditingController(text:object(b['commands']).entries.map((e)=>'${e.key}=${e.value}').join('\n'));enabled=b['enabled']!=false;external=b['external']==true;categories=b['categories'] is List?(b['categories'] as List).whereType<String>().toSet():widget.catalog.map((c)=>str(c['id'])).toSet();}
 @override void dispose(){name.dispose();prefix.dispose();commands.dispose();super.dispose();}
 @override Widget build(BuildContext context)=>AlertDialog(title:Text(widget.bot==null?'Nuevo bot':'Configurar bot'),content:SizedBox(width:360,child:SingleChildScrollView(child:Column(children:[TextField(controller:name,maxLength:40,decoration:const InputDecoration(labelText:'Nombre')),TextField(controller:prefix,maxLength:3,decoration:const InputDecoration(labelText:'Prefijo')),SwitchListTile(value:external,title:const Text('SDK externo'),onChanged:(v)=>setState(()=>external=v)),if(widget.bot!=null)...[SwitchListTile(value:enabled,title:const Text('Activado'),onChanged:(v)=>setState(()=>enabled=v)),...widget.catalog.where((c)=>c['id']!='general'&&c['officialOnly']!=true).map((c)=>CheckboxListTile(value:categories.contains(c['id']),title:Text(str(c['name'])),onChanged:(v)=>setState((){if(v==true)categories.add(str(c['id']));else categories.remove(c['id']);}))),TextField(controller:commands,maxLines:4,decoration:const InputDecoration(labelText:'Comandos propios (nombre=respuesta)'))]]))),actions:[TextButton(onPressed:()=>Navigator.pop(context),child:const Text('Cancelar')),FilledButton(onPressed:(){if(name.text.trim().isEmpty||prefix.text.trim().isEmpty)return;final custom=<String,String>{};for(final line in commands.text.split('\n')){final i=line.indexOf('=');if(i>0)custom[line.substring(0,i).trim()]=line.substring(i+1).trim();}Navigator.pop(context,{'name':name.text.trim(),'prefix':prefix.text.trim(),'external':external,'enabled':enabled,'categories':categories.toList(),'commands':custom});},child:const Text('Guardar'))]);
}
