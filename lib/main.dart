import 'package:material_ui/material_ui.dart';
import 'store.dart';
import 'ui/common.dart';
import 'ui/shell.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Refs.load();
  final store = Store();
  await store.refresh();
  runApp(ViruviApp(store));
}

class ViruviApp extends StatelessWidget {
  final Store store;
  const ViruviApp(this.store, {super.key});
  @override
  Widget build(BuildContext context) {
    ThemeData theme(Brightness b) => ThemeData(
          colorScheme: ColorScheme.fromSeed(
              seedColor: const Color(0xFF0E6B61), brightness: b),
          inputDecorationTheme:
              const InputDecorationTheme(border: OutlineInputBorder()),
        );
    return MaterialApp(
      title: appName,
      debugShowCheckedModeBanner: false,
      theme: theme(Brightness.light),
      darkTheme: theme(Brightness.dark),
      home: ListenableBuilder(
          listenable: store,
          builder: (_, _) => store.openId == null ? Home(store) : Shell(store)),
    );
  }
}
