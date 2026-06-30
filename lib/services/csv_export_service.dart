import 'dart:convert';
import 'dart:io';

import 'package:csv/csv.dart';
import 'package:flutter_file_saver/flutter_file_saver.dart';
import 'package:flutter/services.dart';
import 'package:lumberdash/lumberdash.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:sparring/sparring.dart';

class CsvExportService {
  static Future<String> saveToCsv(List<Team> teams, List<TeamMatch> matches) async {
    final csv = _buildCsv(teams, matches);
    final timestamp = DateTime.now().millisecondsSinceEpoch;
    final fileName = 'tournament_results_$timestamp.csv';

    if (Platform.isAndroid || Platform.isIOS) {
      final path = await FlutterFileSaver().writeFileAsBytes(
        fileName: fileName,
        bytes: Uint8List.fromList(utf8.encode(csv)),
      );
      logMessage('CSV file saved at: $path');
      return path;
    }

    final directory = await getDownloadsDirectory() ?? await getApplicationDocumentsDirectory();
    final file = File('${directory.path}/$fileName');
    await file.writeAsString(csv);

    logMessage('CSV file created at: ${file.path}');
    return file.path;
  }

  static String _buildCsv(List<Team> teams, List<TeamMatch> matches) {
    final teamById = {for (final team in teams) team.id: team};
    final rows = <List<dynamic>>[
      [
        'Team 1',
        'Team 2',
        'Winner',
        'Score',
        'Team 1 Contact Warnings',
        'Team 2 Contact Warnings',
        'Team 1 Non-contact Warnings',
        'Team 2 Non-contact Warnings',
        'Type',
        'Status',
      ],
    ];

    for (final match in matches) {
      final team1 = teamById[match.team1Id];
      final team2 = teamById[match.team2Id];
      final winner = match.winnerId != null ? (teamById[match.winnerId]?.name ?? 'Unknown') : 'N/A';
      final score = '${match.team1Score}-${match.team2Score}';
      final type = match.type.toString().split('.').last;
      final status = match.status.toString().split('.').last;

      rows.add([
        team1?.name ?? 'Unknown',
        team2?.name ?? 'Unknown',
        winner,
        score,
        match.team1Warnings,
        match.team2Warnings,
        match.team1Deductions,
        match.team2Deductions,
        type,
        status,
      ]);
    }

    return csv.encode(rows);
  }

  static Future<void> shareCsv(List<Team> teams, List<TeamMatch> matches) async {
    logMessage('Starting CSV export for sharing...');
    final csv = _buildCsv(teams, matches);
    final directory = await getTemporaryDirectory();
    final timestamp = DateTime.now().millisecondsSinceEpoch;
    final file = File('${directory.path}/tournament_results_$timestamp.csv');
    await file.writeAsString(csv);

    await SharePlus.instance.share(
      ShareParams(files: [XFile(file.path)], text: 'Tournament Results Export'),
    );
  }
}
