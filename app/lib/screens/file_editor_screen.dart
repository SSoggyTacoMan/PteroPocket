import 'package:flutter/material.dart';

import '../api.dart';
import '../theme.dart';
import '../widgets.dart';

class FileEditorScreen extends StatefulWidget {
  const FileEditorScreen({
    super.key,
    required this.api,
    required this.serverUuid,
    required this.path,
    required this.name,
  });

  final PteroApi api;
  final String serverUuid;
  final String path;
  final String name;

  @override
  State<FileEditorScreen> createState() => _FileEditorScreenState();
}

class _FileEditorScreenState extends State<FileEditorScreen> {
  final TextEditingController _controller = TextEditingController();
  final ScrollController _scroll = ScrollController();

  bool _loading = true;
  bool _saving = false;
  bool _dirty = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _controller.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final contents = await widget.api.fileContents(
        widget.serverUuid,
        widget.path,
      );
      if (!mounted) return;
      _controller.text = contents;
      setState(() => _dirty = false);
    } on ApiException catch (failure) {
      if (!mounted) return;
      setState(() => _error = failure.message);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _save() async {
    setState(() => _saving = true);
    final contents = _controller.text;
    try {
      await widget.api.writeFile(widget.serverUuid, widget.path, contents);
      if (!mounted) return;
      // Keystrokes made while saving are still unsaved.
      setState(() => _dirty = _controller.text != contents);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Saved'), duration: Duration(seconds: 2)),
      );
    } on ApiException catch (failure) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(failure.message),
          duration: const Duration(seconds: 3),
        ),
      );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: !_dirty,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        final leave = await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: const Text('Discard changes?'),
            content: const Text('Your edits to this file will be lost.'),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(context).pop(false),
                child: const Text(
                  'Keep editing',
                  style: TextStyle(color: Palette.textDim),
                ),
              ),
              TextButton(
                onPressed: () => Navigator.of(context).pop(true),
                child: const Text(
                  'Discard',
                  style: TextStyle(
                    color: Palette.danger,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
        );
        if (leave == true && context.mounted) Navigator.of(context).pop();
      },
      child: Scaffold(
        appBar: AppBar(
          leading: IconButton(
            icon: const Icon(Icons.arrow_back_rounded),
            onPressed: () => Navigator.of(context).maybePop(),
          ),
          titleSpacing: 0,
          title: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                widget.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: T.cardTitle,
              ),
              Text(
                _dirty ? 'unsaved changes' : widget.path,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontFamily: kMono,
                  fontSize: 10.5,
                  color: _dirty ? Palette.warn : Palette.textMuted,
                ),
              ),
            ],
          ),
          actions: [
            IconButton(
              tooltip: 'Save',
              onPressed: _saving || _loading || !_dirty ? null : _save,
              icon: _saving
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : Icon(
                      Icons.check_rounded,
                      color: _dirty ? Palette.accent : Palette.textMuted,
                    ),
            ),
          ],
        ),
        body: _loading
            ? const Center(
                child: SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
              )
            : _error != null
            ? Padding(
                padding: const EdgeInsets.all(16),
                child: ErrorBanner(message: _error!, onRetry: _load),
              )
            : Padding(
                padding: const EdgeInsets.fromLTRB(14, 4, 14, 12),
                child: Container(
                  decoration: BoxDecoration(
                    color: Palette.consoleBg,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: Palette.border),
                  ),
                  padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
                  child: TextField(
                    controller: _controller,
                    scrollController: _scroll,
                    maxLines: null,
                    expands: true,
                    keyboardType: TextInputType.multiline,
                    autocorrect: false,
                    enableSuggestions: false,
                    style: T.console,
                    cursorColor: Palette.accent,
                    onChanged: (_) {
                      if (!_dirty) setState(() => _dirty = true);
                    },
                    decoration: const InputDecoration(
                      isDense: true,
                      border: InputBorder.none,
                      hintText: 'Empty file',
                      hintStyle: TextStyle(
                        fontFamily: kMono,
                        fontSize: 12,
                        color: Palette.textMuted,
                      ),
                    ),
                  ),
                ),
              ),
      ),
    );
  }
}
