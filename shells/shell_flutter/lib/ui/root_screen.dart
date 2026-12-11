import 'package:flutter/material.dart';

import '../core/core_client.dart';
import '../schema/app.dart';
import 'todo_list_screen.dart';

/// The app's first screen: the sample's todo list, until your app's own.
class RootScreen extends StatelessWidget {
  const RootScreen({super.key, required this.client});

  final CoreClient client;

  /// The views this screen shows first, named at the open: they come with
  /// its answer, so the screen shows without waiting for a pull.
  static final List<OpenViewT> views = [
    OpenViewT(kind: ViewKind.todoList.value, args: const []),
  ];

  @override
  Widget build(BuildContext context) => TodoListScreen(client: client);
}
