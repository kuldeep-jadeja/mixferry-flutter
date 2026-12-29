import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../data/backend.dart';
import '../state/library.dart';
import 'theme.dart';
import 'widgets.dart';

/// Only with a server: a library on the phone has nothing to sign in to.
class AccountView extends StatefulWidget {
  const AccountView({super.key, required this.compact});

  /// Without the explaining lines, for the bar of a phone.
  final bool compact;

  @override
  State<AccountView> createState() => _AccountViewState();
}

class _AccountViewState extends State<AccountView> {
  StreamSubscription<String?>? _problems;
  String? _error;

  /// The guest chose a Google account that already has a library here.
  bool _isTaken = false;

  @override
  void initState() {
    super.initState();
    _problems = context.read<Library>().backend.accounts?.problems.listen(
      (problem) => setState(() {
        _isTaken = problem == null;
        _error = problem;
      }),
    );
  }

  @override
  void dispose() {
    _problems?.cancel();
    super.dispose();
  }

  Future<void> _google(Accounts accounts, bool isGuest) async {
    setState(() {
      _error = null;
      _isTaken = false;
    });
    try {
      await accounts.continueWithGoogle(isGuest: isGuest);
    } catch (e) {
      if (mounted) setState(() => _error = errorText(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final library = context.watch<Library>();
    final accounts = library.backend.accounts;
    if (accounts == null) return const SizedBox.shrink();
    final account = library.account;
    final compact = widget.compact;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: compact ? CrossAxisAlignment.end : CrossAxisAlignment.start,
      children: [
        if (account != null && !account.isGuest) ...[
          if (!compact) Text(account.email ?? '', maxLines: 1, overflow: TextOverflow.ellipsis),
          Pill('Sign out', look: Look.quiet, onPressed: accounts.signOut),
        ] else if (account != null && _isTaken) ...[
          Text(
            'That Google account already has a library. If you open it, you lose the playlists you have here.',
            style: TextStyle(color: context.palette.negative),
          ),
          Wrap(
            children: [
              Pill('Open that library', look: Look.quiet, onPressed: () => _google(accounts, false)),
              Pill('Stay here', look: Look.quiet, onPressed: () => setState(() => _isTaken = false)),
            ],
          ),
        ] else ...[
          if (!compact)
            Text(account != null ? 'This library is only on this device.' : 'Already have a library?'),
          Pill(
            account != null ? 'Keep it with Google' : 'Sign in with Google',
            look: Look.quiet,
            onPressed: () => _google(accounts, account != null),
          ),
        ],
        if (_error != null) Problem(_error!),
      ],
    );
  }
}
