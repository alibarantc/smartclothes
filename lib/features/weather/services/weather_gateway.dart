import 'dart:convert';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

const useWeatherGateway =
    kReleaseMode || bool.fromEnvironment('USE_WEATHER_GATEWAY');

Future<http.Response> requestWeather(
  http.Client client,
  Uri developmentUri,
  Map<String, Object> payload,
) async {
  if (!useWeatherGateway) return client.get(developmentUri);
  final token = await FirebaseAuth.instance.currentUser?.getIdToken();
  if (token == null) return http.Response('', 401);
  final project = Firebase.app().options.projectId;
  return client.post(
    Uri.https('europe-west1-$project.cloudfunctions.net', '/smartWeather'),
    headers: {
      'Authorization': 'Bearer $token',
      'Content-Type': 'application/json',
    },
    body: jsonEncode(payload),
  );
}
