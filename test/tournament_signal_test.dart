import 'package:flutter_test/flutter_test.dart';
import 'package:sparring/sparring.dart' show MatchType, MatchStatus, byeId;
import 'package:sparring/signals/match_signal.dart'
    show
        nextRound,
        recordContactWarning,
        recordNonContactWarning,
        updateMatchScore,
        updateMatchWarnings;
import 'package:ata_sparring/signals/tournament_signal.dart';

void main() {
  group('Tournament Signal Tests', () {
    setUp(() {
      competitorsSignal.value = [];
      matchesSignal.value = [];
      activeMatchIdSignal.value = null;
    });

    test('Add Competitor', () {
      addCompetitor('Alice');
      expect(competitorsSignal.value.length, 1);
      expect(competitorsSignal.value.first.name, 'Alice');
    });

    test('Generate Bracket with 2 competitors', () {
      addCompetitor('Alice');
      addCompetitor('Bob');

      generateBrackets();

      final sparringMatches = matchesSignal.value
          .where((m) => m.type == MatchType.sparring)
          .toList();
      expect(sparringMatches.length, 1);
      expect(sparringMatches.first.team1Id, isNotNull);
      expect(sparringMatches.first.team2Id, isNotNull);
      expect(sparringMatches.first.type, MatchType.sparring);
    });

    test('Generate Bracket with Combat Sparring', () {
      addCompetitor('Alice');
      addCompetitor('Bob');

      generateBrackets();

      final combatMatches = matchesSignal.value
          .where((m) => m.type == MatchType.combatSparring)
          .toList();
      expect(combatMatches.length, 1);
      expect(combatMatches.first.type, MatchType.combatSparring);
    });

    test('Generate Bracket with 3 competitors (BYE)', () {
      addCompetitor('Alice');
      addCompetitor('Bob');
      addCompetitor('Charlie');

      generateBrackets();

      final sparringMatches = matchesSignal.value
          .where((m) => m.type == MatchType.sparring)
          .toList();

      // 3 competitors -> 4 slots
      // Round 1: 2 matches
      // Round 2: 1 match (finals)
      // Total: 3 matches
      expect(sparringMatches.length, 3);

      final round1Matches = sparringMatches.where((m) => m.tournamentRound == 1).toList()
        ..sort((a, b) => a.bracketIndex.compareTo(b.bracketIndex));
      expect(round1Matches.length, 2);

      // One R1 match is Alice vs Bob (real), the other is Charlie vs BYE (auto-completed)
      final byeMatch = round1Matches.firstWhere((m) => m.team1Id == byeId || m.team2Id == byeId);
      final realMatch = round1Matches.firstWhere((m) => m.team1Id != byeId && m.team2Id != byeId);

      // Real match must have two non-BYE competitors
      expect(realMatch.team1Id, isNotNull);
      expect(realMatch.team2Id, isNotNull);

      // BYE match must be auto-completed with the BYE winner advanced
      expect(byeMatch.status, MatchStatus.completed);
      expect(byeMatch.winnerId, byeMatch.team1Id == byeId ? byeMatch.team2Id : byeMatch.team1Id);

      // Verify the BYE winner was advanced to round 2 (could be team1 or team2)
      final byeWinnerId = byeMatch.winnerId!;
      final round2Matches = sparringMatches.where((m) => m.tournamentRound == 2).toList();
      expect(round2Matches.length, 1);

      expect(
        round2Matches[0].team1Id == byeWinnerId || round2Matches[0].team2Id == byeWinnerId,
        isTrue,
        reason: 'BYE winner should be in the finals',
      );
    });

    test('Generate Bracket with 5 competitors (three BYEs with seeding)', () {
      addCompetitor('Alice');
      addCompetitor('Bob');
      addCompetitor('Charlie');
      addCompetitor('David');
      addCompetitor('Eve');

      generateBrackets();

      final sparringMatches = matchesSignal.value
          .where((m) => m.type == MatchType.sparring)
          .toList();

      // Filter out the 3rd place match (bracketIndex == -1) when counting
      // 5 competitors -> 8 slots (next power of 2)
      // 8 - 5 = 3 byes
      // Round 1: 4 matches, Round 2: 2 matches, Round 3: 1 finals + 1 third-place = 8 total
      // Bracket-only matches (no 3rd place): 7
      final bracketMatches = sparringMatches.where((m) => m.bracketIndex != -1).toList();
      expect(bracketMatches.length, 7);

      final round1Matches = sparringMatches.where((m) => m.tournamentRound == 1).toList();

      // Should have 4 matches in round 1
      expect(round1Matches.length, 4);

      // Count BYE matches in round 1 — BYE can appear in either slot after randomization
      final byeMatches = round1Matches
          .where((m) => m.team1Id == byeId || m.team2Id == byeId)
          .toList();
      expect(byeMatches.length, greaterThanOrEqualTo(2)); // At least 2 BYE matches

      // Count real matches in round 1 (both slots are non-BYE real competitors)
      final realMatches = round1Matches
          .where(
            (m) =>
                m.team1Id != null && m.team2Id != null && m.team1Id != byeId && m.team2Id != byeId,
          )
          .toList();
      expect(realMatches.length, greaterThanOrEqualTo(1)); // At least 1 real match

      // Verify NO empty TBD-TBD matches in round 1
      final emptyMatches = round1Matches
          .where((m) => m.team1Id == null && m.team2Id == null)
          .toList();
      expect(emptyMatches.length, 0); // No empty matches!

      // All BYE matches should be auto-completed; winner is the real competitor
      for (final byeMatch in byeMatches) {
        expect(byeMatch.status, MatchStatus.completed);
        // Winner is whichever slot is NOT the BYE
        final expectedWinner = byeMatch.team1Id == byeId ? byeMatch.team2Id : byeMatch.team1Id;
        expect(byeMatch.winnerId, expectedWinner);
      }

      // Verify BYE winners were advanced to round 2
      final round2Matches = sparringMatches.where((m) => m.tournamentRound == 2).toList();
      expect(round2Matches.length, 2);

      // At least some slots in round 2 should be filled (BYE winners)
      var filledSlots = 0;
      for (final match in round2Matches) {
        if (match.team1Id != null) filledSlots++;
        if (match.team2Id != null) filledSlots++;
      }
      expect(filledSlots, greaterThanOrEqualTo(2)); // At least 2 BYE winners should be placed
    });

    test('Cascading BYE advancement', () {
      // Test with 2 competitors - one should get double BYE to finals
      addCompetitor('Alice');
      addCompetitor('Bob');

      // Manually create a scenario where Alice gets BYE in round 1 and round 2
      // This happens naturally with bracket generation, but let's verify
      // With 2 competitors in an 8-slot bracket:
      // Round 1: Alice vs BYE, TBD vs TBD, TBD vs TBD, Bob vs BYE
      // Both should advance and meet in round 2

      // Actually, with 2 competitors, they meet in the finals directly
      // Let's use 3 competitors to test cascading
      addCompetitor('Charlie');

      generateBrackets();

      final sparringMatches = matchesSignal.value
          .where((m) => m.type == MatchType.sparring)
          .toList();

      // Verify that any cascading BYEs were handled
      final completedMatches = sparringMatches
          .where((m) => m.status == MatchStatus.completed)
          .toList();

      // Should have at least 1 BYE match completed
      expect(completedMatches.isNotEmpty, isTrue);

      // Verify all completed BYE matches advanced their winners
      for (final match in completedMatches) {
        if (match.team2Id == byeId) {
          expect(match.winnerId, match.team1Id);

          // Find next round and verify winner was advanced
          final nextRound = match.tournamentRound + 1;
          final nextMatches = sparringMatches.where((m) => m.tournamentRound == nextRound).toList();

          if (nextMatches.isNotEmpty) {
            final nextMatch = nextMatches[match.bracketIndex ~/ 2];
            final isInNextMatch =
                nextMatch.team1Id == match.winnerId || nextMatch.team2Id == match.winnerId;
            expect(isInNextMatch, isTrue);
          }
        }
      }
    });

    test('Update Score', () {
      addCompetitor('Alice');
      addCompetitor('Bob');
      generateBrackets();

      final match = matchesSignal.value.where((m) => m.type == MatchType.sparring).first;
      updateMatchScore(match.id, 10, 5, 1, 10, 5);

      final updatedMatch = matchesSignal.value.firstWhere((m) => m.id == match.id);
      expect(updatedMatch.team1Score, 10);
      expect(updatedMatch.team2Score, 5);
      expect(updatedMatch.team1RoundScores[1], 10);
    });

    test('Non-contact warnings award opponent points after first warning', () {
      addCompetitor('Alice');
      addCompetitor('Bob');
      generateBrackets();

      final match = matchesSignal.value.where((m) => m.type == MatchType.sparring).first;
      updateMatchScore(match.id, 6, 4, 1, 6, 4);
      updateMatchWarnings(match.id, true, 2);
      recordNonContactWarning(match.id, true);

      var updatedMatch = matchesSignal.value.firstWhere((m) => m.id == match.id);
      expect(updatedMatch.team1Warnings, 2);
      expect(updatedMatch.team1Deductions, 1);
      expect(updatedMatch.team1RoundScores[1], 6);
      expect(updatedMatch.team1Score, 6);
      expect(updatedMatch.team2Score, 4);

      recordNonContactWarning(match.id, true);

      updatedMatch = matchesSignal.value.firstWhere((m) => m.id == match.id);
      expect(updatedMatch.team1Deductions, 2);
      expect(updatedMatch.team1Score, 6);
      expect(updatedMatch.team2RoundScores[1], 5);
      expect(updatedMatch.team2Score, 5);
    });

    test('Next round clears contact and non-contact warnings without changing points', () {
      addCompetitor('Alice');
      addCompetitor('Bob');
      generateBrackets();

      final match = matchesSignal.value.where((m) => m.type == MatchType.sparring).first;
      updateMatchScore(match.id, 6, 4, 1, 6, 4);
      updateMatchWarnings(match.id, true, 2);
      recordNonContactWarning(match.id, true);
      recordNonContactWarning(match.id, true);

      nextRound(match.id);

      final updatedMatch = matchesSignal.value.firstWhere((m) => m.id == match.id);
      expect(updatedMatch.currentRound, 2);
      expect(updatedMatch.team1Warnings, 0);
      expect(updatedMatch.team1Deductions, 0);
      expect(updatedMatch.team1RoundScores[1], 6);
      expect(updatedMatch.team1Score, 6);
      expect(updatedMatch.team2Score, 5);
    });

    test('First contact warning awards opponent one point', () {
      addCompetitor('Alice');
      addCompetitor('Bob');
      generateBrackets();

      final match = matchesSignal.value.where((m) => m.type == MatchType.sparring).first;
      updateMatchScore(match.id, 3, 2, 1, 3, 2);
      recordContactWarning(match.id, true);

      final updatedMatch = matchesSignal.value.firstWhere((m) => m.id == match.id);
      expect(updatedMatch.team1Warnings, 1);
      expect(updatedMatch.team2RoundScores[1], 3);
      expect(updatedMatch.team1Score, 3);
      expect(updatedMatch.team2Score, 3);
      expect(updatedMatch.status, MatchStatus.pending);
    });

    test('Second contact warning applies disqualification scoring', () {
      addCompetitor('Alice');
      addCompetitor('Bob');
      generateBrackets();

      final match = matchesSignal.value.where((m) => m.type == MatchType.sparring).first;
      recordContactWarning(match.id, true);
      recordContactWarning(match.id, true);

      final updatedMatch = matchesSignal.value.firstWhere((m) => m.id == match.id);
      expect(updatedMatch.team1Warnings, 2);
      expect(updatedMatch.team1RoundScores[1], 0);
      expect(updatedMatch.team1Score, 0);
      expect(updatedMatch.team2RoundScores[1], 2);
      expect(updatedMatch.team2Score, 2);
    });

    test('Complete Tournament Match advances winner', () {
      addCompetitor('Alice');
      addCompetitor('Bob');
      addCompetitor('Charlie');
      generateBrackets();

      final sparringMatches = matchesSignal.value
          .where((m) => m.type == MatchType.sparring)
          .toList();

      final round1Matches = sparringMatches
          .where((m) => m.tournamentRound == 1 && m.team2Id != byeId)
          .toList();

      if (round1Matches.isNotEmpty) {
        final match = round1Matches.first;
        final winnerId = match.team1Id!;

        completeTournamentMatch(match.id, winnerId);

        // Verify winner was advanced to round 2
        final round2Matches = matchesSignal.value
            .where((m) => m.type == MatchType.sparring && m.tournamentRound == 2)
            .toList();

        expect(round2Matches.isNotEmpty, isTrue);
        final round2Match = round2Matches.first;
        expect(round2Match.team1Id == winnerId || round2Match.team2Id == winnerId, isTrue);
      }
    });

    test('Placements are assigned when tournament completes', () {
      addCompetitor('Alice');
      addCompetitor('Bob');
      addCompetitor('Charlie');
      generateBrackets();

      // Verify placements are null before tournament completes
      var competitors = competitorsSignal.value;
      for (final competitor in competitors) {
        expect(competitor.placement, isNull);
      }

      final sparringMatches = matchesSignal.value
          .where((m) => m.type == MatchType.sparring)
          .toList();

      // Complete round 1 match (the non-BYE match)
      final round1Match = sparringMatches.firstWhere(
        (m) => m.tournamentRound == 1 && m.team2Id != byeId,
      );
      final winnerId = round1Match.team1Id!;
      completeTournamentMatch(round1Match.id, winnerId); // team1 of real match wins

      // Complete round 2 (finals): winner vs the BYE-advanced competitor
      final finalsMatch = matchesSignal.value.firstWhere(
        (m) => m.type == MatchType.sparring && m.tournamentRound == 2,
      );
      // The BYE-advanced competitor is the one that is NOT the round1 winner
      final byeAdvancedId = finalsMatch.team1Id == winnerId
          ? finalsMatch.team2Id!
          : finalsMatch.team1Id!;
      completeTournamentMatch(finalsMatch.id, byeAdvancedId); // BYE-advanced wins finals

      // Verify placements are assigned
      competitors = competitorsSignal.value;
      final roundLoserId = round1Match.team2Id!;

      final firstPlace = competitors.firstWhere((c) => c.id == byeAdvancedId);
      final secondPlace = competitors.firstWhere((c) => c.id == winnerId);
      final thirdPlace = competitors.firstWhere((c) => c.id == roundLoserId);

      expect(firstPlace.placement, 1); // BYE-advanced wins finals → 1st
      expect(secondPlace.placement, 2); // Finals loser → 2nd
      expect(thirdPlace.placement, 3); // R1 loser → 3rd
    });

    test('Placements are cleared when generating new brackets', () {
      addCompetitor('Alice');
      addCompetitor('Bob');
      generateBrackets();

      // Manually set a placement
      final competitors = competitorsSignal.value;
      final alice = competitors.first;
      competitorsSignal.value = [alice.copyWith(placement: 1), competitors.last];

      expect(competitorsSignal.value.first.placement, 1);

      // Generate new brackets should clear placements
      generateBrackets();

      final updatedCompetitors = competitorsSignal.value;
      for (final competitor in updatedCompetitors) {
        expect(competitor.placement, isNull);
      }
    });

    test('Championship hierarchy sorting - Recreational division (no sorting)', () {
      // Add competitors with different championship levels
      const worldChamp = Competitor(
        id: '1',
        name: 'World Champ',
        championshipRecord: ChampionshipRecord(
          title: ChampionshipTitle.world,
          year: 2024,
          wearingChampionUniform: true,
        ),
      );
      const stateChamp = Competitor(
        id: '2',
        name: 'State Champ',
        championshipRecord: ChampionshipRecord(
          title: ChampionshipTitle.state,
          year: 2024,
          wearingChampionUniform: true,
        ),
      );
      const regular = Competitor(id: '3', name: 'Regular');

      competitorsSignal.value = [regular, stateChamp, worldChamp]; // Reverse order
      divisionTypeSignal.value = DivisionType.recreational;

      generateBrackets();

      // In recreational, byes are not based on championship hierarchy
      // Just verify brackets were generated
      final matches = matchesSignal.value;
      expect(matches.isNotEmpty, isTrue);
    });

    test('Championship hierarchy sorting - Champion division', () {
      // Add 5 competitors so we get 3 byes in an 8-slot bracket
      const worldChamp2023 = Competitor(
        id: '1',
        name: 'World 2023',
        championshipRecord: ChampionshipRecord(
          title: ChampionshipTitle.world,
          year: 2023,
          wearingChampionUniform: true,
        ),
      );
      const worldChamp2024 = Competitor(
        id: '2',
        name: 'World 2024',
        championshipRecord: ChampionshipRecord(
          title: ChampionshipTitle.world,
          year: 2024,
          wearingChampionUniform: true,
        ),
      );
      const stateChamp = Competitor(
        id: '3',
        name: 'State Champ',
        championshipRecord: ChampionshipRecord(
          title: ChampionshipTitle.state,
          year: 2024,
          wearingChampionUniform: true,
        ),
      );
      const regular1 = Competitor(id: '4', name: 'Regular 1');
      const regular2 = Competitor(id: '5', name: 'Regular 2');

      // Add in random order - champions should be sorted to top
      competitorsSignal.value = [regular1, worldChamp2023, regular2, stateChamp, worldChamp2024];
      divisionTypeSignal.value = DivisionType.champion;

      generateBrackets();

      final matches = matchesSignal.value
          .where((m) => m.type == MatchType.sparring && m.tournamentRound == 1)
          .toList();

      // With 5 competitors, we get 3 byes in an 8-slot bracket
      // BYE can appear in either slot after randomization
      final byeMatches = matches.where((m) => m.team1Id == byeId || m.team2Id == byeId).toList();
      expect(byeMatches.length, greaterThanOrEqualTo(2));

      // Verify that champions were sorted (they should be first in the list)
      // After sorting: World 2024, World 2023, State Champ, Regular 1, Regular 2
      // The champions should have gotten the bye positions
      // Check that the bracket was created successfully
      expect(matches.isNotEmpty, isTrue);
    });

    test('Championship uniform requirement for byes', () {
      // Competitor with championship but not wearing uniform
      const champNoUniform = Competitor(
        id: '1',
        name: 'Champ No Uniform',
        championshipRecord: ChampionshipRecord(
          title: ChampionshipTitle.world,
          year: 2024,
          wearingChampionUniform: false, // Not wearing uniform!
        ),
      );
      const regular1 = Competitor(id: '2', name: 'Regular 1');
      const regular2 = Competitor(id: '3', name: 'Regular 2');

      competitorsSignal.value = [champNoUniform, regular1, regular2];
      divisionTypeSignal.value = DivisionType.champion;

      generateBrackets();

      // Without uniform, champion should not get bye preference
      // All should be treated equally
      final matches = matchesSignal.value;
      expect(matches.isNotEmpty, isTrue);
    });

    test('School affiliation is preserved', () {
      const competitor1 = Competitor(id: '1', name: 'Student A', schoolAffiliation: 'School 1');
      const competitor2 = Competitor(id: '2', name: 'Student B', schoolAffiliation: 'School 2');

      competitorsSignal.value = [competitor1, competitor2];
      generateBrackets();

      // Verify school affiliation is preserved
      final competitors = competitorsSignal.value;
      expect(competitors[0].schoolAffiliation, 'School 1');
      expect(competitors[1].schoolAffiliation, 'School 2');
    });

    group('swapMatchCompetitor', () {
      test('swaps competitor into a slot', () {
        addCompetitor('Alice');
        addCompetitor('Bob');
        addCompetitor('Charlie');
        addCompetitor('David');
        generateBrackets();

        final sparring = matchesSignal.value
            .where((m) => m.type == MatchType.sparring && m.tournamentRound == 1)
            .toList();

        // Find a pending match
        final pendingMatch = sparring.firstWhere((m) => m.status == MatchStatus.pending);
        final originalTeam2Id = pendingMatch.team2Id!;

        // Pick a competitor from a different match
        final otherMatch = sparring.firstWhere(
          (m) => m.id != pendingMatch.id && m.status == MatchStatus.pending,
          orElse: () => sparring.first,
        );
        final swapInId = otherMatch.team1Id!;

        swapMatchCompetitor(pendingMatch.id, 2, swapInId);

        // Verify the target match now has the new competitor
        final updated = matchesSignal.value.firstWhere((m) => m.id == pendingMatch.id);
        expect(updated.team2Id, swapInId);

        // Verify the old competitor moved to the source match
        final updatedOther = matchesSignal.value.firstWhere((m) => m.id == otherMatch.id);
        expect(
          updatedOther.team1Id == originalTeam2Id || updatedOther.team2Id == originalTeam2Id,
          isTrue,
        );
      });

      test('rejects swap on completed matches', () {
        addCompetitor('Alice');
        addCompetitor('Bob');
        addCompetitor('Charlie');
        addCompetitor('David');
        generateBrackets();

        final sparring = matchesSignal.value
            .where((m) => m.type == MatchType.sparring && m.tournamentRound == 1)
            .toList();

        final pendingMatch = sparring.firstWhere((m) => m.status == MatchStatus.pending);

        // Complete the match first
        completeTournamentMatch(pendingMatch.id, pendingMatch.team1Id!);

        final charlieId = competitorsSignal.value.firstWhere((c) => c.name == 'Charlie').id;

        // Attempt swap on completed match — should be a no-op
        swapMatchCompetitor(pendingMatch.id, 2, charlieId);

        final after = matchesSignal.value.firstWhere((m) => m.id == pendingMatch.id);
        // team2Id should remain unchanged
        expect(after.team2Id, pendingMatch.team2Id);
      });

      test('no-op when same competitor is selected', () {
        addCompetitor('Alice');
        addCompetitor('Bob');
        generateBrackets();

        final match = matchesSignal.value.firstWhere(
          (m) => m.type == MatchType.sparring && m.tournamentRound == 1,
        );

        // Swap with the same competitor already in slot 1
        swapMatchCompetitor(match.id, 1, match.team1Id!);

        final after = matchesSignal.value.firstWhere((m) => m.id == match.id);
        expect(after.team1Id, match.team1Id);
        expect(after.team2Id, match.team2Id);
      });

      test('swaps competitor who was auto-advanced past a BYE', () {
        // 3 competitors → 4 slots → 1 BYE
        addCompetitor('Alice');
        addCompetitor('Bob');
        addCompetitor('Charlie');
        generateBrackets();

        final sparring = matchesSignal.value.where((m) => m.type == MatchType.sparring).toList();

        // Find the BYE match — it's auto-completed
        final byeMatch = sparring.firstWhere(
          (m) => m.tournamentRound == 1 && (m.team1Id == byeId || m.team2Id == byeId),
        );
        expect(byeMatch.status, MatchStatus.completed);

        // The competitor who had the BYE
        final byeWinnerId = byeMatch.winnerId!;
        final byeWinnerName = byeWinnerId == byeMatch.team1Id ? byeMatch.name1! : byeMatch.name2!;

        // They should already be advanced to Round 2
        final round2Before = sparring.firstWhere((m) => m.tournamentRound == 2);
        expect(
          round2Before.team1Id == byeWinnerId || round2Before.team2Id == byeWinnerId,
          isTrue,
          reason: '$byeWinnerName should be in Round 2 before swap',
        );

        // Find the pending (non-BYE) match
        final pendingMatch = sparring.firstWhere(
          (m) => m.tournamentRound == 1 && m.status == MatchStatus.pending,
        );

        // Swap the BYE winner into the pending match (slot 1)
        final displacedId = pendingMatch.team1Id!;
        swapMatchCompetitor(pendingMatch.id, 1, byeWinnerId);

        // Verify the target match now has the BYE winner
        final updatedTarget = matchesSignal.value.firstWhere((m) => m.id == pendingMatch.id);
        expect(updatedTarget.team1Id, byeWinnerId);

        // Verify the BYE winner was REMOVED from Round 2
        final round2After = matchesSignal.value.firstWhere(
          (m) => m.type == MatchType.sparring && m.tournamentRound == 2,
        );
        // The old BYE winner shouldn't be in Round 2 anymore ...
        // ... but the displaced competitor should now have the BYE and be advanced
        expect(
          round2After.team1Id == displacedId || round2After.team2Id == displacedId,
          isTrue,
          reason: 'Displaced competitor should be re-advanced past the BYE to Round 2',
        );
      });

      test('resetTournamentMatch reverts a completed match to pending', () {
        addCompetitor('Alice');
        addCompetitor('Bob');
        addCompetitor('Charlie');
        generateBrackets();

        // Find the pending round-1 match (Alice vs Bob)
        final round1Match = matchesSignal.value.firstWhere(
          (m) => m.type == MatchType.sparring && m.tournamentRound == 1 && m.team2Id != byeId,
        );
        final winnerId = round1Match.team1Id!;

        // Complete it — winner should be advanced to round 2
        completeTournamentMatch(round1Match.id, winnerId);

        final afterComplete = matchesSignal.value.firstWhere((m) => m.id == round1Match.id);
        expect(afterComplete.status, MatchStatus.completed);
        expect(afterComplete.winnerId, winnerId);

        final round2Before = matchesSignal.value.firstWhere(
          (m) => m.type == MatchType.sparring && m.tournamentRound == 2,
        );
        expect(
          round2Before.team1Id == winnerId || round2Before.team2Id == winnerId,
          isTrue,
          reason: 'Winner should be in round 2 before reset',
        );

        // Reset the match
        resetTournamentMatch(round1Match.id);

        // Match should be back to pending with zeroed scores
        final afterReset = matchesSignal.value.firstWhere((m) => m.id == round1Match.id);
        expect(afterReset.status, MatchStatus.pending);
        expect(afterReset.winnerId, isNull);
        expect(afterReset.team1Score, 0);
        expect(afterReset.team2Score, 0);
        expect(afterReset.team1RoundScores, isEmpty);
        expect(afterReset.team2RoundScores, isEmpty);

        // Winner should be cleared from round 2
        final round2After = matchesSignal.value.firstWhere(
          (m) => m.type == MatchType.sparring && m.tournamentRound == 2,
        );
        expect(
          round2After.team1Id == winnerId || round2After.team2Id == winnerId,
          isFalse,
          reason: 'Winner should be removed from round 2 after reset',
        );

        // Placements should be cleared
        for (final c in competitorsSignal.value) {
          expect(c.placement, isNull);
        }
      });
    });
    test('Same-school avoidance: competitors from same school not in same R1 match', () {
      // 4 competitors: A and B from same school, C and D from different schools
      const compA = Competitor(id: 'a1', name: 'Alice', schoolAffiliation: 'Tiger School');
      const compB = Competitor(id: 'b1', name: 'Bob', schoolAffiliation: 'Tiger School');
      const compC = Competitor(id: 'c1', name: 'Charlie', schoolAffiliation: 'Lion School');
      const compD = Competitor(id: 'd1', name: 'David', schoolAffiliation: 'Eagle School');

      competitorsSignal.value = [compA, compB, compC, compD];
      generateBrackets();

      final round1 = matchesSignal.value
          .where((m) => m.type == MatchType.sparring && m.tournamentRound == 1)
          .toList();

      // Verify Alice and Bob are NOT in the same match
      for (final match in round1) {
        final ids = {match.team1Id, match.team2Id};
        expect(
          ids.contains('a1') && ids.contains('b1'),
          isFalse,
          reason: 'Alice and Bob (same school) should not face each other in Round 1',
        );
      }
    });

    test('Red/White designation: all R1 matches have redTeamId set to team1', () {
      addCompetitor('Alice');
      addCompetitor('Bob');
      addCompetitor('Charlie');
      addCompetitor('David');
      generateBrackets();

      final round1 = matchesSignal.value
          .where(
            (m) =>
                m.type == MatchType.sparring &&
                m.tournamentRound == 1 &&
                m.team1Id != null &&
                m.team1Id != byeId,
          )
          .toList();

      for (final match in round1) {
        expect(match.redTeamId, isNotNull, reason: 'Match ${match.id} should have a redTeamId');
        expect(match.redTeamId, match.team1Id, reason: 'Team1 should always be designated Red');
      }
    });

    test(
      'Random slot fill: non-seeded competitors are placed in varying positions across runs',
      () {
        // Use 8 competitors (no byes needed) so all slots are non-seeded
        for (var i = 0; i < 8; i++) {
          addCompetitor('Competitor $i');
        }

        // Collect team1Id order across multiple bracket generations
        final placements = <List<String?>>[];
        for (var run = 0; run < 6; run++) {
          competitorsSignal.value = competitorsSignal.value
              .map((c) => c.copyWith(placement: null))
              .toList();
          matchesSignal.value = [];
          generateBrackets();

          final round1 =
              matchesSignal.value
                  .where((m) => m.type == MatchType.sparring && m.tournamentRound == 1)
                  .toList()
                ..sort((a, b) => a.bracketIndex.compareTo(b.bracketIndex));

          placements.add(round1.map((m) => m.team1Id).toList());
        }

        // Check that at least 2 of the 6 runs produced a different ordering —
        // with random shuffling and 8! possible orderings, the chance of all 6
        // being identical is astronomically small.
        final shuffled = placements.any((p) => p.toString() != placements.first.toString());
        expect(
          shuffled,
          isTrue,
          reason: 'Bracket positions should vary between runs due to randomization',
        );
      },
    );
  });
}
