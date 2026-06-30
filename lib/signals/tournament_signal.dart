import 'dart:math';

import 'package:signals/signals.dart';
import 'package:sparring/sparring.dart';
import 'package:uuid/uuid.dart';
import 'package:lumberdash/lumberdash.dart';

// Re-export sparring package signals to avoid duplication
// These ARE the sparring package's signals, not separate instances
export 'package:sparring/sparring.dart'
    show
        matchesSignal,
        activeMatchIdSignal,
        Competitor,
        ChampionshipTitle,
        ChampionshipRecord,
        DivisionType;

const _uuid = Uuid();

/// Competitors signal - the list of all competitors in the tournament
final competitorsSignal = signal<List<Competitor>>([]);

/// Division type signal - determines how byes are assigned
final divisionTypeSignal = signal<DivisionType>(DivisionType.recreational);

/// Add a new competitor
void addCompetitor(String name) {
  if (name.trim().isEmpty) return;

  final competitor = Competitor(id: _uuid.v4(), name: name.trim());

  competitorsSignal.value = [...competitorsSignal.value, competitor];
  _saveData();
  logMessage('Added competitor: $name');
}

/// Update an existing competitor
void updateCompetitor(Competitor competitor) {
  final currentCompetitors = competitorsSignal.value;
  final index = currentCompetitors.indexWhere((c) => c.id == competitor.id);

  if (index != -1) {
    final updatedList = [...currentCompetitors];
    updatedList[index] = competitor;
    competitorsSignal.value = updatedList;
    _saveData();
    logMessage('Updated competitor: ${competitor.name}');
  }
}

/// Delete a competitor
void deleteCompetitor(String id) {
  competitorsSignal.value = competitorsSignal.value.where((c) => c.id != id).toList();
  _saveData();
  logMessage('Deleted competitor: $id');
}

/// Sort competitors by championship hierarchy for bye assignment
/// Returns list of competitors sorted by: World Champions (newest first),
/// District/Pan-Am Champions, State Champions, then others
List<Competitor> _sortByChampionshipHierarchy(List<Competitor> competitors) {
  final divisionType = divisionTypeSignal.value;

  // For non-champion divisions, return in original order (will be shuffled if needed)
  if (divisionType != DivisionType.champion) {
    return List.from(competitors);
  }

  // Separate competitors by championship level
  final worldChampions = <Competitor>[];
  final districtPanAmChampions = <Competitor>[];
  final stateChampions = <Competitor>[];
  final others = <Competitor>[];

  for (final competitor in competitors) {
    final record = competitor.championshipRecord;

    // Only count championships if wearing champion uniform
    if (record != null && record.wearingChampionUniform) {
      switch (record.title) {
        case ChampionshipTitle.world:
          worldChampions.add(competitor);
          break;
        case ChampionshipTitle.district:
        case ChampionshipTitle.panAm:
          districtPanAmChampions.add(competitor);
          break;
        case ChampionshipTitle.state:
          stateChampions.add(competitor);
          break;
        case ChampionshipTitle.none:
          others.add(competitor);
          break;
      }
    } else {
      others.add(competitor);
    }
  }

  // Sort each group by year (most recent first)
  worldChampions.sort(
    (a, b) => (b.championshipRecord?.year ?? 0).compareTo(a.championshipRecord?.year ?? 0),
  );
  districtPanAmChampions.sort(
    (a, b) => (b.championshipRecord?.year ?? 0).compareTo(a.championshipRecord?.year ?? 0),
  );
  stateChampions.sort(
    (a, b) => (b.championshipRecord?.year ?? 0).compareTo(a.championshipRecord?.year ?? 0),
  );

  // Combine in hierarchy order
  return [...worldChampions, ...districtPanAmChampions, ...stateChampions, ...others];
}

/// Attempts to avoid placing same-school competitors in the same Round 1 match.
/// Seeded (bye) positions are locked and never moved.
/// Swaps are best-effort: if no valid swap exists the original placement stands.
void _avoidSameSchoolMatchups(List<Team?> bracketPositions, List<int> byePositions) {
  final n = bracketPositions.length;

  // Pairs of adjacent positions form R1 matches: (0,1), (2,3), (4,5) …
  for (var i = 0; i < n - 1; i += 2) {
    final a = bracketPositions[i];
    final b = bracketPositions[i + 1];
    if (a == null || b == null) continue;

    final schoolA = a.roster.firstOrNull?.schoolAffiliation;
    final schoolB = b.roster.firstOrNull?.schoolAffiliation;

    // No conflict if either has no school or they differ
    if (schoolA == null || schoolA.isEmpty || schoolA != schoolB) continue;

    // Try to find a swap partner — a position that:
    //  • is NOT in a seeded (bye) slot
    //  • is in a different R1 match pair
    //  • if swapped with position i+1, the new opponent differs from schoolA
    var swapped = false;
    for (var j = 0; j < n && !swapped; j++) {
      if (j == i || j == i + 1) continue; // same pair
      if (byePositions.contains(j)) continue; // never move a seed
      final candidate = bracketPositions[j];
      if (candidate == null) continue;

      // Who would be the opponent of `candidate` after the swap?
      final partnerIdx = (j % 2 == 0) ? j + 1 : j - 1;
      final partner = (partnerIdx >= 0 && partnerIdx < n) ? bracketPositions[partnerIdx] : null;

      final candidateSchool = candidate.roster.firstOrNull?.schoolAffiliation;
      final partnerSchool = partner?.roster.firstOrNull?.schoolAffiliation;

      // After swap: position i+1 gets `candidate` who must differ from schoolA
      final newPairOk =
          candidateSchool == null || candidateSchool.isEmpty || candidateSchool != schoolA;

      // After swap: `candidate`'s new partner (the old j-partner) must differ
      // from candidate's school
      final newCandidatePairOk =
          partnerSchool == null ||
          partnerSchool.isEmpty ||
          candidateSchool == null ||
          candidateSchool.isEmpty ||
          candidateSchool != partnerSchool;

      if (newPairOk && newCandidatePairOk) {
        // Perform the swap: move candidate to position i+1, send b to slot j
        bracketPositions[i + 1] = candidate;
        bracketPositions[j] = b;
        logMessage(
          '_avoidSameSchoolMatchups: swapped ${b.name} (pos ${i + 1}) ↔ ${candidate.name} (pos $j) to separate same-school pair',
        );
        swapped = true;
      }
    }

    if (!swapped) {
      logMessage(
        '_avoidSameSchoolMatchups: could not separate ${a.name} and ${b.name} (same school "$schoolA") — no valid swap found',
      );
    }
  }
}

/// Generate tournament brackets from competitors
void generateBrackets() {
  final competitors = competitorsSignal.value;
  if (competitors.length < 2) {
    logMessage('Cannot generate brackets: need at least 2 competitors');
    return;
  }

  // Clear any existing placements when generating new brackets
  final clearedCompetitors = competitors.map((c) => c.copyWith(placement: null)).toList();
  competitorsSignal.value = clearedCompetitors;

  // Sort competitors by championship hierarchy (for champion division)
  final sortedCompetitors = _sortByChampionshipHierarchy(clearedCompetitors);

  // Convert each competitor to a single-member Team
  final teams = sortedCompetitors.map((competitor) {
    return Team(
      id: competitor.id,
      name: competitor.name,
      roster: [competitor], // Single competitor in roster
    );
  }).toList();

  // Generate brackets for both match types
  final sparringMatches = _generateBracketForType(teams, MatchType.sparring);
  final combatMatches = _generateBracketForType(teams, MatchType.combatSparring);

  matchesSignal.value = [...sparringMatches, ...combatMatches];

  // Explicitly save matches since persistence might not trigger immediately
  StorageService.saveMatches(matchesSignal.value);

  _saveData(); // Save competitors

  logMessage(
    'Generated ${sparringMatches.length} sparring and ${combatMatches.length} combat matches',
  );
  logMessage('Matches saved: ${matchesSignal.value.length} total');
}

/// Get seed positions for byes in proper ATA order
List<int> _getSeedPositions(int bracketSize, int numByes) {
  final positions = <int>[];
  if (numByes == 0) return positions;

  // 1st bye: Top position (bracket slot 0)
  positions.add(0);

  if (numByes > 1) {
    // 2nd bye: Bottom position (last bracket slot)
    positions.add(bracketSize - 1);
  }

  if (numByes > 2) {
    // 3rd bye: Middle position
    positions.add(bracketSize ~/ 2);
  }

  if (numByes > 3) {
    // 4th bye: Quarter position
    positions.add(bracketSize ~/ 4);
  }

  // Additional byes distributed throughout bracket
  if (numByes > 4) {
    final remainingPositions = <int>[];
    for (var i = 0; i < bracketSize; i++) {
      if (!positions.contains(i)) {
        remainingPositions.add(i);
      }
    }
    // Take evenly distributed positions
    final step = remainingPositions.length ~/ (numByes - 4);
    for (var i = 4; i < numByes && i - 4 < remainingPositions.length; i++) {
      positions.add(remainingPositions[(i - 4) * step]);
    }
  }

  return positions;
}

/// Generate bracket matches for a specific match type
List<TeamMatch> _generateBracketForType(List<Team> teams, MatchType type) {
  final matches = <TeamMatch>[];
  final numTeams = teams.length;

  // Find next power of 2
  var bracketSize = 1;
  while (bracketSize < numTeams) {
    bracketSize *= 2;
  }

  // Calculate number of rounds needed
  var numRounds = 0;
  var p = bracketSize;
  while (p > 1) {
    p ~/= 2;
    numRounds++;
  }

  // Calculate byes: teams that skip round 1
  final numByes = bracketSize - numTeams;

  // Get bye seed positions
  final byePositions = _getSeedPositions(bracketSize, numByes);

  // Create array for bracket positions
  final bracketPositions = List<Team?>.filled(bracketSize, null);

  // Place teams with byes in seed positions (first numByes teams are seeded)
  for (var i = 0; i < numByes && i < teams.length; i++) {
    if (i < byePositions.length) {
      bracketPositions[byePositions[i]] = teams[i];
    }
  }

  // Place remaining teams in available positions (avoiding same school if possible)
  final remainingTeams = teams.sublist(numByes);
  final availablePositions = <int>[];
  for (var i = 0; i < bracketSize; i++) {
    if (bracketPositions[i] == null) {
      availablePositions.add(i);
    }
  }

  // Shuffle available positions so non-seeded competitors are placed randomly.
  // Seeded bye positions are already fixed; this only randomizes the rest.
  availablePositions.shuffle(Random());

  for (var i = 0; i < remainingTeams.length && i < availablePositions.length; i++) {
    bracketPositions[availablePositions[i]] = remainingTeams[i];
  }

  // Attempt to avoid same-school first-round matchups.
  // Seeded (bye) positions are never moved.
  _avoidSameSchoolMatchups(bracketPositions, byePositions);

  // Create matches from bracket positions
  final matchCount = bracketSize ~/ 2;
  for (var i = 0; i < matchCount; i++) {
    final pos1 = i * 2;
    final pos2 = i * 2 + 1;

    final team1 = bracketPositions[pos1];
    final team2 = bracketPositions[pos2];

    // Only create match if at least one team is assigned
    if (team1 != null || team2 != null) {
      var status = MatchStatus.pending;
      String? winnerId;

      // Check if this is a bye match
      if (team1 != null && team2 == null) {
        status = MatchStatus.completed;
        winnerId = team1.id;
      } else if (team1 == null && team2 != null) {
        status = MatchStatus.completed;
        winnerId = team2.id;
      }

      // Team1 is always Red; team2 is White.
      // For BYE matches, only assign if a real competitor occupies team1.
      final redTeamId = team1?.id;

      matches.add(
        TeamMatch(
          id: _uuid.v4(),
          team1Id: team1?.id ?? (team2 != null ? byeId : null),
          team2Id: team2?.id ?? (team1 != null ? byeId : null),
          name1: team1?.name ?? (team2 != null ? 'BYE' : null),
          name2: team2?.name ?? (team1 != null ? 'BYE' : null),
          status: status,
          winnerId: winnerId,
          currentRound: 1,
          type: type,
          tournamentRound: 1,
          bracketIndex: i,
          redTeamId: redTeamId,
        ),
      );
    }
  }

  // Create placeholder matches for subsequent rounds
  var currentMatchCount = matchCount;
  for (var r = 2; r <= numRounds; r++) {
    currentMatchCount ~/= 2;
    for (var i = 0; i < currentMatchCount; i++) {
      matches.add(TeamMatch(id: _uuid.v4(), type: type, tournamentRound: r, bracketIndex: i));
    }
  }

  // Add 3rd place consolation match (only if there are 4+ competitors)
  if (numTeams >= 4) {
    matches.add(
      TeamMatch(
        id: _uuid.v4(),
        type: type,
        tournamentRound: numRounds, // Same round as finals
        bracketIndex: -1, // Special index for 3rd place match
      ),
    );
    logMessage('Added 3rd place consolation match for $type');
  }

  // Auto-advance BYE matches (this will recursively handle cascading BYEs)
  final byeMatches = matches
      .where((m) => m.status == MatchStatus.completed && (m.team1Id == byeId || m.team2Id == byeId))
      .toList();

  for (final byeMatch in byeMatches) {
    final winnerName = byeMatch.winnerId == byeMatch.team1Id ? byeMatch.name1 : byeMatch.name2;
    logMessage('Auto-advancing $winnerName past BYE in round ${byeMatch.tournamentRound}');
    _advanceWinner(matches, byeMatch);
  }

  return matches;
}

/// Populate the 3rd place match when both semi-finals are complete
void _populateThirdPlaceMatch(List<TeamMatch> matches, TeamMatch completedMatch) {
  // Only process if this was a semi-final match
  final maxRound = matches
      .where((m) => m.type == completedMatch.type)
      .map((m) => m.tournamentRound)
      .reduce((a, b) => a > b ? a : b);

  final semiFinalsRound = maxRound - 1;
  if (completedMatch.tournamentRound != semiFinalsRound) {
    return; // Not a semi-final
  }

  // Find all semi-final matches
  final semiFinalsMatches = matches
      .where((m) => m.type == completedMatch.type && m.tournamentRound == semiFinalsRound)
      .toList();

  // Check if all semi-finals are complete
  final allSemiFinalsComplete = semiFinalsMatches.every(
    (m) => m.status == MatchStatus.completed && m.winnerId != null,
  );

  if (!allSemiFinalsComplete) {
    return; // Wait for all semi-finals to complete
  }

  logMessage('_populateThirdPlaceMatch: Both semi-finals complete, populating 3rd place match');

  // Find the 3rd place match
  final thirdPlaceMatch = matches.firstWhere(
    (m) => m.type == completedMatch.type && m.bracketIndex == -1,
    orElse: () => matches.first,
  );

  if (thirdPlaceMatch.bracketIndex != -1) {
    logMessage('_populateThirdPlaceMatch: No 3rd place match found');
    return; // No 3rd place match exists
  }

  // Get the losers from semi-finals
  final losers = <String, String>{}; // id -> name
  for (final match in semiFinalsMatches) {
    final loserId = match.team1Id == match.winnerId ? match.team2Id : match.team1Id;
    final loserName = match.team1Id == match.winnerId ? match.name2 : match.name1;

    if (loserId != null && loserId != byeId && loserName != null) {
      losers[loserId] = loserName;
    }
  }

  if (losers.length != 2) {
    logMessage('_populateThirdPlaceMatch: Expected 2 losers, found ${losers.length}');
    return;
  }

  final loserIds = losers.keys.toList();
  final loserNames = losers.values.toList();

  // Update the 3rd place match with the losers
  final index = matches.indexOf(thirdPlaceMatch);
  matches[index] = thirdPlaceMatch.copyWith(
    team1Id: loserIds[0],
    team2Id: loserIds[1],
    name1: loserNames[0],
    name2: loserNames[1],
  );

  logMessage(
    '_populateThirdPlaceMatch: 3rd place match set - ${loserNames[0]} vs ${loserNames[1]}',
  );
}

/// Advance the winner of a match to the next round
void _advanceWinner(List<TeamMatch> matches, TeamMatch completedMatch) {
  if (completedMatch.winnerId == null) {
    logMessage('_advanceWinner: No winnerId, skipping advancement');
    return;
  }

  // Find next round match
  final nextRound = completedMatch.tournamentRound + 1;
  final nextBracketIndex = completedMatch.bracketIndex ~/ 2;

  final nextMatch = matches.firstWhere(
    (m) =>
        m.type == completedMatch.type &&
        m.tournamentRound == nextRound &&
        m.bracketIndex == nextBracketIndex,
    orElse: () => completedMatch, // Return same if not found (finals)
  );

  if (nextMatch.id != completedMatch.id) {
    final index = matches.indexOf(nextMatch);
    final isTopSlot = completedMatch.bracketIndex % 2 == 0;
    final winnerName = completedMatch.winnerId == completedMatch.team1Id
        ? completedMatch.name1
        : completedMatch.name2;

    logMessage(
      '_advanceWinner: Advancing $winnerName to round $nextRound, bracket $nextBracketIndex (${isTopSlot ? 'top' : 'bottom'} slot)',
    );

    matches[index] = isTopSlot
        ? nextMatch.copyWith(team1Id: completedMatch.winnerId, name1: winnerName)
        : nextMatch.copyWith(team2Id: completedMatch.winnerId, name2: winnerName);

    // Check if the next match is now a BYE match and auto-complete it
    final updatedNextMatch = matches[index];
    if (updatedNextMatch.team1Id != null && updatedNextMatch.team2Id == byeId) {
      // Team 1 vs BYE - auto-advance team 1
      logMessage(
        '_advanceWinner: Auto-advancing ${updatedNextMatch.name1} past BYE in round $nextRound',
      );
      matches[index] = updatedNextMatch.copyWith(
        status: MatchStatus.completed,
        winnerId: updatedNextMatch.team1Id,
        team1Score: 0,
        team2Score: 0,
      );
      // Recursively advance this winner
      _advanceWinner(matches, matches[index]);
    } else if (updatedNextMatch.team1Id == byeId && updatedNextMatch.team2Id != null) {
      // BYE vs Team 2 - auto-advance team 2
      logMessage(
        '_advanceWinner: Auto-advancing ${updatedNextMatch.name2} past BYE in round $nextRound',
      );
      matches[index] = updatedNextMatch.copyWith(
        status: MatchStatus.completed,
        winnerId: updatedNextMatch.team2Id,
        team1Score: 0,
        team2Score: 0,
      );
      // Recursively advance this winner
      _advanceWinner(matches, matches[index]);
    }
  } else {
    logMessage('_advanceWinner: This was the finals, no next round');
  }
}

/// Complete a tournament match and advance the winner to the next round
void completeTournamentMatch(String matchId, String winnerId) {
  logMessage('completeTournamentMatch: matchId=$matchId, winnerId=$winnerId');

  // Complete the match using sparring package function
  completeTeamMatch(matchId, winnerId);

  // Get the updated matches list
  final matches = matchesSignal.value.toList();

  // Find the completed match
  final completedMatch = matches.firstWhere((m) => m.id == matchId, orElse: () => matches.first);

  if (completedMatch.id != matchId) {
    logMessage('completeTournamentMatch: Match not found');
    return;
  }

  logMessage(
    'completeTournamentMatch: Match completed - ${completedMatch.name1} vs ${completedMatch.name2}, winner: $winnerId',
  );

  // Advance the winner to the next round
  _advanceWinner(matches, completedMatch);

  // Check if this completed a semi-final and populate 3rd place match if needed
  _populateThirdPlaceMatch(matches, completedMatch);

  // Update the matches signal
  matchesSignal.value = matches;

  // Save the updated matches
  StorageService.saveMatches(matches);

  logMessage('completeTournamentMatch: Winner advanced and saved');

  // Check if this was a finals or 3rd place match and calculate placements
  _calculatePlacementsIfComplete(completedMatch.type);
}

/// Calculate and assign placements (1st, 2nd, 3rd, 4th) when a bracket is complete
void _calculatePlacementsIfComplete(MatchType matchType) {
  final matches = matchesSignal.value.where((m) => m.type == matchType).toList();

  if (matches.isEmpty) {
    logMessage('_calculatePlacementsIfComplete: No matches found for $matchType');
    return;
  }

  // Find the highest tournament round (finals)
  final maxRound = matches.map((m) => m.tournamentRound).reduce((a, b) => a > b ? a : b);

  // Find the finals match
  final finalsMatch = matches.firstWhere(
    (m) => m.tournamentRound == maxRound && m.bracketIndex == 0,
    orElse: () => matches.first,
  );

  // Find the 3rd place match
  final thirdPlaceMatch = matches.firstWhere(
    (m) => m.type == matchType && m.bracketIndex == -1,
    orElse: () => matches.first,
  );

  // Only calculate placements if both finals and 3rd place match are complete
  final finalsComplete =
      finalsMatch.status == MatchStatus.completed && finalsMatch.winnerId != null;
  final thirdPlaceExists = thirdPlaceMatch.bracketIndex == -1;
  final thirdPlaceComplete =
      thirdPlaceExists &&
      thirdPlaceMatch.status == MatchStatus.completed &&
      thirdPlaceMatch.winnerId != null;

  logMessage(
    '_calculatePlacementsIfComplete: finalsComplete=$finalsComplete, thirdPlaceExists=$thirdPlaceExists, thirdPlaceComplete=$thirdPlaceComplete',
  );

  // If 3rd place match exists but isn't complete, wait for it
  if (thirdPlaceExists && !thirdPlaceComplete) {
    logMessage('_calculatePlacementsIfComplete: Waiting for 3rd place match to complete');
    return;
  }

  // If finals isn't complete, don't calculate anything
  if (!finalsComplete) {
    logMessage('_calculatePlacementsIfComplete: Waiting for finals to complete');
    return;
  }

  logMessage(
    '_calculatePlacementsIfComplete: Finals complete for $matchType, calculating placements',
  );

  // Determine 2nd place (loser of finals)
  final secondPlaceId = finalsMatch.team1Id == finalsMatch.winnerId
      ? finalsMatch.team2Id
      : finalsMatch.team1Id;

  String? thirdPlaceId;
  String? fourthPlaceId;

  if (thirdPlaceComplete) {
    // 3rd place match was played
    thirdPlaceId = thirdPlaceMatch.winnerId;
    fourthPlaceId = thirdPlaceMatch.team1Id == thirdPlaceMatch.winnerId
        ? thirdPlaceMatch.team2Id
        : thirdPlaceMatch.team1Id;
    logMessage('  3rd place match: ${thirdPlaceMatch.name1} vs ${thirdPlaceMatch.name2}');
  } else {
    // No 3rd place match (less than 4 competitors), assign 3rd to semi-final losers
    final semiFinalsRound = maxRound - 1;
    if (semiFinalsRound >= 1) {
      final semiFinalsMatches = matches
          .where((m) => m.tournamentRound == semiFinalsRound && m.status == MatchStatus.completed)
          .toList();

      for (final match in semiFinalsMatches) {
        if (match.winnerId != null) {
          final loserId = match.team1Id == match.winnerId ? match.team2Id : match.team1Id;
          if (loserId != null && loserId != byeId) {
            thirdPlaceId = loserId; // Just assign to first loser found
            break;
          }
        }
      }
    }
  }

  // Update competitor placements
  final competitors = competitorsSignal.value;
  final updatedCompetitors = competitors.map((competitor) {
    // 1st place - winner of finals
    if (competitor.id == finalsMatch.winnerId) {
      logMessage('  ${competitor.name} - 1st place');
      return competitor.copyWith(placement: 1);
    }
    // 2nd place - loser of finals
    else if (competitor.id == secondPlaceId) {
      logMessage('  ${competitor.name} - 2nd place');
      return competitor.copyWith(placement: 2);
    }
    // 3rd place - winner of 3rd place match
    else if (thirdPlaceId != null && competitor.id == thirdPlaceId) {
      logMessage('  ${competitor.name} - 3rd place');
      return competitor.copyWith(placement: 3);
    }
    // 4th place - loser of 3rd place match
    else if (fourthPlaceId != null && competitor.id == fourthPlaceId) {
      logMessage('  ${competitor.name} - 4th place');
      return competitor.copyWith(placement: 4);
    }
    return competitor;
  }).toList();

  competitorsSignal.value = updatedCompetitors;

  // Save the updated competitors
  _saveData();

  logMessage('_calculatePlacementsIfComplete: Placements calculated and saved');
}

/// Swap a competitor into a specific slot of a Round 1 match.
/// Handles competitors who were auto-advanced past BYEs by cascading
/// changes through later rounds.
/// [matchId] - the target match to modify
/// [slot] - 1 for team1, 2 for team2
/// [newCompetitorId] - the competitor to place in that slot
void swapMatchCompetitor(String matchId, int slot, String newCompetitorId) {
  final matches = matchesSignal.value.toList();
  final competitors = competitorsSignal.value;

  final matchIndex = matches.indexWhere((m) => m.id == matchId);
  if (matchIndex == -1) {
    logMessage('swapMatchCompetitor: match $matchId not found');
    return;
  }

  final targetMatch = matches[matchIndex];

  // Only allow swaps on Round 1 matches
  if (targetMatch.tournamentRound != 1) {
    logMessage('swapMatchCompetitor: can only swap Round 1 matches');
    return;
  }
  // Reject if the match was completed by actual play (not a BYE auto-complete)
  if (targetMatch.status == MatchStatus.completed &&
      targetMatch.team1Id != byeId &&
      targetMatch.team2Id != byeId) {
    logMessage('swapMatchCompetitor: cannot swap a completed non-BYE match');
    return;
  }

  final newCompetitor = competitors.firstWhere(
    (c) => c.id == newCompetitorId,
    orElse: () => const Competitor(id: '', name: ''),
  );
  if (newCompetitor.id.isEmpty) {
    logMessage('swapMatchCompetitor: competitor $newCompetitorId not found');
    return;
  }

  // Determine what's currently in the target slot
  final oldCompetitorId = slot == 1 ? targetMatch.team1Id : targetMatch.team2Id;

  // Nothing to do if the slot already has this competitor
  if (oldCompetitorId == newCompetitorId) return;

  // --- Step 1: Remove the new competitor from wherever they currently are ---
  // This clears them from their Round 1 match AND any later rounds
  _removeCompetitorFromBracket(matches, newCompetitorId, targetMatch.type, matchId);

  // --- Step 2: Remove the old competitor from any later rounds they advanced to ---
  if (oldCompetitorId != null && oldCompetitorId != byeId) {
    _removeCompetitorFromLaterRounds(matches, oldCompetitorId, targetMatch.type, 1);
  }

  // --- Step 3: Place the new competitor in the target slot ---
  final updatedTarget = matches[matchIndex];
  matches[matchIndex] = slot == 1
      ? updatedTarget.copyWith(team1Id: newCompetitorId, name1: newCompetitor.name)
      : updatedTarget.copyWith(team2Id: newCompetitorId, name2: newCompetitor.name);

  // If a BYE was replaced by a real competitor, reset match status
  if (oldCompetitorId == byeId) {
    final m = matches[matchIndex];
    final bothReal =
        m.team1Id != null && m.team1Id != byeId && m.team2Id != null && m.team2Id != byeId;
    if (bothReal) {
      matches[matchIndex] = m.copyWith(
        status: MatchStatus.pending,
        winnerId: null,
        team1Score: 0,
        team2Score: 0,
      );
      logMessage('swapMatchCompetitor: reset match to pending (BYE replaced)');
    }
  }

  logMessage('swapMatchCompetitor: placed ${newCompetitor.name} into slot $slot of match $matchId');

  // --- Step 4: Put displaced competitor (or BYE) into the vacated source match ---
  // Find the Round 1 match that now has an empty slot (where newCompetitor was)
  final sourceIndex = matches.indexWhere(
    (m) =>
        m.type == targetMatch.type &&
        m.tournamentRound == 1 &&
        m.id != matchId &&
        (m.team1Id == null || m.team2Id == null),
  );

  if (sourceIndex != -1) {
    final sourceMatch = matches[sourceIndex];

    if (oldCompetitorId != null && oldCompetitorId != byeId) {
      // Place the displaced real competitor into the vacated slot
      final oldName = competitors
          .firstWhere(
            (c) => c.id == oldCompetitorId,
            orElse: () => const Competitor(id: '', name: 'Unknown'),
          )
          .name;

      if (sourceMatch.team1Id == null) {
        matches[sourceIndex] = sourceMatch.copyWith(team1Id: oldCompetitorId, name1: oldName);
      } else {
        matches[sourceIndex] = sourceMatch.copyWith(team2Id: oldCompetitorId, name2: oldName);
      }

      logMessage('swapMatchCompetitor: moved $oldName into source match ${sourceMatch.id}');

      // Re-advance through BYE if this source match now has a BYE opponent
      _reAdvanceByes(matches, sourceIndex);
    }
    // When oldCompetitorId is BYE, do NOT place another BYE in the vacated
    // slot — that would create a BYE vs BYE match. Just leave it as-is.
  }

  // Also re-advance the target match if it involves a BYE
  _reAdvanceByes(matches, matchIndex);

  // --- Cleanup: propagate BYE to Round 2 for orphaned BYE matches ---
  for (var i = 0; i < matches.length; i++) {
    final m = matches[i];
    if (m.type != targetMatch.type || m.tournamentRound != 1) continue;

    final hasOnlyBye =
        (m.team1Id == null && m.team2Id == byeId) || (m.team1Id == byeId && m.team2Id == null);
    if (hasOnlyBye) {
      // Clear the orphaned R1 match
      matches[i] = m.copyWith(
        team1Id: byeId,
        name1: 'BYE',
        team2Id: byeId,
        name2: 'BYE',
        status: MatchStatus.completed,
        winnerId: null,
      );

      // Place BYE in the Round 2 slot this match feeds into
      final nextRound = 2;
      final nextBracketIndex = m.bracketIndex ~/ 2;
      final isTopSlot = m.bracketIndex % 2 == 0;

      final r2Index = matches.indexWhere(
        (r) =>
            r.type == m.type &&
            r.tournamentRound == nextRound &&
            r.bracketIndex == nextBracketIndex,
      );

      if (r2Index != -1) {
        final r2Match = matches[r2Index];
        matches[r2Index] = isTopSlot
            ? r2Match.copyWith(team1Id: byeId, name1: 'BYE')
            : r2Match.copyWith(team2Id: byeId, name2: 'BYE');

        logMessage('swapMatchCompetitor: propagated BYE to round $nextRound match ${r2Match.id}');

        // If the other R2 slot has a real competitor, auto-advance them
        final updatedR2 = matches[r2Index];
        final r2HasBye = updatedR2.team1Id == byeId || updatedR2.team2Id == byeId;
        final r2HasReal =
            (updatedR2.team1Id != null && updatedR2.team1Id != byeId) ||
            (updatedR2.team2Id != null && updatedR2.team2Id != byeId);

        if (r2HasBye && r2HasReal && updatedR2.status != MatchStatus.completed) {
          final r2WinnerId = updatedR2.team1Id == byeId ? updatedR2.team2Id : updatedR2.team1Id;
          matches[r2Index] = updatedR2.copyWith(
            status: MatchStatus.completed,
            winnerId: r2WinnerId,
            team1Score: 0,
            team2Score: 0,
          );
          logMessage('swapMatchCompetitor: auto-advanced R2 BYE match, winner=$r2WinnerId');
          _advanceWinner(matches, matches[r2Index]);
        }
      }

      logMessage('swapMatchCompetitor: cleaned up orphaned BYE in match ${m.id}');
    }
  }

  matchesSignal.value = matches;
  StorageService.saveMatches(matches);

  logMessage('swapMatchCompetitor: swap complete');
}

/// Remove a competitor from all matches of [type] (except [excludeMatchId]).
/// Resets BYE-auto-completed matches back to pending when the real competitor
/// is removed.
void _removeCompetitorFromBracket(
  List<TeamMatch> matches,
  String competitorId,
  MatchType type,
  String excludeMatchId,
) {
  for (var i = 0; i < matches.length; i++) {
    final m = matches[i];
    if (m.type != type || m.id == excludeMatchId) continue;

    if (m.team1Id == competitorId) {
      matches[i] = m.copyWith(team1Id: null, name1: null);
      // Reset BYE-auto-completed Round 1 matches
      if (m.tournamentRound == 1 && m.status == MatchStatus.completed && m.team2Id == byeId) {
        matches[i] = matches[i].copyWith(status: MatchStatus.pending, winnerId: null);
      }
      logMessage(
        '_removeCompetitorFromBracket: removed from round ${m.tournamentRound} match ${m.id} (team1)',
      );
    } else if (m.team2Id == competitorId) {
      matches[i] = m.copyWith(team2Id: null, name2: null);
      if (m.tournamentRound == 1 && m.status == MatchStatus.completed && m.team1Id == byeId) {
        matches[i] = matches[i].copyWith(status: MatchStatus.pending, winnerId: null);
      }
      logMessage(
        '_removeCompetitorFromBracket: removed from round ${m.tournamentRound} match ${m.id} (team2)',
      );
    }
  }
}

/// Remove a competitor from rounds after [fromRound] only.
void _removeCompetitorFromLaterRounds(
  List<TeamMatch> matches,
  String competitorId,
  MatchType type,
  int fromRound,
) {
  for (var i = 0; i < matches.length; i++) {
    final m = matches[i];
    if (m.type != type || m.tournamentRound <= fromRound) continue;

    if (m.team1Id == competitorId) {
      matches[i] = m.copyWith(team1Id: null, name1: null);
      logMessage(
        '_removeCompetitorFromLaterRounds: cleared from round ${m.tournamentRound} (team1)',
      );
    } else if (m.team2Id == competitorId) {
      matches[i] = m.copyWith(team2Id: null, name2: null);
      logMessage(
        '_removeCompetitorFromLaterRounds: cleared from round ${m.tournamentRound} (team2)',
      );
    }
  }
}

/// Re-evaluate a Round 1 match for BYE auto-advancement after a swap.
void _reAdvanceByes(List<TeamMatch> matches, int matchIndex) {
  final match = matches[matchIndex];
  if (match.tournamentRound != 1) return;

  final hasBye = match.team1Id == byeId || match.team2Id == byeId;
  final hasRealCompetitor =
      (match.team1Id != null && match.team1Id != byeId) ||
      (match.team2Id != null && match.team2Id != byeId);

  if (hasBye && hasRealCompetitor) {
    // Clear any previous winner from later rounds before re-advancing
    if (match.winnerId != null) {
      _removeCompetitorFromLaterRounds(matches, match.winnerId!, match.type, 1);
    }

    final winnerId = match.team1Id == byeId ? match.team2Id : match.team1Id;
    matches[matchIndex] = match.copyWith(
      status: MatchStatus.completed,
      winnerId: winnerId,
      team1Score: 0,
      team2Score: 0,
    );
    logMessage('_reAdvanceByes: auto-completing BYE match, winner=$winnerId');
    _advanceWinner(matches, matches[matchIndex]);
  }
}

/// Reset a single match back to pending so it can be replayed.
/// Zeroes scores, clears the winner, and removes the previous winner
/// from any downstream rounds they had been advanced into.
void resetTournamentMatch(String matchId) {
  final matches = matchesSignal.value.toList();
  final index = matches.indexWhere((m) => m.id == matchId);
  if (index == -1) {
    logMessage('resetTournamentMatch: match $matchId not found');
    return;
  }

  final match = matches[index];

  // Clear the previous winner from any downstream rounds
  if (match.winnerId != null) {
    _removeCompetitorFromLaterRounds(matches, match.winnerId!, match.type, match.tournamentRound);
  }

  // Reset the match itself
  matches[index] = match.copyWith(
    status: MatchStatus.pending,
    winnerId: null,
    team1Score: 0,
    team2Score: 0,
    team1Warnings: 0,
    team2Warnings: 0,
    team1Deductions: 0,
    team2Deductions: 0,
    team1RoundScores: const {},
    team2RoundScores: const {},
  );

  matchesSignal.value = matches;
  StorageService.saveMatches(matches);
  logMessage('resetTournamentMatch: match $matchId reset to pending');

  // Also clear any placements tied to this match type, since the
  // bracket result is now invalid.
  final clearedCompetitors = competitorsSignal.value
      .map((c) => c.copyWith(placement: null))
      .toList();
  competitorsSignal.value = clearedCompetitors;
  _saveData();
}

/// Reset all tournament data (competitors + brackets)
void resetTournament() {
  competitorsSignal.value = [];
  matchesSignal.value = [];
  activeMatchIdSignal.value = null;
  divisionTypeSignal.value = DivisionType.champion;

  // Persist the cleared state
  _saveData();
  StorageService.saveMatches([]);
  logMessage('Tournament reset: all entries cleared');
}

/// Reset only the bracket (matches + placements), keeping the competitors list.
/// Used when navigating back from the brackets screen so users can re-generate.
void resetBrackets() {
  // Strip placements from competitors but keep the list
  final cleared = competitorsSignal.value.map((c) => c.copyWith(placement: null)).toList();
  competitorsSignal.value = cleared;
  matchesSignal.value = [];
  activeMatchIdSignal.value = null;

  _saveData();
  StorageService.saveMatches([]);
  logMessage('Brackets reset: matches cleared, competitors kept');
}

/// Save tournament data to local storage
/// Note: Matches are automatically saved by sparring package's persistence
/// This only saves competitors (as single-member teams)
Future<void> _saveData() async {
  try {
    // Convert competitors to single-member teams for storage
    final teams = competitorsSignal.value.map((competitor) {
      return Team(id: competitor.id, name: competitor.name, roster: [competitor]);
    }).toList();

    await StorageService.saveTeams(teams);
    // Note: Matches are saved automatically by sparring package's setupMatchPersistence()
  } catch (e) {
    logMessage('Error saving data: $e');
  }
}

/// Load tournament data from local storage
/// Note: Matches are loaded by initMatchSystem() from sparring package
/// This only loads competitors to avoid duplicate loading
Future<void> loadTournamentData() async {
  try {
    final teams = await StorageService.loadTeams();

    // Convert teams back to competitors (they are single-member teams)
    final competitors = teams.map((team) {
      return team.roster.first; // Get the single competitor from roster
    }).toList();

    if (competitors.isNotEmpty) {
      competitorsSignal.value = competitors;
    }

    logMessage('Loaded ${competitors.length} competitors');
  } catch (e) {
    logMessage('Error loading data: $e');
  }
}
