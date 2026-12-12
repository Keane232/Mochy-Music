// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:just_audio_background/just_audio_background.dart';
import 'screens/home_search_screen.dart';
import 'services/audio_player_service.dart';
import 'services/innertube_client.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  await JustAudioBackground.init(
    androidNotificationChannelId: 'com.mochy.mochymusic.channel.audio',
    androidNotificationChannelName: 'Mochy Music Playback',
    androidNotificationOngoing: true,
  );

  final innerTube = InnerTubeService();
  final audioService = AudioPlayerService(innerTube: innerTube);
  await audioService.initAudioSession();

  runApp(
    MochyApp(
      innerTube: innerTube,
      audioService: audioService,
    ),
  );
}

class MochyApp extends StatelessWidget {
  const MochyApp({
    super.key,
    required this.innerTube,
    required this.audioService,
  });

  final InnerTubeService innerTube;
  final AudioPlayerService audioService;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Mochy Music',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        brightness: Brightness.dark,
        scaffoldBackgroundColor: const Color(0xFF11111B),
        colorScheme: const ColorScheme.dark(
          primary: Color(0xFFCBA6F7),
          secondary: Color(0xFF94E2D5),
          surface: Color(0xFF1E1E2E),
        ),
        appBarTheme: const AppBarTheme(
          backgroundColor: Color(0xFF11111B),
          elevation: 0,
        ),
        useMaterial3: true,
      ),
      home: HomeSearchScreen(
        innerTube: innerTube,
        audioService: audioService,
      ),
    );
  }
}
