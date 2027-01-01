import 'package:cupertino_ui/cupertino_ui.dart';

Future<T?> page<T>(BuildContext context, Widget child) =>
    Navigator.of(context).push(CupertinoPageRoute<T>(builder: (_) => child));
