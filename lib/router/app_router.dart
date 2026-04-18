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
    AutoRoute(page: PresentationRoute.page, path: '/presentation'),
    AutoRoute(page: RemoteDisplayRoute.page, path: '/remote-display'),
    AutoRoute(page: QrScannerRoute.page, path: '/qr-scanner'),
  ];
}
