import 'dart:convert';
import 'dart:typed_data';

import 'package:excel/excel.dart';
import 'package:file_picker/file_picker.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import 'api.dart';
import 'models.dart';

const workbookMime =
    'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet';

class SpreadsheetImport {
  static const maxBytes = 10 * 1024 * 1024;
  static const _fields = <String, List<String>>{
    'id': ['id', 'taskid'],
    'title': ['task', 'title', 'taskname'],
    'project': ['project'],
    'notes': ['notes', 'progressnote'],
    'starts_at': ['startsat', 'starttime', 'start'],
    'due_at': ['dueat', 'duetime', 'deadline', 'duedate'],
    'priority': ['priority'],
    'status': ['status'],
    'color': ['color'],
  };

  static List<Json> parse(String filename, List<int> bytes) {
    if (bytes.length > maxBytes) {
      throw const FormatException('File is too large (10 MB maximum).');
    }
    final extension = filename.split('.').last.toLowerCase();
    final rows = switch (extension) {
      'csv' => _parseCsv(utf8.decode(bytes)),
      'xlsx' => _parseWorkbook(Uint8List.fromList(bytes)),
      _ => throw const FormatException('Choose an .xlsx or .csv file.'),
    };
    if (rows.isEmpty) throw const FormatException('The file has no task rows.');
    return rows;
  }

  static List<Json> _parseWorkbook(Uint8List bytes) {
    final workbook = Excel.decodeBytes(bytes);
    final tables = workbook.tables;
    if (tables.isEmpty) throw const FormatException('No worksheets found.');
    final preferred = tables.entries.where(
      (entry) => entry.key.toLowerCase() == 'tasks',
    );
    final candidates = [
      ...preferred,
      ...tables.entries.where((entry) {
        return entry.key.toLowerCase() != 'tasks';
      }),
    ];
    for (final entry in candidates) {
      final rows = _mapRows(
        entry.value.rows.map(
          (row) => row.map((cell) => _cellText(cell?.value)).toList(),
        ),
      );
      if (rows.isNotEmpty) return rows;
    }
    throw const FormatException(
      'No worksheet with a Task or Title column was found.',
    );
  }

  static List<Json> _mapRows(Iterable<List<String>> rows) {
    final source = rows.toList();
    final headerIndex = source.indexWhere(
      (row) => row.any(
        (cell) => const {'task', 'title', 'taskname'}.contains(_header(cell)),
      ),
    );
    if (headerIndex < 0) return const [];
    final headers = source[headerIndex].map(_header).toList();
    final mapped = <Json>[];
    for (var index = headerIndex + 1; index < source.length; index++) {
      final row = source[index];
      final data = <String, dynamic>{};
      var id = '';
      for (
        var column = 0;
        column < headers.length && column < row.length;
        column++
      ) {
        final value = row[column].trim();
        if (value.isEmpty) continue;
        for (final field in _fields.entries) {
          if (field.value.contains(headers[column])) {
            if (field.key == 'id') {
              id = value;
            } else {
              data[field.key] = switch (field.key) {
                'starts_at' || 'due_at' => _dateTimeField(value),
                _ => value,
              };
            }
            break;
          }
        }
      }
      if (data.values.every((value) => value.toString().trim().isEmpty)) {
        continue;
      }
      mapped.add({'row': index + 1, if (id.isNotEmpty) 'id': id, 'data': data});
    }
    return mapped;
  }

  static String _header(String value) =>
      value.toLowerCase().replaceAll(RegExp('[^a-z0-9]'), '');

  static String _cellText(CellValue? value) => switch (value) {
    null => '',
    TextCellValue(:final value) => value.text ?? '',
    FormulaCellValue(:final formula) => formula,
    IntCellValue(:final value) => '$value',
    DoubleCellValue(:final value) => '$value',
    BoolCellValue(:final value) => value ? 'true' : 'false',
    DateCellValue(:final year, :final month, :final day) => _date(
      year,
      month,
      day,
    ),
    TimeCellValue(:final hour, :final minute, :final second) =>
      '${hour.toString().padLeft(2, '0')}:${minute.toString().padLeft(2, '0')}:${second.toString().padLeft(2, '0')}',
    DateTimeCellValue(
      :final year,
      :final month,
      :final day,
      :final hour,
      :final minute,
      :final second,
    ) =>
      '${_date(year, month, day)}T${hour.toString().padLeft(2, '0')}:${minute.toString().padLeft(2, '0')}:${second.toString().padLeft(2, '0')}',
  };

  static String _date(int year, int month, int day) =>
      '${year.toString().padLeft(4, '0')}-${month.toString().padLeft(2, '0')}-${day.toString().padLeft(2, '0')}';

  static String _dateTimeField(String value) {
    final match = RegExp(
      r'^(\d{4}-\d{2}-\d{2})(?:(?:T|\s+)(\d{2}:\d{2})(?::\d{2})?)?$',
    ).firstMatch(value.trim());
    if (match == null) return value;
    return '${match.group(1)}T${match.group(2) ?? '00:00'}';
  }

  static List<Json> _parseCsv(String source) {
    final rows = <List<String>>[];
    final row = <String>[];
    final field = StringBuffer();
    var quoted = false;
    for (var index = 0; index < source.length; index++) {
      final char = source[index];
      if (char == '"') {
        if (quoted && index + 1 < source.length && source[index + 1] == '"') {
          field.write('"');
          index++;
        } else {
          quoted = !quoted;
        }
      } else if (char == ',' && !quoted) {
        row.add(field.toString());
        field.clear();
      } else if ((char == '\n' || char == '\r') && !quoted) {
        if (char == '\r' &&
            index + 1 < source.length &&
            source[index + 1] == '\n') {
          index++;
        }
        row.add(field.toString());
        field.clear();
        if (row.any((value) => value.isNotEmpty)) rows.add(List.of(row));
        row.clear();
      } else {
        field.write(char);
      }
    }
    if (quoted) throw const FormatException('The CSV has an unclosed quote.');
    row.add(field.toString());
    if (row.any((value) => value.isNotEmpty)) rows.add(List.of(row));
    return _mapRows(rows);
  }
}

Future<Uri?> saveWorkbook(BinaryResponse file) => FilePicker.saveFile(
  fileName: file.filename,
  bytes: Uint8List.fromList(file.bytes),
  mimeType: workbookMime,
  dialogTitle: 'Save Spidey Tracker workbook',
);

class SpreadsheetTools extends StatefulWidget {
  final TrackerApi api;
  final Future<void> Function() refresh;
  const SpreadsheetTools({super.key, required this.api, required this.refresh});

  @override
  State<SpreadsheetTools> createState() => _SpreadsheetToolsState();
}

class _SpreadsheetToolsState extends State<SpreadsheetTools> {
  bool busy = false;
  String? error;
  String? selectedName;
  List<Json> sourceRows = [];
  Json? preview;
  BinaryResponse? archiveTicket;
  bool archiveSaved = false;
  Json? archiveStatus;

  @override
  void initState() {
    super.initState();
    _loadArchiveStatus();
  }

  Future<void> _loadArchiveStatus() async {
    try {
      final result = await widget.api.request('GET', '/archive/status');
      if (mounted) setState(() => archiveStatus = result);
    } catch (e) {
      if (mounted) setState(() => error = e.toString());
    }
  }

  Future<void> _pickImport() async {
    if (busy) return;
    setState(() {
      busy = true;
      error = null;
      preview = null;
      sourceRows = [];
      selectedName = null;
    });
    try {
      final file = await FilePicker.pickFile(
        dialogTitle: 'Choose a Spidey Tracker workbook or CSV',
        type: FileType.custom,
        allowedExtensions: const ['xlsx', 'csv'],
      );
      if (file == null) return;
      final size = file.lengthSync() ?? await file.length();
      if (size == null) {
        throw const FormatException(
          'Could not determine the selected file size.',
        );
      }
      if (size > SpreadsheetImport.maxBytes) {
        throw const FormatException('File is too large (10 MB maximum).');
      }
      final bytes = await file.readAsBytes();
      sourceRows = SpreadsheetImport.parse(file.name, bytes);
      final result = await widget.api.request('POST', '/import/preview', {
        'rows': sourceRows,
      });
      if (!mounted) return;
      setState(() {
        selectedName = file.name;
        preview = result;
      });
    } catch (e) {
      if (mounted) setState(() => error = e.toString());
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _applyImport() async {
    final current = preview;
    if (current == null || busy) return;
    final counts = current['counts'] as Map? ?? {};
    if ((counts['error'] as num? ?? 0) > 0) {
      setState(() => error = 'Fix every invalid row before importing.');
      return;
    }
    final accepted = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Import these task changes?'),
        content: Text(
          '${counts['create'] ?? 0} new, ${counts['update'] ?? 0} updates, '
          '${counts['skip'] ?? 0} skipped from $selectedName. '
          'This changes your existing Cloudflare workspace.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Import'),
          ),
        ],
      ),
    );
    if (accepted != true || !mounted) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await widget.api.request('POST', '/import/apply', {
        'rows': sourceRows,
        'preview_hash': current['hash'],
      });
      await widget.refresh();
      if (mounted) {
        setState(() {
          preview = null;
          sourceRows = [];
          selectedName = null;
        });
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('Import completed.')));
      }
    } catch (e) {
      if (mounted) setState(() => error = e.toString());
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _exportAnalytics() async {
    if (busy) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final file = await widget.api.download('GET', '/analytics/export');
      final saved = await saveWorkbook(file);
      if (saved == null && mounted) {
        setState(() => error = 'Export canceled; no file was saved.');
      }
    } catch (e) {
      if (mounted) setState(() => error = e.toString());
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _exportTemplate() async {
    if (busy) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final saved = await FilePicker.saveFile(
        fileName: 'atomic-habit-import-template.xlsx',
        bytes: makeImportTemplate(),
        mimeType: workbookMime,
        dialogTitle: 'Save import template',
      );
      if (saved == null && mounted) {
        setState(() => error = 'Save canceled; no template was written.');
      }
    } catch (e) {
      if (mounted) setState(() => error = e.toString());
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _exportAndConfirmArchive() async {
    if (busy || (archiveStatus?['eligible'] as num? ?? 0) <= 0) return;
    setState(() {
      busy = true;
      error = null;
      archiveTicket = null;
      archiveSaved = false;
    });
    try {
      final ticket = await widget.api.download('POST', '/archive/export', {});
      if (ticket.archiveId == null ||
          ticket.archiveCount == null ||
          ticket.archiveCount! <= 0) {
        throw const FormatException(
          'Archive receipt missing. No tasks were removed.',
        );
      }
      final saved = await saveWorkbook(ticket);
      if (saved == null) {
        if (mounted) {
          setState(() => error = 'Save canceled; nothing was archived.');
        }
        return;
      }
      if (mounted) {
        setState(() {
          archiveTicket = ticket;
          archiveSaved = false;
        });
      }
    } catch (e) {
      if (mounted) setState(() => error = e.toString());
    } finally {
      if (mounted) {
        setState(() => busy = false);
        await _loadArchiveStatus();
      }
    }
  }

  Future<void> _confirmArchive() async {
    final ticket = archiveTicket;
    if (ticket == null || !archiveSaved || busy) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Permanently archive exported tasks?'),
        content: Text(
          'This permanently deletes exactly ${ticket.archiveCount} unchanged, '
          'closed tasks and their subtasks and history. Active tasks are never '
          'included. Verify that ${ticket.filename} is saved and readable first.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Keep the tasks'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Delete exported tasks'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final result = await widget.api.request('POST', '/archive/confirm', {
        'export_id': ticket.archiveId,
        'task_count': ticket.archiveCount,
        'confirmed': true,
        'downloaded': true,
      });
      await widget.refresh();
      if (mounted) {
        setState(() {
          archiveTicket = null;
          archiveSaved = false;
        });
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('${result['removed']} tasks archived.')),
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          error = e.toString();
          archiveTicket = null;
          archiveSaved = false;
        });
      }
    } finally {
      if (mounted) {
        setState(() => busy = false);
        await _loadArchiveStatus();
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final counts = preview?['counts'] as Map? ?? {};
    final plan = preview?['plan'] as List? ?? [];
    final eligible = (archiveStatus?['eligible'] as num?)?.toInt() ?? 0;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text(
                  'Excel import and reports',
                  style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 8),
                const Text(
                  'Import .xlsx or .csv through the Cloudflare preview. Every '
                  'row is checked before any task is changed.',
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    OutlinedButton.icon(
                      onPressed: busy ? null : _pickImport,
                      icon: const Icon(Icons.upload_file),
                      label: const Text('Choose import file'),
                    ),
                    FilledButton.tonalIcon(
                      onPressed: busy ? null : _exportAnalytics,
                      icon: const Icon(Icons.download),
                      label: const Text('Export analytics workbook'),
                    ),
                    OutlinedButton.icon(
                      onPressed: busy ? null : _exportTemplate,
                      icon: const Icon(Icons.table_view_outlined),
                      label: const Text('Save import template'),
                    ),
                  ],
                ),
                if (busy) const LinearProgressIndicator(),
                if (error != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: Text(
                      error!,
                      style: const TextStyle(color: Colors.redAccent),
                    ),
                  ),
                if (preview != null) ...[
                  const Divider(height: 24),
                  Text(
                    '$selectedName · ${counts['create'] ?? 0} new · '
                    '${counts['update'] ?? 0} updates · '
                    '${counts['skip'] ?? 0} skipped · '
                    '${counts['error'] ?? 0} invalid',
                    style: const TextStyle(fontWeight: FontWeight.bold),
                  ),
                  for (final item in plan.cast<Json>().take(50))
                    ListTile(
                      dense: true,
                      title: Text(
                        'Row ${item['row']} · ${text(item, 'action').toUpperCase()} · '
                        '${text(item, 'title', 'Missing title')}',
                      ),
                      subtitle: Text(
                        [
                          text(item, 'project'),
                          text(item, 'reason'),
                          text(item, 'detail'),
                        ].where((part) => part.isNotEmpty).join(' · '),
                      ),
                    ),
                  FilledButton(
                    onPressed: busy ? null : _applyImport,
                    child: const Text('Review and apply import'),
                  ),
                ],
              ],
            ),
          ),
        ),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text(
                  'Annual archive',
                  style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 8),
                Text(
                  '$eligible eligible closed tasks. Only tasks unchanged since '
                  'export can be removed; active tasks are protected.',
                ),
                if (archiveStatus?['cutoff'] is String)
                  Text(
                    'Last activity on or before '
                    '${text(archiveStatus!, 'cutoff').substring(0, 10)}',
                  ),
                const SizedBox(height: 12),
                FilledButton.tonalIcon(
                  onPressed: busy || eligible == 0
                      ? null
                      : _exportAndConfirmArchive,
                  icon: const Icon(Icons.archive_outlined),
                  label: Text(
                    archiveTicket == null
                        ? 'Save annual archive workbook'
                        : 'Workbook saved · choose final confirmation',
                  ),
                ),
                if (archiveTicket != null) ...[
                  CheckboxListTile(
                    value: archiveSaved,
                    onChanged: busy
                        ? null
                        : (value) =>
                              setState(() => archiveSaved = value ?? false),
                    title: Text(
                      'I saved and checked ${archiveTicket!.filename}.',
                    ),
                    contentPadding: EdgeInsets.zero,
                  ),
                  FilledButton(
                    onPressed: busy || !archiveSaved ? null : _confirmArchive,
                    child: const Text('Permanently delete exported tasks'),
                  ),
                ],
              ],
            ),
          ),
        ),
      ],
    );
  }
}

Uint8List makeImportTemplate() {
  final workbook = Excel.createExcel();
  final sheet = workbook[workbook.getDefaultSheet()!];
  sheet.appendRow([
    for (final header in const [
      'Task ID',
      'Task',
      'Project',
      'Status',
      'Priority',
      'Color',
      'Start time',
      'Due time',
      'Notes',
    ])
      TextCellValue(header),
  ]);
  return Uint8List.fromList(workbook.encode()!);
}
