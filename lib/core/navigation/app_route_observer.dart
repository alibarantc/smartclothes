import 'package:flutter/widgets.dart';

/// App-wide route observer: lets screens know when they are on top again
/// (e.g. the main navigation opens a deferred notification target after
/// the user leaves an editor).
final RouteObserver<ModalRoute<void>> appRouteObserver =
    RouteObserver<ModalRoute<void>>();
