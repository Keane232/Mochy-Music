// ignore: deprecated_member_use
import 'package:flutter/material.dart';

class AboutCreditsScreen extends StatelessWidget {
  const AboutCreditsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('About & Credits'),
      ),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: const Color(0xFF1E1E2E),
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: const Color(0xFF313244)),
            ),
            child: const Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Mochy Music (iOS / Flutter)',
                  style: TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w700,
                    color: Colors.white,
                  ),
                ),
                SizedBox(height: 8),
                Text(
                  'Free, open-source music player (GPL-3.0) with zero ads and zero paywalls.',
                  style: TextStyle(color: Color(0xFFBAC2DE), height: 1.4),
                ),
                SizedBox(height: 12),
                Text(
                  'Built on top of Mochy Music by realidkroo (github.com/realidkroo/mochy-music).',
                  style: TextStyle(
                    color: Color(0xFFCBA6F7),
                    fontWeight: FontWeight.w500,
                    height: 1.4,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),
          const Text(
            'Projects That Made Mochy Possible',
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w600,
              color: Color(0xFFCDD6F4),
            ),
          ),
          const SizedBox(height: 12),
          const _CreditTile(
            title: 'Mochy Music',
            subtitle: 'realidkroo · github.com/realidkroo/mochy-music',
          ),
          const _CreditTile(
            title: 'ViviMusic',
            subtitle: 'vivizzz007Z · github.com/vivizzz007/vivi-music (Base app)',
          ),
          const _CreditTile(
            title: 'Metrolist',
            subtitle: 'Mostafa Alagamy · github.com/mostafaalagamy/Metrolist (InnerTube framework)',
          ),
          const _CreditTile(
            title: 'SimpMusic',
            subtitle: 'maxrave-dev · github.com/maxrave-dev/SimpMusic (Lyrics API provider)',
          ),
        ],
      ),
    );
  }
}

class _CreditTile extends StatelessWidget {
  const _CreditTile({
    required this.title,
    required this.subtitle,
  });

  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFF181825),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFF313244)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: const TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w600,
              color: Colors.white,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            subtitle,
            style: const TextStyle(
              fontSize: 13,
              color: Color(0xFFA6ADC8),
            ),
          ),
        ],
      ),
    );
  }
}
