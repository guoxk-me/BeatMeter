package com.beatmeter.app

import android.content.Context
import android.media.AudioManager
import com.facebook.react.ReactPackage
import com.facebook.react.bridge.NativeModule
import com.facebook.react.bridge.Promise
import com.facebook.react.bridge.ReactApplicationContext
import com.facebook.react.bridge.ReactContextBaseJavaModule
import com.facebook.react.bridge.ReactMethod
import com.facebook.react.uimanager.ViewManager

class MusicPlaybackPackage : ReactPackage {
  override fun createNativeModules(context: ReactApplicationContext): List<NativeModule> =
    listOf(MusicPlaybackModule(context))

  override fun createViewManagers(context: ReactApplicationContext): List<ViewManager<*, *>> = emptyList()
}

class MusicPlaybackModule(context: ReactApplicationContext) : ReactContextBaseJavaModule(context) {
  private val audio = context.getSystemService(Context.AUDIO_SERVICE) as AudioManager

  override fun getName() = "BeatMeterMusicPlayback"

  // The metronome is idle when queried, so existing music can keep its audio focus.
  @ReactMethod
  fun isMusicPlaying(promise: Promise) {
    promise.resolve(audio.isMusicActive)
  }
}
