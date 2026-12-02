import 'package:flutter/material.dart';
import 'package:speech_to_text/speech_to_text.dart';

import '../../app/theme.dart';

/// Compact mic button matching web chat dictation (en-IN, final transcript).
class SpeechToTextButton extends StatefulWidget {
  const SpeechToTextButton({
    super.key,
    required this.onResult,
    this.tooltip = 'Dictate',
  });

  final ValueChanged<String> onResult;
  final String tooltip;

  @override
  State<SpeechToTextButton> createState() => _SpeechToTextButtonState();
}

class _SpeechToTextButtonState extends State<SpeechToTextButton> {
  final _speech = SpeechToText();
  bool _available = false;
  bool _listening = false;
  bool _ready = false;

  @override
  void initState() {
    super.initState();
    _init();
  }

  Future<void> _init() async {
    try {
      _available = await _speech.initialize(
        onError: (error) {
          if (!mounted) return;
          final wasListening = _listening;
          setState(() => _listening = false);
          if (wasListening) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(
                  error.errorMsg.isNotEmpty
                      ? error.errorMsg
                      : 'Speech recognition failed',
                ),
                duration: const Duration(seconds: 2),
              ),
            );
          }
        },
        onStatus: (status) {
          if (!mounted) return;
          if (status == 'done' || status == 'notListening') {
            setState(() => _listening = false);
          }
        },
      );
    } catch (_) {
      _available = false;
    }
    if (mounted) setState(() => _ready = true);
  }

  Future<void> _toggle() async {
    if (!_ready) return;
    if (!_available) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Speech recognition is not available on this device.'),
        ),
      );
      return;
    }
    if (_listening) {
      await _speech.stop();
      if (mounted) setState(() => _listening = false);
      return;
    }
    setState(() => _listening = true);
    await _speech.listen(
      listenOptions: SpeechListenOptions(
        localeId: 'en_IN',
        partialResults: false,
        cancelOnError: true,
        listenMode: ListenMode.confirmation,
      ),
      onResult: (result) {
        if (!result.finalResult) return;
        final text = result.recognizedWords.trim();
        if (text.isEmpty) return;
        widget.onResult(text);
      },
    );
  }

  @override
  void dispose() {
    _speech.stop();
    _speech.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return IconButton(
      tooltip: _listening ? 'Stop' : widget.tooltip,
      onPressed: _toggle,
      icon: Icon(
        _listening ? Icons.mic : Icons.mic_none_rounded,
        color: _listening ? const Color(0xFFE11D48) : AppTheme.muted,
      ),
    );
  }
}
