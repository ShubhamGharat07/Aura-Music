import 'dart:async';

import 'package:flutter/widgets.dart';

import 'package:aura_music/core/constants/app_constants.dart';
import 'package:aura_music/core/di/injection.dart';
import 'package:aura_music/core/services/audio_session_service.dart';
import 'package:aura_music/core/services/device_tier_service.dart';
import 'package:aura_music/core/services/performance_probe.dart';
import 'package:aura_music/core/services/playback/media_session_service.dart';
import 'package:aura_music/core/services/secure_key_service.dart';
import 'package:aura_music/core/services/update_downloads.dart';
import 'package:aura_music/core/services/update_service.dart';
import 'package:aura_music/database/app_database.dart';
import 'package:aura_music/features/home/domain/usecases/get_home_trending.dart';
import 'package:aura_music/features/home/domain/usecases/get_new_releases.dart';
import 'package:aura_music/features/player/presentation/bloc/player_bloc.dart';
import 'package:aura_music/features/player/presentation/bloc/player_event.dart';
import 'package:aura_music/features/security/presentation/bloc/security_cubit.dart';
import 'package:aura_music/features/settings/presentation/bloc/settings_cubit.dart';
import 'package:aura_music/features/settings/presentation/bloc/theme_cubit.dart';

Future<AppDatabase> bootstrap() async {
  WidgetsFlutterBinding.ensureInitialized();
  PerformanceProbe.install();
  PaintingBinding.instance.imageCache.maximumSizeBytes =
      AppConstants.imageCacheBytes;
  await configureDependencies();
  await _safely(getIt<SecureKeyService>().getOrCreateKey);
  await _safely(getIt<AudioSessionService>().configure);
  await _safely(getIt<MediaSessionService>().start);
  await _safely(getIt<DeviceTierService>().probe);
  await _safely(getIt<SettingsCubit>().load);
  await _safely(getIt<SecurityCubit>().load);
  final settings = getIt<SettingsCubit>().state.settings;
  getIt<ThemeCubit>().setAmoled(settings.amoled);
  getIt<PlayerBloc>().add(const PlayerSessionRestoreRequested());
  _warmHomeFeed();
  return getIt<AppDatabase>();
}

Future<void> _safely(Future<void> Function() step) async {
  try {
    await step();
  } on Object {
    return;
  }
}

void _warmHomeFeed() {
  WidgetsBinding.instance.addPostFrameCallback((_) {
    unawaited(_warm(() => getIt<GetHomeTrending>().call(20)));
    unawaited(_warm(() => getIt<GetNewReleases>().call(20)));
    unawaited(_startUpdater());
  });
}

Future<void> _warm<T>(Future<T> Function() run) async {
  try {
    await run();
  } on Object {
    return;
  }
}

Future<void> _startUpdater() async {
  try {
    final service = getIt<UpdateService>();
    if (!service.supported) return;
    await Future<void>.delayed(const Duration(seconds: 2));
    unawaited(getIt<UpdateDownloads>().initialize().catchError((Object _) {}));
    await service.checkAndNotify();
  } on Object {
    return;
  }
}
