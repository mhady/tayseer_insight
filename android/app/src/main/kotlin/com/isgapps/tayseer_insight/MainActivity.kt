package com.isgapps.tayseer_insight

import com.ryanheise.audioservice.AudioServiceActivity

// AudioServiceActivity lets the background audio service share the Flutter
// engine, so the lock-screen / notification controls reach the running app.
class MainActivity : AudioServiceActivity()
