import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/start_failure.dart';
import '../i18n_generated/l10n/app_localizations.dart';
import '../schema/app.dart';
import 'theme.dart';

/// The screen of a start that failed: what to do, the core's text of the
/// error, and the actions the failure offers, scrolled when they do not
/// fit. Padded by the app's constants of a failed open's answer; without
/// them (an open not made), not.
class StartFailedScreen extends StatelessWidget {
  const StartFailedScreen({
    super.key,
    required this.failure,
    required this.notSetAside,
    required this.onTryAgain,
    required this.onStartFresh,
  });

  final StartFailure failure;

  /// Why "Start fresh" did not set the state aside; none before it was
  /// asked, or when it was.
  final NotSetAsideShown? notSetAside;

  final VoidCallback onTryAgain;

  /// Called once the user confirmed that the state is kept aside.
  final VoidCallback onStartFresh;

  /// The failure's actions; "Start fresh" not once a refused rename may
  /// have left files renamed.
  List<StartAction> get _actions => [
    for (final action in failure.help?.actions ?? const <StartAction>[])
      if (action != StartAction.startFresh ||
          (notSetAside?.mayStartFresh ?? true))
        action,
  ];

  /// What "Copy the error text" copies: the core's text, and why the state
  /// was not set aside where it was not.
  String get _copied => [
    failure.message,
    if (notSetAside case final refused?) refused.reason,
  ].join('\n');

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final core = switch (failure.constants) {
      final constants? => CoreTheme(constants),
      null => null,
    };
    return Scaffold(
      body: SafeArea(
        child: SingleChildScrollView(
          padding: EdgeInsets.all(core?.screen ?? 0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: Spacing.related,
            children: [
              if (failure.help case final help?)
                Text(help.instruction.text(l), style: Texts.body),
              SelectableText(
                failure.errorLine(l),
                style: Texts.caption.copyWith(
                  color: AppColors.secondary(context),
                ),
              ),
              if (notSetAside case final refused?)
                SelectableText(
                  l.notSetAside(refused.reason),
                  style: Texts.caption.copyWith(
                    color: core?.refusal ?? AppColors.secondary(context),
                  ),
                ),
              for (final action in _actions)
                switch (action) {
                  StartAction.tryAgain => TextButton(
                    onPressed: onTryAgain,
                    child: Text(l.tryAgain),
                  ),
                  StartAction.startFresh => TextButton(
                    onPressed: () => _confirmStartFresh(context, l),
                    child: Text(l.startFresh),
                  ),
                },
              TextButton(
                onPressed: () =>
                    Clipboard.setData(ClipboardData(text: _copied)),
                child: Text(l.copyError),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _confirmStartFresh(
    BuildContext context,
    AppLocalizations l,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(l.startFreshConfirmTitle),
        content: Text(l.startFreshConfirm),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(l.cancel),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(l.startFresh),
          ),
        ],
      ),
    );
    if (confirmed ?? false) onStartFresh();
  }
}
