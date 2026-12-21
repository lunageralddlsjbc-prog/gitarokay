import 'package:flutter/material.dart';
import '../services/youtube_utils.dart';

class RecordedChord {
  final int seconds;
  final String chord;
  const RecordedChord(this.seconds, this.chord);
}

class ChordRecorderPanel extends StatelessWidget {
  final int currentSeconds;
  final List<RecordedChord> recordedChords;
  final void Function(String chord) onRecord;
  final VoidCallback onClear;
  final VoidCallback onSave;
  final VoidCallback onClose;

  const ChordRecorderPanel({
    super.key,
    required this.currentSeconds,
    required this.recordedChords,
    required this.onRecord,
    required this.onClear,
    required this.onSave,
    required this.onClose,
  });

  static const _roots = ['C', 'D', 'E', 'F', 'G', 'A', 'B'];
  static const _qualities = ['', 'm', '7'];

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      color: theme.colorScheme.surfaceContainerHighest,
      padding: const EdgeInsets.all(8),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              const Icon(Icons.fiber_manual_record,
                  color: Colors.red, size: 16),
              const SizedBox(width: 4),
              Text(
                'Recording @ ${formatSeconds(currentSeconds)}',
                style: const TextStyle(
                    fontSize: 12, fontWeight: FontWeight.w600),
              ),
              const Spacer(),
              Text(
                '${recordedChords.length} chords',
                style: TextStyle(
                    fontSize: 11,
                    color: theme.colorScheme.onSurfaceVariant),
              ),
              IconButton(
                icon: const Icon(Icons.undo, size: 20),
                onPressed: recordedChords.isEmpty
                    ? null
                    : () {
                        // Removed last chord via parent - handled externally.
                      },
                tooltip: 'Undo (long-press chord below)',
                visualDensity: VisualDensity.compact,
              ),
              IconButton(
                icon: const Icon(Icons.delete_sweep, size: 20),
                onPressed: recordedChords.isEmpty ? null : onClear,
                tooltip: 'Clear all',
                visualDensity: VisualDensity.compact,
              ),
              IconButton(
                icon: const Icon(Icons.save, size: 20),
                onPressed: recordedChords.isEmpty ? null : onSave,
                tooltip: 'Save recording',
                visualDensity: VisualDensity.compact,
              ),
              IconButton(
                icon: const Icon(Icons.close, size: 20),
                onPressed: onClose,
                tooltip: 'Close recorder',
                visualDensity: VisualDensity.compact,
              ),
            ],
          ),
          if (recordedChords.isNotEmpty) ...[
            const SizedBox(height: 6),
            SizedBox(
              height: 28,
              child: ListView.builder(
                scrollDirection: Axis.horizontal,
                itemCount: recordedChords.length,
                itemBuilder: (context, i) {
                  final rc = recordedChords[i];
                  return Container(
                    margin: const EdgeInsets.only(right: 4),
                    padding: const EdgeInsets.symmetric(
                        horizontal: 8, vertical: 4),
                    decoration: BoxDecoration(
                      color: theme.colorScheme.surfaceVariant,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Text(
                      '${formatSeconds(rc.seconds)} ${rc.chord}',
                      style: const TextStyle(fontSize: 11),
                    ),
                  );
                },
              ),
            ),
          ],
          const SizedBox(height: 6),
          GridView.count(
            crossAxisCount: 7,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            mainAxisSpacing: 4,
            crossAxisSpacing: 4,
            childAspectRatio: 1.6,
            children: [
              for (final quality in _qualities)
                for (final root in _roots)
                  Material(
                    color: theme.colorScheme.primaryContainer,
                    borderRadius: BorderRadius.circular(6),
                    child: InkWell(
                      onTap: () => onRecord('$root$quality'),
                      borderRadius: BorderRadius.circular(6),
                      child: Center(
                        child: Text(
                          '$root$quality',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.bold,
                            color: theme.colorScheme.onPrimaryContainer,
                          ),
                        ),
                      ),
                    ),
                  ),
            ],
          ),
        ],
      ),
    );
  }
}
