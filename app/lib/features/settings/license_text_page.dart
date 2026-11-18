import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:vpn_mastery/services/app_state.dart';
import 'package:vpn_mastery/widgets/desktop_narrow.dart';

/// Turns 80-column GPL wrapping into paragraphs that fill the window.
List<String> licenseParagraphs(String raw) {
  final text = raw.replaceAll('\r\n', '\n').trimRight();
  if (text.isEmpty) return const [];
  return [
    for (final block in text.split(RegExp(r'\n[ \t]*\n')))
      if (_reflowLicenseBlock(block) case final p when p.isNotEmpty) p,
  ];
}

String _reflowLicenseBlock(String block) {
  final lines = [for (final line in block.split('\n')) line.trimRight()];
  final content = [
    for (final line in lines)
      if (line.trim().isNotEmpty) line,
  ];
  if (content.isEmpty) return '';
  final wrapped =
      content.length >= 2 &&
      content.where((l) => l.trim().length >= 40).length >=
          (content.length + 1) ~/ 2;
  if (!wrapped) {
    return content.map((l) => l.trim()).join('\n');
  }
  return content.map((l) => l.trim()).join(' ');
}

class LicenseTextPage extends StatefulWidget {
  const LicenseTextPage({super.key, required this.title, required this.asset});

  final String title;
  final String asset;

  @override
  State<LicenseTextPage> createState() => _LicenseTextPageState();
}

class _LicenseTextPageState extends State<LicenseTextPage> {
  List<String> _paragraphs = const [];
  Object? _error;
  var _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final raw = await rootBundle.loadString(widget.asset);
      if (!mounted) return;
      setState(() {
        _paragraphs = licenseParagraphs(raw);
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e;
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final style = theme.textTheme.bodyMedium?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
      height: 1.5,
    );
    return Scaffold(
      appBar: chromeAppBar(context, title: widget.title),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text(
                  AppStateScope.of(context).t.licenseLoadFailed,
                  style: TextStyle(color: theme.colorScheme.error),
                ),
              ),
            )
          : SelectionArea(
              child: ListView.builder(
                padding: const EdgeInsets.fromLTRB(24, 12, 24, 40),
                itemCount: _paragraphs.length,
                itemBuilder: (context, i) {
                  final text = _paragraphs[i];
                  final heading = text.length < 48 && !text.contains('.');
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 16),
                    child: SizedBox(
                      width: double.infinity,
                      child: Text(
                        text,
                        style: heading
                            ? theme.textTheme.titleMedium?.copyWith(
                                fontWeight: FontWeight.w700,
                                height: 1.3,
                              )
                            : style,
                      ),
                    ),
                  );
                },
              ),
            ),
    );
  }
}
