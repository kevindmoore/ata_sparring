// dart format width=80
// GENERATED CODE - DO NOT MODIFY BY HAND

// **************************************************************************
// AutoRouterGenerator
// **************************************************************************

// ignore_for_file: type=lint
// coverage:ignore-file

// ignore_for_file: no_leading_underscores_for_library_prefixes
import 'package:ata_sparring/screens/brackets_screen.dart' as _i1;
import 'package:ata_sparring/screens/competitors_screen.dart' as _i2;
import 'package:ata_sparring/screens/single_round_scoring_screen.dart' as _i3;
import 'package:auto_route/auto_route.dart' as _i4;
import 'package:flutter/material.dart' as _i5;
import 'package:sparring/models/models.dart' as _i6;

/// generated route for
/// [_i1.BracketsScreen]
class BracketsRoute extends _i4.PageRouteInfo<void> {
  const BracketsRoute({List<_i4.PageRouteInfo>? children})
    : super(BracketsRoute.name, initialChildren: children);

  static const String name = 'BracketsRoute';

  static _i4.PageInfo page = _i4.PageInfo(
    name,
    builder: (data) {
      return const _i1.BracketsScreen();
    },
  );
}

/// generated route for
/// [_i2.CompetitorsScreen]
class CompetitorsRoute extends _i4.PageRouteInfo<void> {
  const CompetitorsRoute({List<_i4.PageRouteInfo>? children})
    : super(CompetitorsRoute.name, initialChildren: children);

  static const String name = 'CompetitorsRoute';

  static _i4.PageInfo page = _i4.PageInfo(
    name,
    builder: (data) {
      return const _i2.CompetitorsScreen();
    },
  );
}

/// generated route for
/// [_i3.SingleRoundScoringScreen]
class SingleRoundScoringRoute
    extends _i4.PageRouteInfo<SingleRoundScoringRouteArgs> {
  SingleRoundScoringRoute({
    _i5.Key? key,
    required String matchId,
    required String name1,
    required String name2,
    required _i6.SparringParticipant participant1,
    required _i6.SparringParticipant participant2,
    _i5.VoidCallback? onStartSecondaryDisplay,
    int? maxTime,
    int? maxPoints,
    List<_i4.PageRouteInfo>? children,
  }) : super(
         SingleRoundScoringRoute.name,
         args: SingleRoundScoringRouteArgs(
           key: key,
           matchId: matchId,
           name1: name1,
           name2: name2,
           participant1: participant1,
           participant2: participant2,
           onStartSecondaryDisplay: onStartSecondaryDisplay,
           maxTime: maxTime,
           maxPoints: maxPoints,
         ),
         rawPathParams: {'matchId': matchId},
         initialChildren: children,
       );

  static const String name = 'SingleRoundScoringRoute';

  static _i4.PageInfo page = _i4.PageInfo(
    name,
    builder: (data) {
      final args = data.argsAs<SingleRoundScoringRouteArgs>();
      return _i3.SingleRoundScoringScreen(
        key: args.key,
        matchId: args.matchId,
        name1: args.name1,
        name2: args.name2,
        participant1: args.participant1,
        participant2: args.participant2,
        onStartSecondaryDisplay: args.onStartSecondaryDisplay,
        maxTime: args.maxTime,
        maxPoints: args.maxPoints,
      );
    },
  );
}

class SingleRoundScoringRouteArgs {
  const SingleRoundScoringRouteArgs({
    this.key,
    required this.matchId,
    required this.name1,
    required this.name2,
    required this.participant1,
    required this.participant2,
    this.onStartSecondaryDisplay,
    this.maxTime,
    this.maxPoints,
  });

  final _i5.Key? key;

  final String matchId;

  final String name1;

  final String name2;

  final _i6.SparringParticipant participant1;

  final _i6.SparringParticipant participant2;

  final _i5.VoidCallback? onStartSecondaryDisplay;

  final int? maxTime;

  final int? maxPoints;

  @override
  String toString() {
    return 'SingleRoundScoringRouteArgs{key: $key, matchId: $matchId, name1: $name1, name2: $name2, participant1: $participant1, participant2: $participant2, onStartSecondaryDisplay: $onStartSecondaryDisplay, maxTime: $maxTime, maxPoints: $maxPoints}';
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    if (other is! SingleRoundScoringRouteArgs) return false;
    return key == other.key &&
        matchId == other.matchId &&
        name1 == other.name1 &&
        name2 == other.name2 &&
        participant1 == other.participant1 &&
        participant2 == other.participant2 &&
        onStartSecondaryDisplay == other.onStartSecondaryDisplay &&
        maxTime == other.maxTime &&
        maxPoints == other.maxPoints;
  }

  @override
  int get hashCode =>
      key.hashCode ^
      matchId.hashCode ^
      name1.hashCode ^
      name2.hashCode ^
      participant1.hashCode ^
      participant2.hashCode ^
      onStartSecondaryDisplay.hashCode ^
      maxTime.hashCode ^
      maxPoints.hashCode;
}
