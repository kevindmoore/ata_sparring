import 'dart:async';
import 'dart:io';

import 'package:auto_route/auto_route.dart';
import 'package:lumberdash/lumberdash.dart';
import 'package:flutter/material.dart';
import 'package:signals/signals_flutter.dart';
import 'package:sparring/models/models.dart';
import 'package:sparring/router/sparring_router.dart';
import 'package:sparring/services/external_display_helper.dart';
import 'package:sparring/signals/match_signal.dart';
import 'package:sparring/widgets/remote_mode_selector.dart';
import 'package:sparring/widgets/display_selection_dialog.dart';
import 'package:sparring/widgets/color_toggle_button.dart';
import 'package:sparring/services/tournament_foreground_service.dart';
import 'package:sparring/screens/scoring_widgets/scoreboard_widget.dart';
import 'package:ata_sparring/widgets/single_round_control_panel.dart';
import 'package:ata_sparring/signals/tournament_signal.dart';

@RoutePage()
class SingleRoundScoringScreen extends StatefulWidget {
  final String matchId;
  final String name1;
  final String name2;
  final SparringParticipant participant1;
  final SparringParticipant participant2;
  final VoidCallback? onStartSecondaryDisplay;
  final int? maxTime;
  final int? maxPoints;

  const SingleRoundScoringScreen({
    super.key,
    @PathParam('matchId') required this.matchId,
    required this.name1,
    required this.name2,
    required this.participant1,
    required this.participant2,
    this.onStartSecondaryDisplay,
    this.maxTime,
    this.maxPoints,
  });

  @override
  State<SingleRoundScoringScreen> createState() => _SingleRoundScoringScreenState();
}

class _SingleRoundScoringScreenState extends State<SingleRoundScoringScreen> {
  final _externalDisplay = ExternalDisplayHelper();
  late final _timeLeft = signal(widget.maxTime ?? 90);
  final _isRunning = signal(false);
  Timer? _timer;
  bool _isMatchEnded = false;
  String _matchEndMessage = '';
  Function? _colorEffectDispose;

  final Set<String> _selectedCompetitor1MemberIds = {};
  final Set<String> _selectedCompetitor2MemberIds = {};

  List<String> _displays = [];
  bool _isProjecting = false;
  int? _currentDisplayIndex;
  final List<String> _logs = [];
  final showDebugIcons = false;

  @override
  void initState() {
    super.initState();
    logMessage('========================================');
    logMessage(
      'SingleRoundScoringScreen initState: maxTime=${widget.maxTime}, maxPoints=${widget.maxPoints}',
    );
    logMessage('Match will end when either competitor reaches ${widget.maxPoints} points');
    logMessage('========================================');

    _getDisplays();
    _externalDisplay.refreshStatusListening();
    _externalDisplay.addStatusListener(_onDisplayChange);
    _checkConnectionStatus();

    TournamentForegroundService.initialize();

    // Sync color toggle changes to remote display
    _colorEffectDispose = effect(() {
      final useWhite = useWhiteInsteadOfBlueSignal.value;
      syncStateToRemote(
        timeLeft: _timeLeft.peek(),
        isMatchEnded: _isMatchEnded,
        matchEndMessage: _matchEndMessage,
        useWhiteInsteadOfBlue: useWhite,
      );
    });

    // Auto-select and start single matches (1v1)
    if (widget.participant1.roster.length == 1 && widget.participant2.roster.length == 1) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;

        setState(() {
          _selectedCompetitor1MemberIds.add(widget.participant1.roster.first.id);
          _selectedCompetitor2MemberIds.add(widget.participant2.roster.first.id);
        });

        final matches = matchesSignal.peek();
        final match = matches.firstWhere(
          (m) => m.id == widget.matchId,
          orElse: () => matches.first,
        );

        updateMatchActiveMembers(match.id, widget.participant1.roster, widget.participant2.roster);
      });
    }
  }

  Future<void> _checkConnectionStatus() async {
    final isProjecting = await _externalDisplay.isProjecting();
    if (isProjecting && mounted) {
      setState(() {
        _isProjecting = true;
        if (_displays.isNotEmpty) {
          _currentDisplayIndex = _displays.length - 1;
        }
      });
      Future.delayed(const Duration(milliseconds: 500), () {
        _syncToPresentation();
      });
    }
  }

  void _onDisplayChange(dynamic event) {
    if (event is Map) {
      final action = event['action'];
      if (action == 'log') {
        if (mounted) {
          setState(() {
            _logs.add('${DateTime.now().toString().split(' ').last}: ${event['value']}');
          });
        }
        return;
      } else if (action == 'reconnect_request') {
        if (_currentDisplayIndex != null) {
          _projectToDisplay(_currentDisplayIndex!);
        }
        return;
      }
    }
    _getDisplays();
  }

  Future<void> _getDisplays() async {
    final displays = await _externalDisplay.getScreen();
    if (mounted) {
      setState(() {
        _displays = displays;
      });
    }
  }

  void _showDisplaySelectionDialog() {
    _getDisplays();
    showDialog(
      context: context,
      builder: (context) {
        return DisplaySelectionDialog(
          displays: _displays,
          isProjecting: _isProjecting,
          currentDisplayIndex: _currentDisplayIndex,
          onStopProjecting: _stopProjecting,
          onProjectToDisplay: _projectToDisplay,
        );
      },
    );
  }

  void _projectToDisplay(int index) async {
    final displayString = _displays[index];
    int displayId;
    try {
      displayId = int.parse(displayString.split('.').first);
    } catch (e) {
      displayId = index;
    }

    await _externalDisplay.connect(routeName: '/presentation', displayId: displayId);

    if (mounted) {
      setState(() {
        _isProjecting = true;
        _currentDisplayIndex = index;
      });
      Future.delayed(const Duration(milliseconds: 500), () {
        _syncToPresentation();
      });
    }
  }

  void _stopProjecting() async {
    await _externalDisplay.disconnect();
    if (mounted) {
      setState(() {
        _isProjecting = false;
        _currentDisplayIndex = null;
      });
    }
  }

  void _syncToPresentation() {
    if (!_isProjecting) return;

    final matches = matchesSignal.peek();
    final match = matches.firstWhere(
      (m) => m.id == widget.matchId,
      orElse: () => const TeamMatch(id: 'not_found', type: MatchType.sparring),
    );

    if (match.id == 'not_found') return;

    // Calculate Superior Decision
    var isC1Superior = false;
    var isC2Superior = false;

    final scoreDiff = (match.team1Score - match.team2Score).abs();
    final threshold = match.type == MatchType.combatSparring ? 11 : 8;
    var showBanner = false;

    if (match.status == MatchStatus.completed) {
      if (scoreDiff >= threshold + 1) {
        showBanner = true;
      }
    } else if (_isMatchEnded) {
      if (scoreDiff >= threshold) {
        showBanner = true;
      }
    }

    if (showBanner) {
      if (match.team1Score > match.team2Score) {
        isC1Superior = true;
      } else {
        isC2Superior = true;
      }
    }

    // The HDMI monitor faces the audience while the scorekeeper is on the
    // opposite side of the ring — their left/right are physically mirrored.
    // Invert sidesSwapped so the correct competitor appears on each side
    // of the display as the audience sees it.
    final sidesSwapped = !sidesSwappedSignal.value;
    final redRoundScore = sidesSwapped
        ? (match.team2RoundScores[match.currentRound] ?? 0)
        : (match.team1RoundScores[match.currentRound] ?? 0);
    final redTotalScore = sidesSwapped ? match.team2Score : match.team1Score;
    final blueRoundScore = sidesSwapped
        ? (match.team1RoundScores[match.currentRound] ?? 0)
        : (match.team2RoundScores[match.currentRound] ?? 0);
    final blueTotalScore = sidesSwapped ? match.team1Score : match.team2Score;
    final redSuperior = sidesSwapped ? isC2Superior : isC1Superior;
    final blueSuperior = sidesSwapped ? isC1Superior : isC2Superior;

    final redName = sidesSwapped ? widget.name2 : widget.name1;
    final blueName = sidesSwapped ? widget.name1 : widget.name2;

    _externalDisplay.updateScoreboard(
      timer: _formatTime(_timeLeft.value),
      redRoundScore: redRoundScore.toString(),
      redTotalScore: redTotalScore.toString(),
      blueRoundScore: blueRoundScore.toString(),
      blueTotalScore: blueTotalScore.toString(),
      period: 'MATCH',
      redSuperior: redSuperior,
      blueSuperior: blueSuperior,
      isMatchEnded: _isMatchEnded,
      matchEndMessage: _matchEndMessage,
      redName: redName,
      blueName: blueName,
    );
  }

  @override
  void dispose() {
    TournamentForegroundService.stopService();
    _externalDisplay.removeStatusListener(_onDisplayChange);
    _colorEffectDispose?.call();
    _timer?.cancel();
    super.dispose();
  }

  void _toggleTimer() {
    if (_isMatchEnded) return;

    if (_isRunning.value) {
      _timer?.cancel();
      _isRunning.value = false;
      _syncToPresentation();
      syncStateToRemote(
        timeLeft: _timeLeft.value,
        isMatchEnded: _isMatchEnded,
        matchEndMessage: _matchEndMessage,
        useWhiteInsteadOfBlue: useWhiteInsteadOfBlueSignal.peek(),
      );
    } else {
      if (Platform.isAndroid) {
        TournamentForegroundService.startService();
      }

      _isRunning.value = true;
      _syncToPresentation();
      syncStateToRemote(
        timeLeft: _timeLeft.value,
        isMatchEnded: _isMatchEnded,
        matchEndMessage: _matchEndMessage,
        useWhiteInsteadOfBlue: useWhiteInsteadOfBlueSignal.peek(),
      );
      _timer = Timer.periodic(const Duration(seconds: 1), (timer) {
        if (_timeLeft.value > 0) {
          _timeLeft.value--;
          _syncToPresentation();
          syncStateToRemote(
            timeLeft: _timeLeft.value,
            isMatchEnded: _isMatchEnded,
            matchEndMessage: _matchEndMessage,
            useWhiteInsteadOfBlue: useWhiteInsteadOfBlueSignal.peek(),
          );
        } else {
          _timer?.cancel();
          _isRunning.value = false;
          if (mounted) {
            final match = matchesSignal.value.firstWhere((m) => m.id == widget.matchId);

            final c1RoundScore = match.team1RoundScores[match.currentRound] ?? 0;
            final c2RoundScore = match.team2RoundScores[match.currentRound] ?? 0;

            if (c1RoundScore == c2RoundScore) {
              logMessage(
                'SingleRoundScoringScreen: Time expired with TIED round scores ($c1RoundScore-$c2RoundScore), waiting for tie break',
              );
              setState(() {
                _matchEndMessage = 'SCORES TIED - Score to break the tie!';
              });
            } else {
              logMessage(
                'SingleRoundScoringScreen: Time expired with round scores $c1RoundScore-$c2RoundScore',
              );
              setState(() {
                _isMatchEnded = true;
                _matchEndMessage = 'TIME UP';
              });
            }

            _syncToPresentation();
            syncStateToRemote(
              timeLeft: _timeLeft.value,
              isMatchEnded: _isMatchEnded,
              matchEndMessage: _matchEndMessage,
              useWhiteInsteadOfBlue: useWhiteInsteadOfBlueSignal.peek(),
            );

            TournamentForegroundService.stopService();
          }
        }
      });
    }
  }

  void _resetTimer([bool sync = true]) {
    _timer?.cancel();
    _isRunning.value = false;
    _timeLeft.value = widget.maxTime ?? 90;
    setState(() {
      _isMatchEnded = false;
      _matchEndMessage = '';
    });
    if (sync) {
      _syncToPresentation();
      syncStateToRemote(
        timeLeft: _timeLeft.value,
        isMatchEnded: _isMatchEnded,
        matchEndMessage: _matchEndMessage,
        useWhiteInsteadOfBlue: useWhiteInsteadOfBlueSignal.peek(),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final matches = matchesSignal.watch(context);

    final match = matches.firstWhere(
      (m) => m.id == widget.matchId,
      orElse: () => const TeamMatch(id: 'not_found', type: MatchType.sparring),
    );

    if (match.id == 'not_found') {
      return Scaffold(
        appBar: AppBar(title: const Text('Scoring')),
        body: Center(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Text('Match not found'),
              const SizedBox(height: 16),
              Text('Looking for ID: ${widget.matchId}'),
            ],
          ),
        ),
      );
    }

    if (match.team2Id == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Match Details')),
        body: Center(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text('${widget.name1} has a BYE', style: Theme.of(context).textTheme.headlineMedium),
              const SizedBox(height: 20),
              const Text('Winner: Automatically Advanced'),
            ],
          ),
        ),
      );
    }

    void addPoints(int points, bool isCompetitor1) {
      if (_isMatchEnded) {
        logMessage('SingleRoundScoringScreen: Ignoring score - match has ended');
        return;
      }

      final currentRound = match.currentRound;
      final newC1Total = isCompetitor1 ? match.team1Score + points : match.team1Score;
      final newC2Total = !isCompetitor1 ? match.team2Score + points : match.team2Score;

      final c1RoundScore =
          (match.team1RoundScores[currentRound] ?? 0) + (isCompetitor1 ? points : 0);
      final c2RoundScore =
          (match.team2RoundScores[currentRound] ?? 0) + (!isCompetitor1 ? points : 0);

      updateMatchScore(match.id, newC1Total, newC2Total, currentRound, c1RoundScore, c2RoundScore);

      // Check if point limit reached
      logMessage('========================================');
      logMessage('SingleRoundScoringScreen: Point limit check:');
      logMessage('  maxPoints=${widget.maxPoints}');
      logMessage('  newC1Total=$newC1Total');
      logMessage('  newC2Total=$newC2Total');

      if (widget.maxPoints != null) {
        final limitReached = newC1Total >= widget.maxPoints! || newC2Total >= widget.maxPoints!;
        logMessage('  Limit reached? $limitReached');

        if (limitReached) {
          logMessage('SingleRoundScoringScreen: POINT LIMIT REACHED! Ending match.');
          logMessage('========================================');
          _timer?.cancel();
          _isRunning.value = false;
          if (mounted) {
            setState(() {
              _isMatchEnded = true;
              _matchEndMessage = 'POINT LIMIT REACHED';
            });
            TournamentForegroundService.stopService();
          }
        } else {
          logMessage('  Continue playing - limit not reached');
          logMessage('========================================');
        }
      }

      Future.delayed(Duration.zero, () {
        _syncToPresentation();
        syncStateToRemote(
          timeLeft: _timeLeft.value,
          isMatchEnded: _isMatchEnded,
          matchEndMessage: _matchEndMessage,
          useWhiteInsteadOfBlue: useWhiteInsteadOfBlueSignal.peek(),
        );
      });
    }

    void updateWarnings(bool isCompetitor1, int warnings) {
      final freshMatch = matchesSignal.value.firstWhere(
        (m) => m.id == match.id,
        orElse: () => match,
      );
      final currentWarnings = isCompetitor1 ? freshMatch.team1Warnings : freshMatch.team2Warnings;
      if (warnings > currentWarnings) {
        recordContactWarning(match.id, isCompetitor1);
      } else {
        updateMatchWarnings(match.id, isCompetitor1, warnings);
      }

      final updatedMatch = matchesSignal.value.firstWhere(
        (m) => m.id == match.id,
        orElse: () => freshMatch,
      );
      final updatedWarnings = isCompetitor1
          ? updatedMatch.team1Warnings
          : updatedMatch.team2Warnings;
      if (updatedWarnings >= 2) {
        final winnerId = isCompetitor1 ? updatedMatch.team2Id : updatedMatch.team1Id;
        if (winnerId != null) {
          _timer?.cancel();
          _isRunning.value = false;
          if (mounted) {
            setState(() {
              _isMatchEnded = true;
              _matchEndMessage = 'DISQUALIFIED';
            });
            TournamentForegroundService.stopService();
          }
          completeTournamentMatch(updatedMatch.id, winnerId);
        }
      }

      Future.delayed(Duration.zero, () {
        _syncToPresentation();
        syncStateToRemote(
          timeLeft: _timeLeft.value,
          isMatchEnded: _isMatchEnded,
          matchEndMessage: _matchEndMessage,
          useWhiteInsteadOfBlue: useWhiteInsteadOfBlueSignal.peek(),
        );
      });
    }

    void updateDeductions(bool isCompetitor1, int deductions) {
      final freshMatch = matchesSignal.value.firstWhere(
        (m) => m.id == match.id,
        orElse: () => match,
      );
      final currentDeductions = isCompetitor1
          ? freshMatch.team1Deductions
          : freshMatch.team2Deductions;
      if (deductions > currentDeductions) {
        recordNonContactWarning(match.id, isCompetitor1);
      } else {
        updateMatchDeductions(match.id, isCompetitor1, deductions);
      }
      Future.delayed(Duration.zero, () {
        _syncToPresentation();
        syncStateToRemote(
          timeLeft: _timeLeft.value,
          isMatchEnded: _isMatchEnded,
          matchEndMessage: _matchEndMessage,
          useWhiteInsteadOfBlue: useWhiteInsteadOfBlueSignal.peek(),
        );
      });
    }

    bool canStartMatch() {
      final roster1Size = widget.participant1.roster.length;
      final roster2Size = widget.participant2.roster.length;
      final requiredSelections = (roster1Size >= 3 && roster2Size >= 3) ? 3 : 1;

      return _selectedCompetitor1MemberIds.length >= requiredSelections &&
          _selectedCompetitor2MemberIds.length >= requiredSelections;
    }

    void startMatch() {
      if (!canStartMatch()) return;

      final c1Members = widget.participant1.roster
          .where((m) => _selectedCompetitor1MemberIds.contains(m.id))
          .toList();
      final c2Members = widget.participant2.roster
          .where((m) => _selectedCompetitor2MemberIds.contains(m.id))
          .toList();

      updateMatchActiveMembers(match.id, c1Members, c2Members);
    }

    void showScoreCorrectionDialog(
      BuildContext context,
      TeamMatch match,
      bool isCompetitor1,
      int currentScore,
    ) {
      final controller = TextEditingController(text: currentScore.toString());
      showDialog(
        context: context,
        builder: (context) => AlertDialog(
          title: Text('Correct Score for ${isCompetitor1 ? widget.name1 : widget.name2}'),
          content: TextField(
            controller: controller,
            keyboardType: TextInputType.number,
            autofocus: true,
            decoration: const InputDecoration(
              labelText: 'Score',
              helperText: 'Enter the correct score',
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
            TextButton(
              onPressed: () {
                final newScore = int.tryParse(controller.text);
                if (newScore != null && newScore >= 0) {
                  final diff = newScore - currentScore;
                  final newTotal = isCompetitor1
                      ? match.team1Score + diff
                      : match.team2Score + diff;

                  updateMatchScore(
                    match.id,
                    isCompetitor1 ? newTotal : match.team1Score,
                    !isCompetitor1 ? newTotal : match.team2Score,
                    match.currentRound,
                    isCompetitor1 ? newScore : (match.team1RoundScores[match.currentRound] ?? 0),
                    !isCompetitor1 ? newScore : (match.team2RoundScores[match.currentRound] ?? 0),
                  );
                  Future.delayed(Duration.zero, () {
                    _syncToPresentation();
                    syncStateToRemote(
                      timeLeft: _timeLeft.value,
                      isMatchEnded: _isMatchEnded,
                      matchEndMessage: _matchEndMessage,
                      useWhiteInsteadOfBlue: useWhiteInsteadOfBlueSignal.peek(),
                    );
                  });
                  Navigator.pop(context);
                }
              },
              child: const Text('Save'),
            ),
          ],
        ),
      );
    }

    final hasUnscoredChanges =
        !_isMatchEnded &&
        match.status != MatchStatus.completed &&
        (match.team1Score > 0 || match.team2Score > 0);

    return PopScope(
      canPop: !hasUnscoredChanges,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;

        final shouldLeave = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: const Text('Leave Match?'),
            content: const Text(
              'This match has scores but hasn\'t been completed. '
              'Leaving will reset the scores.',
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Stay')),
              TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Leave')),
            ],
          ),
        );

        if (shouldLeave == true && context.mounted) {
          // Reset scores since the match wasn't completed
          updateMatchScore(match.id, 0, 0, match.currentRound, 0, 0);
          context.router.pop();
        }
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text('${widget.name1} vs ${widget.name2}'),
          actions: [
            IconButton(
              icon: const Icon(Icons.cast),
              tooltip: 'Project to Screen',
              onPressed: _showDisplaySelectionDialog,
            ),
            IconButton(
              icon: const Icon(Icons.wifi_tethering),
              tooltip: 'Remote Control',
              onPressed: () async {
                final router = context.router;
                final result = await showDialog(
                  context: context,
                  builder: (context) => const RemoteModeSelector(),
                );

                if (result == RemoteModeSelectorResult.navigateToDisplay) {
                  if (mounted) {
                    router.push(const RemoteDisplayRoute());
                  }
                }
              },
            ),
            ColorToggleButton(
              useWhiteInsteadOfBlue: useWhiteInsteadOfBlueSignal,
              showLabel: false,
              iconSize: 24,
              padding: const EdgeInsets.all(8),
            ),
            IconButton(
              icon: const Icon(Icons.help_outline),
              onPressed: () {
                showDialog(
                  context: context,
                  builder: (context) => AlertDialog(
                    title: const Text('Scoring Help'),
                    content: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text('• Tap "Start Match" to begin.'),
                        const SizedBox(height: 8),
                        const Text('• Use +1, +2, +3 buttons to score.'),
                        const SizedBox(height: 8),
                        const Text('• Tap the score number to manually edit it.'),
                        const SizedBox(height: 8),
                        const Text(
                          '• Superior Decision: +1 Total Point if diff ≥ 8 (Sparring) / 11 (Combat).',
                        ),
                        if (widget.maxPoints != null || widget.maxTime != null) ...[
                          const SizedBox(height: 16),
                          const Text(
                            'Match Limits:',
                            style: TextStyle(fontWeight: FontWeight.bold),
                          ),
                          if (widget.maxTime != null)
                            Text('• Time: ${widget.maxTime! ~/ 60} minute(s)'),
                          if (widget.maxPoints != null)
                            Text('• Points: ${widget.maxPoints} points'),
                        ],
                      ],
                    ),
                    actions: [
                      TextButton(
                        onPressed: () => Navigator.pop(context),
                        child: const Text('Got it'),
                      ),
                    ],
                  ),
                );
              },
            ),
          ],
        ),
        body: SingleChildScrollView(
          padding: const EdgeInsets.only(left: 16, right: 16, top: 16, bottom: 100),
          child: Column(
            children: [
              ScoreboardWidget(
                match: match,
                name1: widget.name1,
                name2: widget.name2,
                timeLeft: _timeLeft.watch(context),
                isMatchEnded: _isMatchEnded,
                matchEndMessage: _matchEndMessage,
                sidesSwapped: sidesSwappedSignal.watch(context),
                useWhiteInsteadOfBlue: useWhiteInsteadOfBlueSignal.watch(context),
                onSidesSwap: () {
                  sidesSwappedSignal.value = !sidesSwappedSignal.value;
                  syncStateToRemote(
                    timeLeft: _timeLeft.value,
                    isMatchEnded: _isMatchEnded,
                    matchEndMessage: _matchEndMessage,
                    sidesSwapped: sidesSwappedSignal.value,
                    useWhiteInsteadOfBlue: useWhiteInsteadOfBlueSignal.peek(),
                  );
                },
                onScoreCorrection: (isCompetitor1, currentScore) =>
                    showScoreCorrectionDialog(context, match, isCompetitor1, currentScore),
              ),
              SingleRoundControlPanel(
                match: match,
                participant1: widget.participant1,
                participant2: widget.participant2,
                isRunning: _isRunning.watch(context),
                isMatchEnded: _isMatchEnded,
                timeLeft: _timeLeft.watch(context),
                maxTime: widget.maxTime ?? 90,
                selectedCompetitor1MemberIds: _selectedCompetitor1MemberIds,
                selectedCompetitor2MemberIds: _selectedCompetitor2MemberIds,
                sidesSwapped: sidesSwappedSignal.watch(context),
                onToggleTimer: _toggleTimer,
                onResetTimer: _resetTimer,
                onAddPoints: addPoints,
                onUpdateWarnings: updateWarnings,
                onUpdateDeductions: updateDeductions,
                onStartMatch: startMatch,
                onEndMatch: () async {
                  final c1RoundScore = match.team1RoundScores[match.currentRound] ?? 0;
                  final c2RoundScore = match.team2RoundScores[match.currentRound] ?? 0;
                  logMessage(
                    'SingleRoundScoringScreen.onEndMatch: round ${match.currentRound} scores: $c1RoundScore-$c2RoundScore, total: ${match.team1Score}-${match.team2Score}',
                  );

                  // Prevent ending match if current round scores are tied
                  if (c1RoundScore == c2RoundScore) {
                    logMessage(
                      'SingleRoundScoringScreen.onEndMatch: ROUND SCORES ARE TIED - blocking',
                    );
                    if (context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text(
                            'Cannot end match with a tie. Continue playing to determine a winner.',
                          ),
                          duration: Duration(seconds: 3),
                          backgroundColor: Colors.orange,
                        ),
                      );
                    }
                    return;
                  }

                  final winnerId = match.team1Score > match.team2Score
                      ? match.team1Id
                      : match.team2Id;
                  completeTournamentMatch(match.id, winnerId!);
                  _syncToPresentation();
                  syncStateToRemote(
                    timeLeft: _timeLeft.value,
                    isMatchEnded: _isMatchEnded,
                    matchEndMessage: _matchEndMessage,
                    useWhiteInsteadOfBlue: useWhiteInsteadOfBlueSignal.peek(),
                  );

                  // Check if tournament is now complete and send results to displays
                  _sendTournamentResultsIfComplete();

                  if (context.mounted) {
                    context.router.pop();
                  }
                },
                onResetMatch: () async {
                  final shouldReset = await showDialog<bool>(
                    context: context,
                    builder: (ctx) => AlertDialog(
                      title: const Text('Reset Match?'),
                      content: const Text(
                        'This will undo the result, zero the scores, and remove '
                        'the winner from any later rounds. The match can then be replayed.',
                      ),
                      actions: [
                        TextButton(
                          onPressed: () => Navigator.pop(ctx, false),
                          child: const Text('Cancel'),
                        ),
                        TextButton(
                          style: TextButton.styleFrom(foregroundColor: Colors.orange),
                          onPressed: () => Navigator.pop(ctx, true),
                          child: const Text('Reset'),
                        ),
                      ],
                    ),
                  );
                  if (shouldReset == true && context.mounted) {
                    resetTournamentMatch(match.id);
                    _resetTimer(false); // reset local timer without syncing
                    setState(() {
                      _isMatchEnded = false;
                      _matchEndMessage = '';
                    });
                  }
                },
                onSelectionChanged: (memberId, isCompetitor1, isSelected) {
                  setState(() {
                    if (isCompetitor1) {
                      if (isSelected) {
                        _selectedCompetitor1MemberIds.add(memberId);
                      } else {
                        _selectedCompetitor1MemberIds.remove(memberId);
                      }
                    } else {
                      if (isSelected) {
                        _selectedCompetitor2MemberIds.add(memberId);
                      } else {
                        _selectedCompetitor2MemberIds.remove(memberId);
                      }
                    }
                  });
                },
                onSelectAll: (isCompetitor1) {
                  setState(() {
                    if (isCompetitor1) {
                      _selectedCompetitor1MemberIds.clear();
                      _selectedCompetitor1MemberIds.addAll(
                        widget.participant1.roster.map((m) => m.id),
                      );
                    } else {
                      _selectedCompetitor2MemberIds.clear();
                      _selectedCompetitor2MemberIds.addAll(
                        widget.participant2.roster.map((m) => m.id),
                      );
                    }
                  });
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _sendTournamentResultsIfComplete() {
    final competitors = competitorsSignal.peek();
    final first = competitors.where((c) => c.placement == 1).firstOrNull;
    final second = competitors.where((c) => c.placement == 2).firstOrNull;
    final third = competitors.where((c) => c.placement == 3).firstOrNull;
    final fourth = competitors.where((c) => c.placement == 4).firstOrNull;

    // Only send if at least 1st and 2nd place are determined
    if (first == null || second == null) return;

    logMessage('Sending tournament results to displays: 1st=${first.name}, 2nd=${second.name}');

    // Send to native HDMI display
    if (_isProjecting) {
      _externalDisplay.showTournamentResults(
        firstPlace: first.name,
        secondPlace: second.name,
        thirdPlace: third?.name ?? '',
        fourthPlace: fourth?.name ?? '',
      );
    }

    // Send to remote WiFi display
    syncTournamentResultsToRemote(
      firstPlace: first.name,
      secondPlace: second.name,
      thirdPlace: third?.name,
      fourthPlace: fourth?.name,
    );
  }

  String _formatTime(int seconds) {
    final minutes = seconds ~/ 60;
    final remainingSeconds = seconds % 60;
    return '${minutes.toString().padLeft(2, '0')}:${remainingSeconds.toString().padLeft(2, '0')}';
  }
}
