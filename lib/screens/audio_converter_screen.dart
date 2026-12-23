import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../services/xld_converter.dart';

class AudioConverterScreen extends StatefulWidget {
  const AudioConverterScreen({super.key});

  @override
  State<AudioConverterScreen> createState() => _AudioConverterScreenState();
}

class _AudioConverterScreenState extends State<AudioConverterScreen> {
  XldFormat _format = XldFormat.alac;
  bool _converting = false;
  File? _lastOutput;
  String? _error;

  Future<void> _runPickAndConvert() async {
    if (_converting) return;
    setState(() {
      _converting = true;
      _error = null;
    });
    try {
      final saved = await pickAndConvert(format: _format);
      if (!mounted) return;
      setState(() {
        if (saved != null) _lastOutput = saved;
      });
      if (saved != null) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Saved: ${saved.path}')),
        );
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _converting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Audio Converter')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 120),
        children: [
          const Text(
            'Pick a local audio file (FLAC, M4A, WAV, AIFF, APE, WV, MP3) and convert it while keeping audio metadata tags.',
            style: TextStyle(color: Color(0xFF9E9EA8), fontSize: 13.5),
          ),
          const SizedBox(height: 16),
          const Text(
            'Target format',
            style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final fmt in XldFormat.values)
                ChoiceChip(
                  label: Text(fmt.label),
                  selected: _format == fmt,
                  onSelected: _converting
                      ? null
                      : (selected) {
                          if (selected) setState(() => _format = fmt);
                        },
                ),
            ],
          ),
          const SizedBox(height: 24),
          FilledButton.icon(
            onPressed: (kIsWeb || _converting) ? null : _runPickAndConvert,
            icon: _converting
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.audio_file_rounded),
            label: Text(
              kIsWeb
                  ? 'Available on mobile & desktop builds'
                  : (_converting
                      ? 'Converting to ${_format.label}...'
                      : 'Pick & Convert Audio File'),
            ),
          ),
          if (_lastOutput != null) ...[
            const SizedBox(height: 20),
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: const Color(0xFF141418),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: Colors.white12),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Last converted file',
                    style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
                  ),
                  const SizedBox(height: 6),
                  SelectableText(
                    _lastOutput!.path,
                    style: const TextStyle(color: Color(0xFF90D5FF), fontSize: 12.5),
                  ),
                ],
              ),
            ),
          ],
          if (_error != null) ...[
            const SizedBox(height: 16),
            Text(
              _error!,
              style: const TextStyle(color: Colors.orangeAccent, fontSize: 13),
            ),
          ],
        ],
      ),
    );
  }
}
