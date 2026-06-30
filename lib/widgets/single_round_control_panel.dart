import 'package:flutter/material.dart';
import 'package:sparring/sparring.dart';

class SingleRoundControlPanel extends StatelessWidget {
  final TeamMatch match;
  final SparringParticipant participant1;
  final SparringParticipant participant2;
  final bool isRunning;
  final bool isMatchEnded;
  final int timeLeft;
  final int maxTime;
  final Set<String> selectedCompetitor1MemberIds;
  final Set<String> selectedCompetitor2MemberIds;
  final bool sidesSwapped;
  final VoidCallback onToggleTimer;
  final VoidCallback onResetTimer;
  final Function(int points, bool isCompetitor1) onAddPoints;
  final Function(bool isCompetitor1, int warnings) onUpdateWarnings;
  final Function(bool isCompetitor1, int deductions) onUpdateDeductions;
  final VoidCallback onStartMatch;
  final VoidCallback onEndMatch;
  final VoidCallback? onResetMatch;
  final Function(String memberId, bool isCompetitor1, bool isSelected) onSelectionChanged;
  final Function(bool isCompetitor1) onSelectAll;

  const SingleRoundControlPanel({
    super.key,
    required this.match,
    required this.participant1,
    required this.participant2,
    required this.isRunning,
    required this.isMatchEnded,
    required this.timeLeft,
    this.maxTime = 90,
    required this.selectedCompetitor1MemberIds,
    required this.selectedCompetitor2MemberIds,
    this.sidesSwapped = false,
    required this.onToggleTimer,
    required this.onResetTimer,
    required this.onAddPoints,
    required this.onUpdateWarnings,
    required this.onUpdateDeductions,
    required this.onStartMatch,
    required this.onEndMatch,
    this.onResetMatch,
    required this.onSelectionChanged,
    required this.onSelectAll,
  });

  bool get _canStartMatch {
    final roster1Size = participant1.roster.length;
    final roster2Size = participant2.roster.length;
    final requiredSelections = (roster1Size >= 3 && roster2Size >= 3) ? 3 : 1;

    return selectedCompetitor1MemberIds.length >= requiredSelections &&
        selectedCompetitor2MemberIds.length >= requiredSelections;
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        // Timer Controls
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            IconButton(
              icon: Icon(isRunning ? Icons.pause : Icons.play_arrow),
              onPressed:
                  (isMatchEnded ||
                      match.team1ActiveMembers.isEmpty ||
                      match.team2ActiveMembers.isEmpty)
                  ? null
                  : onToggleTimer,
              iconSize: 48,
            ),
            IconButton(
              icon: const Icon(Icons.refresh),
              onPressed: (match.team1ActiveMembers.isEmpty || match.team2ActiveMembers.isEmpty)
                  ? null
                  : onResetTimer,
              iconSize: 48,
            ),
          ],
        ),
        const Divider(),

        // NO "Round X" indicator for single-round matches

        // Competitor Selection or Active Fighters
        if (match.team1ActiveMembers.isEmpty || match.team2ActiveMembers.isEmpty) ...[
          const SizedBox(height: 16),
          Text(
            participant1.roster.length >= 3 && participant2.roster.length >= 3
                ? 'Select 3 Competitors per Side'
                : 'Select Competitor for Each Side',
            style: Theme.of(context).textTheme.titleSmall,
          ),
          const SizedBox(height: 8),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Competitor 1 Selection
              Expanded(
                child: _buildCompetitorSelectionCard(
                  context,
                  participant1,
                  selectedCompetitor1MemberIds,
                  true,
                ),
              ),
              const SizedBox(width: 8),
              // Competitor 2 Selection
              Expanded(
                child: _buildCompetitorSelectionCard(
                  context,
                  participant2,
                  selectedCompetitor2MemberIds,
                  false,
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          ElevatedButton(
            onPressed: _canStartMatch ? onStartMatch : null,
            style: ElevatedButton.styleFrom(minimumSize: const Size(double.infinity, 48)),
            child: const Text('Start Match'),
          ),
        ] else ...[
          // Active Fighters Display (simplified - no dropdown for single competitors)
          if (participant1.roster.length > 1 || participant2.roster.length > 1)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8.0),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceAround,
                children: [
                  Flexible(
                    child: Text(
                      match.team1ActiveMembers.first.name,
                      style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                      textAlign: TextAlign.center,
                    ),
                  ),
                  const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 8.0),
                    child: Text('fighting'),
                  ),
                  Flexible(
                    child: Text(
                      match.team2ActiveMembers.first.name,
                      style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                      textAlign: TextAlign.center,
                    ),
                  ),
                ],
              ),
            ),

          if (!isRunning && !isMatchEnded && timeLeft == maxTime)
            Padding(
              padding: const EdgeInsets.only(bottom: 16.0, top: 16.0),
              child: ElevatedButton(
                onPressed: onToggleTimer,
                style: ElevatedButton.styleFrom(
                  minimumSize: const Size(200, 48),
                  backgroundColor: Colors.green,
                  foregroundColor: Colors.white,
                ),
                child: const Text(
                  'START MATCH',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                ),
              ),
            ),

          const SizedBox(height: 20),

          // Scoring Buttons
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceAround,
            children: [
              // Left side
              _buildScoringColumn(context, sidesSwapped ? false : true),
              // Right side
              _buildScoringColumn(context, sidesSwapped ? true : false),
            ],
          ),

          const SizedBox(height: 30),

          // Show warning only when time is up AND scores are tied
          if (timeLeft == 0 && match.team1Score == match.team2Score) ...[
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 16.0),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(Icons.warning_amber_rounded, color: Colors.orange, size: 24),
                  SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Scores are tied! Score more points to determine a winner.',
                      style: TextStyle(
                        color: Colors.orange,
                        fontWeight: FontWeight.bold,
                        fontSize: 14,
                      ),
                      textAlign: TextAlign.center,
                    ),
                  ),
                ],
              ),
            ),
          ] else ...[
            // End Match button
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.redAccent,
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 16),
              ),
              onPressed: onEndMatch,
              child: const Text('End Match'),
            ),
            if (onResetMatch != null && match.status == MatchStatus.completed) ...[
              const SizedBox(height: 12),
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  foregroundColor: Colors.orange,
                  side: const BorderSide(color: Colors.orange),
                  padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
                ),
                onPressed: onResetMatch,
                icon: const Icon(Icons.restart_alt),
                label: const Text('Reset Match'),
              ),
            ],
          ],
        ],
      ],
    );
  }

  Widget _buildCompetitorSelectionCard(
    BuildContext context,
    SparringParticipant participant,
    Set<String> selectedIds,
    bool isCompetitor1,
  ) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(8.0),
        child: Column(
          children: [
            Text(
              participant.name,
              style: TextStyle(
                fontWeight: FontWeight.bold,
                color: isCompetitor1 ? Colors.red : Colors.blue,
              ),
              overflow: TextOverflow.ellipsis,
            ),
            if (participant.roster.length > 1)
              TextButton(
                onPressed: () => onSelectAll(isCompetitor1),
                child: const Text('Select All'),
              ),
            ...participant.roster.map(
              (member) => CheckboxListTile(
                title: Text(member.name),
                value: selectedIds.contains(member.id),
                onChanged: (bool? value) {
                  if (value != null) {
                    onSelectionChanged(member.id, isCompetitor1, value);
                  }
                },
                dense: true,
                contentPadding: EdgeInsets.zero,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildScoringColumn(BuildContext context, bool isCompetitor1) {
    final color = isCompetitor1 ? Colors.red : Colors.blue;
    final roundNeverStarted = timeLeft == maxTime && !isRunning;
    final shouldDisable = isMatchEnded || roundNeverStarted;
    final warnings = isCompetitor1 ? match.team1Warnings : match.team2Warnings;
    final deductions = isCompetitor1 ? match.team1Deductions : match.team2Deductions;

    final pointButtons = Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        ElevatedButton(
          style: ElevatedButton.styleFrom(backgroundColor: color.shade100),
          onPressed: shouldDisable ? null : () => onAddPoints(1, isCompetitor1),
          child: const Text('+1 Point'),
        ),
        const SizedBox(height: 8),
        ElevatedButton(
          style: ElevatedButton.styleFrom(backgroundColor: color.shade200),
          onPressed: shouldDisable ? null : () => onAddPoints(2, isCompetitor1),
          child: const Text('+2 Points'),
        ),
        const SizedBox(height: 8),
        ElevatedButton(
          style: ElevatedButton.styleFrom(backgroundColor: color.shade300),
          onPressed: shouldDisable ? null : () => onAddPoints(3, isCompetitor1),
          child: const Text('+3 Points'),
        ),
      ],
    );

    final penaltyControls = _buildPenaltyControls(
      context,
      color,
      warnings,
      deductions,
      shouldDisable,
      isCompetitor1,
    );

    return Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.center,
      children: isCompetitor1
          ? [pointButtons, const SizedBox(width: 12), penaltyControls]
          : [penaltyControls, const SizedBox(width: 12), pointButtons],
    );
  }

  Widget _buildPenaltyControls(
    BuildContext context,
    MaterialColor color,
    int warnings,
    int deductions,
    bool shouldDisable,
    bool isCompetitor1,
  ) {
    return Container(
      width: 148,
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: Colors.grey.shade50,
        border: Border.all(color: color.shade300, width: 1.5),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Penalties',
            textAlign: TextAlign.center,
            style: Theme.of(
              context,
            ).textTheme.labelLarge?.copyWith(color: color.shade800, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 8),
          _buildPenaltyRow(
            count: warnings,
            countLabel: 'Contact',
            removeTooltip: 'Remove contact warning',
            actionLabel: '+ Contact',
            actionIcon: Icons.warning_amber_rounded,
            actionColor: Colors.orange,
            onRemove: shouldDisable || warnings == 0
                ? null
                : () => onUpdateWarnings(isCompetitor1, warnings - 1),
            onAdd: shouldDisable ? null : () => onUpdateWarnings(isCompetitor1, warnings + 1),
          ),
          const Divider(height: 16),
          _buildPenaltyRow(
            count: deductions,
            countLabel: 'Non-contact',
            removeTooltip: 'Remove non-contact warning',
            actionLabel: '+ Warning',
            actionIcon: Icons.report_gmailerrorred_outlined,
            actionColor: Colors.redAccent,
            onRemove: shouldDisable || deductions == 0
                ? null
                : () => onUpdateDeductions(isCompetitor1, deductions - 1),
            onAdd: shouldDisable ? null : () => onUpdateDeductions(isCompetitor1, deductions + 1),
          ),
        ],
      ),
    );
  }

  Widget _buildPenaltyRow({
    required int count,
    required String countLabel,
    required String removeTooltip,
    required String actionLabel,
    required IconData actionIcon,
    required Color actionColor,
    required VoidCallback? onRemove,
    required VoidCallback? onAdd,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(child: Text(countLabel)),
            _buildCountBadge(count),
          ],
        ),
        const SizedBox(height: 4),
        Row(
          children: [
            IconButton.filledTonal(
              tooltip: removeTooltip,
              onPressed: onRemove,
              icon: const Icon(Icons.undo, size: 18),
              visualDensity: VisualDensity.compact,
            ),
            const SizedBox(width: 6),
            Expanded(
              child: FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: actionColor,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  visualDensity: VisualDensity.compact,
                ),
                onPressed: onAdd,
                icon: Icon(actionIcon, size: 18),
                label: FittedBox(child: Text(actionLabel)),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildCountBadge(int count) {
    return Container(
      constraints: const BoxConstraints(minWidth: 28),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(color: Colors.black87, borderRadius: BorderRadius.circular(8)),
      child: Text(
        '$count',
        textAlign: TextAlign.center,
        style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
      ),
    );
  }
}
