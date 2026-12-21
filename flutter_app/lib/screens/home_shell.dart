import 'package:flutter/material.dart';
import '../services/api_service.dart';
import 'dashboard_screen.dart';
import 'tasks_screen.dart';
import 'habits_screen.dart';
import 'expenses_screen.dart';
import 'shopping_screen.dart';
import 'auth_screen.dart';

class HomeShell extends StatefulWidget { const HomeShell({super.key}); @override State<HomeShell> createState()=>_HomeShellState(); }
class _HomeShellState extends State<HomeShell>{int _index=0;final _pages=const [DashboardScreen(),TasksScreen(),HabitsScreen(),ExpensesScreen(),ShoppingScreen()];final _titles=['Today','Tasks','Habits','Money','Shopping'];
 @override Widget build(BuildContext context)=>Scaffold(appBar:AppBar(title:Row(children:[Icon(Icons.auto_awesome_rounded,color:Theme.of(context).colorScheme.primary),const SizedBox(width:9),Text(_titles[_index],style:const TextStyle(fontWeight:FontWeight.w800))]),actions:[PopupMenuButton<String>(onSelected:(v)async{if(v=='logout'){await ApiService.signOut();if(mounted)Navigator.of(context).pushAndRemoveUntil(MaterialPageRoute(builder:(_)=>const AuthScreen()),(r)=>false);}},itemBuilder:(_)=>[PopupMenuItem(value:'logout',child:Row(children:[const Icon(Icons.logout,size:18),const SizedBox(width:8),Text('Sign out')]))])],),body:IndexedStack(index:_index,children:_pages),bottomNavigationBar:NavigationBar(selectedIndex:_index,onDestinationSelected:(v)=>setState(()=>_index=v),destinations:const [NavigationDestination(icon:Icon(Icons.today_outlined),selectedIcon:Icon(Icons.today),label:'Today'),NavigationDestination(icon:Icon(Icons.checklist_outlined),selectedIcon:Icon(Icons.checklist),label:'Tasks'),NavigationDestination(icon:Icon(Icons.flag_outlined),selectedIcon:Icon(Icons.flag),label:'Habits'),NavigationDestination(icon:Icon(Icons.account_balance_wallet_outlined),selectedIcon:Icon(Icons.account_balance_wallet),label:'Money'),NavigationDestination(icon:Icon(Icons.shopping_basket_outlined),selectedIcon:Icon(Icons.shopping_basket),label:'Shopping') ]));}
