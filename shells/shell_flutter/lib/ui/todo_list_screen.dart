import 'dart:developer' as developer;
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../core/core_client.dart';
import '../core/core_errors.dart';
import '../core/native_core_bridge.dart';
import '../core/pulled_view.dart';
import '../i18n_generated/l10n/app_localizations.dart';
import '../i18n_generated/phrase_text.dart';
import '../schema/app.dart';
import 'theme.dart';

/// The sample's one screen: the todos, oldest first; a field to add one –
/// its button off while the core's title rule would refuse what is typed;
/// tap to mark done or open, the pencil to rename, the bin to delete; the
/// done ones cleared at once.
class TodoListScreen extends StatefulWidget {
  const TodoListScreen({
    super.key,
    required this.client,
    this.fns = const ShellFns(NativeCoreBridge.call),
  });

  final CoreClient client;

  /// The core's shell functions, asked on the calling isolate.
  final ShellFns fns;

  @override
  State<TodoListScreen> createState() => _TodoListScreenState();
}

class _TodoListScreenState extends State<TodoListScreen> {
  late final TodoListState _todos = TodoListState(
    widget.client,
    fns: widget.fns,
  );
  final TextEditingController _draft = TextEditingController();

  @override
  void dispose() {
    _draft.dispose();
    _todos.dispose();
    super.dispose();
  }

  Future<void> _add() async {
    final added = await _todos.add(_draft.text);
    if (added && mounted) _draft.clear();
  }

  Future<void> _rename(TodoRow row) async {
    final title = await showDialog<String>(
      context: context,
      builder: (context) =>
          _RenameDialog(title: row.title, refuses: _todos.refuses),
    );
    if (title != null) await _todos.rename(row, title);
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: _todos.list,
    builder: (context, list, _) {
      final l = AppLocalizations.of(context);
      final theme = widget.client.theme;
      final rows = list?.todos ?? const <TodoRow>[];
      return Scaffold(
        appBar: AppBar(
          title: Text(l.appTitle, style: Texts.title),
          actions: [
            TextButton(
              onPressed: rows.any((row) => row.state == TodoState.done)
                  ? _todos.clearDone
                  : null,
              child: Text(l.clearDone),
            ),
          ],
        ),
        body: Column(
          children: [
            Expanded(
              child: list != null && rows.isEmpty
                  ? Center(child: Text(l.noTodos, style: Texts.body))
                  : ListView.builder(
                      itemCount: rows.length,
                      itemBuilder: (context, at) {
                        final row = rows[at];
                        return _TodoLine(
                          key: ValueKey(row.id),
                          row: row,
                          theme: theme,
                          onToggle: () => _todos.toggle(row),
                          onRename: () => _rename(row),
                          onDelete: () => _todos.delete(row),
                        );
                      },
                    ),
            ),
            _AddBar(
              todos: _todos,
              draft: _draft,
              openCount: list?.openCount ?? 0,
              theme: theme,
              onAdd: _add,
            ),
          ],
        ),
      );
    },
  );
}

/// At the screen's foot: how many are open, the field to add one, and the
/// last refusal.
class _AddBar extends StatelessWidget {
  const _AddBar({
    required this.todos,
    required this.draft,
    required this.openCount,
    required this.theme,
    required this.onAdd,
  });

  final TodoListState todos;
  final TextEditingController draft;
  final int openCount;
  final CoreTheme theme;
  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    return Material(
      color: AppColors.bar(context),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: EdgeInsets.all(theme.screen),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            spacing: Spacing.detail,
            children: [
              Text(l.openTodos(openCount), style: Texts.caption),
              Row(
                spacing: Spacing.related,
                children: [
                  Expanded(
                    child: TextField(
                      controller: draft,
                      decoration: InputDecoration(
                        border: const OutlineInputBorder(),
                        hintText: l.newTodo,
                      ),
                    ),
                  ),
                  ValueListenableBuilder(
                    valueListenable: draft,
                    builder: (context, typed, _) => ConstrainedBox(
                      constraints: const BoxConstraints(minHeight: Sizes.touch),
                      child: FilledButton(
                        onPressed: todos.refuses(typed.text) ? null : onAdd,
                        child: Text(l.add),
                      ),
                    ),
                  ),
                ],
              ),
              ValueListenableBuilder(
                valueListenable: todos.refusal,
                builder: (context, refusal, _) => refusal == null
                    ? const SizedBox.shrink()
                    : Text(
                        refusal.text(l),
                        style: Texts.caption.copyWith(color: theme.refusal),
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// One todo: its state, its title, when it was added, and what can be done
/// to it.
class _TodoLine extends StatelessWidget {
  const _TodoLine({
    super.key,
    required this.row,
    required this.theme,
    required this.onToggle,
    required this.onRename,
    required this.onDelete,
  });

  final TodoRow row;
  final CoreTheme theme;
  final VoidCallback onToggle;
  final VoidCallback onRename;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final done = row.state == TodoState.done;
    final back = AppColors.secondary(context);
    return InkWell(
      onTap: onToggle,
      child: Container(
        constraints: const BoxConstraints(minHeight: Sizes.touch),
        padding: EdgeInsets.symmetric(
          horizontal: theme.screen,
          vertical: Spacing.related,
        ),
        child: Row(
          spacing: Spacing.related,
          children: [
            Icon(
              done ? Icons.check_circle : Icons.circle_outlined,
              size: Sizes.icon,
            ),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: Spacing.detail,
                children: [
                  Text(
                    row.title,
                    style: Texts.body.copyWith(
                      color: done ? back : AppColors.primary(context),
                      decoration: done ? TextDecoration.lineThrough : null,
                    ),
                  ),
                  Text(
                    row.created(l.localeName),
                    style: Texts.caption.copyWith(color: back),
                  ),
                ],
              ),
            ),
            IconButton(
              onPressed: onRename,
              icon: const Icon(Icons.edit_outlined),
              tooltip: l.rename,
            ),
            IconButton(
              onPressed: onDelete,
              icon: const Icon(Icons.delete_outlined),
              tooltip: l.delete,
            ),
          ],
        ),
      ),
    );
  }
}

/// Asks for a todo's new title, starting at [title]; closes with it, or
/// with none when cancelled.
class _RenameDialog extends StatefulWidget {
  const _RenameDialog({required this.title, required this.refuses});

  final String title;

  /// Whether the title rule would refuse a draft.
  final bool Function(String draft) refuses;

  @override
  State<_RenameDialog> createState() => _RenameDialogState();
}

class _RenameDialogState extends State<_RenameDialog> {
  late final TextEditingController _draft = TextEditingController(
    text: widget.title,
  );

  @override
  void dispose() {
    _draft.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    return AlertDialog(
      title: Text(l.rename),
      content: TextField(controller: _draft, autofocus: true),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l.cancel),
        ),
        ValueListenableBuilder(
          valueListenable: _draft,
          builder: (context, typed, _) => TextButton(
            onPressed: widget.refuses(typed.text)
                ? null
                : () => Navigator.of(context).pop(typed.text),
            child: Text(l.save),
          ),
        ),
      ],
    );
  }
}

extension on TodoRow {
  /// When it was added, in the user's time zone, as [locale] writes it.
  String created(String locale) =>
      DateFormat.yMMMd(locale)
          .add_jm()
          .format(DateTime.fromMillisecondsSinceEpoch(createdMs));
}

/// The list as the screen shows it and the events it emits; a refusal's
/// phrase stays until the next event goes through. The title rule is the
/// core's, asked as the user types.
class TodoListState {
  TodoListState(
    this._client, {
    this._fns = const ShellFns(NativeCoreBridge.call),
  }) : list = _client.view(ViewKind.todoList.value, null, TodoList.new);

  final CoreClient _client;
  final ShellFns _fns;

  /// The list; none until the first pull lands. The client's for the
  /// process, never disposed here.
  final PulledView<TodoList?> list;

  /// Why the last event was refused, to show; none once one went through.
  final ValueNotifier<TextPhrase?> refusal = ValueNotifier(null);

  bool _disposed = false;

  /// Whether the core's title rule would refuse [title] if it were added or
  /// a todo renamed to it now. A call that fails is a bug, logged: the
  /// command is offered, and the core still refuses what it must.
  bool refuses(String title) {
    try {
      return _fns.titleRefusal(draft: title) != null;
    } catch (error, stack) {
      developer.log(
        'the title rule',
        name: 'todos',
        error: error,
        stackTrace: stack,
      );
      return false;
    }
  }

  /// Whether the todo was added.
  Future<bool> add(String title) =>
      _emit(TodoModelEvent.add(title: TodoTitle(title)));

  Future<bool> toggle(TodoRow row) =>
      _emit(TodoModelEvent.toggleDone(id: row.id));

  Future<bool> rename(TodoRow row, String title) =>
      _emit(TodoModelEvent.rename(id: row.id, title: TodoTitle(title)));

  Future<bool> delete(TodoRow row) => _emit(TodoModelEvent.delete(id: row.id));

  Future<bool> clearDone() => _emit(TodoModelEvent.clearDone());

  /// Emits [event] (an `EventMessage`); whether it went through.
  Future<bool> _emit(Uint8List event) async {
    try {
      await _client.emit(event);
      _show(null);
      return true;
    } on Refused catch (refused) {
      _show(refused.phrase);
      return false;
    } on Exception catch (error, stack) {
      developer.log(
        'a todo event',
        name: 'todos',
        error: error,
        stackTrace: stack,
      );
      return false;
    }
  }

  void _show(TextPhrase? phrase) {
    if (!_disposed) refusal.value = phrase;
  }

  void dispose() {
    _disposed = true;
    refusal.dispose();
  }
}
