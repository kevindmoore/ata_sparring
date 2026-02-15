import 'package:auto_route/auto_route.dart';
import 'package:sparring/sparring.dart';

import 'app_router.gr.dart';

@AutoRouterConfig()
class AppRouter extends RootStackRouter {
  @override
  List<AutoRoute> get routes => [
    AutoRoute(page: CompetitorsRoute.page, initial: true),
    AutoRoute(page: BracketsRoute.page),
    AutoRoute(page: ScoringRoute.page),
    AutoRoute(page: SingleRoundScoringRoute.page),
    AutoRoute(page: RemoteDisplayRoute.page),
    AutoRoute(page: QrScannerRoute.page),
  ];
}
