package com.musicapp.player.playback

import android.content.Context
import android.media.audiofx.Equalizer
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlin.math.ln

/**
 * 7-band EQ (60 Hz to 15 kHz, ±12 dB) with the same presets as the iOS app, applied through
 * [android.media.audiofx.Equalizer] on the player's audio session. Phones expose their own number
 * of hardware bands (usually 5), so the 7-band curve is interpolated onto each device band.
 */
class EqualizerController(context: Context, audioSessionId: Int) {

    enum class Preset(val label: String, val gains: List<Float>) {
        FLAT("Flat", listOf(0f, 0f, 0f, 0f, 0f, 0f, 0f)),
        BASS_BOOST("Bass Boost", listOf(7f, 5.5f, 3f, 0f, -0.5f, 0f, 0.5f)),
        POP("Pop", listOf(-1f, 1.5f, 3.5f, 4f, 2.5f, 0f, -1f)),
        ROCK("Rock", listOf(5f, 3f, -1.5f, -2f, 1f, 3.5f, 5f)),
        VOCAL("Vocal", listOf(-2.5f, -1.5f, 1.5f, 4f, 4.5f, 2.5f, 0f)),
    }

    companion object {
        val frequencies = listOf(60f, 150f, 400f, 1000f, 2400f, 6000f, 15000f)
        const val MAX_DB = 12f
        fun label(hz: Float) = if (hz >= 1000) "${(hz / 1000).let { if (it % 1f == 0f) it.toInt().toString() else it.toString() }}k" else "${hz.toInt()}"
    }

    private val prefs = context.getSharedPreferences("equalizer", Context.MODE_PRIVATE)

    private val _gains = MutableStateFlow(
        prefs.getString("gains", null)?.split(',')?.mapNotNull { it.toFloatOrNull() }?.takeIf { it.size == 7 }
            ?: Preset.FLAT.gains,
    )
    private val _enabled = MutableStateFlow(prefs.getBoolean("enabled", true))
    val gains: StateFlow<List<Float>> = _gains.asStateFlow()
    val enabled: StateFlow<Boolean> = _enabled.asStateFlow()

    private val equalizer: Equalizer? = runCatching { Equalizer(0, audioSessionId) }.getOrNull()

    /** False on devices without a system equalizer. */
    val isAvailable: Boolean get() = equalizer != null

    init {
        apply()
    }

    fun setGain(band: Int, db: Float) {
        if (band !in 0..6) return
        _gains.value = _gains.value.toMutableList().also { it[band] = db.coerceIn(-MAX_DB, MAX_DB) }
        apply()
        save()
    }

    fun applyPreset(preset: Preset) {
        _gains.value = preset.gains
        apply()
        save()
    }

    fun setEnabled(on: Boolean) {
        _enabled.value = on
        apply()
        save()
    }

    fun currentPreset(): Preset? = Preset.entries.firstOrNull { it.gains == _gains.value }

    private fun save() {
        prefs.edit()
            .putString("gains", _gains.value.joinToString(","))
            .putBoolean("enabled", _enabled.value)
            .apply()
    }

    private fun apply() {
        val eq = equalizer ?: return
        runCatching {
            eq.enabled = _enabled.value
            val range = eq.bandLevelRange // millibels, e.g. [-1500, 1500]
            val bands = eq.numberOfBands.toInt()
            for (b in 0 until bands) {
                val centerHz = eq.getCenterFreq(b.toShort()) / 1000f
                val db = curveAt(centerHz)
                val mb = (db * 100).toInt().coerceIn(range[0].toInt(), range[1].toInt())
                eq.setBandLevel(b.toShort(), mb.toShort())
            }
        }
    }

    /** Gain of the 7-band curve at [hz], interpolated on a log-frequency scale. */
    private fun curveAt(hz: Float): Float {
        val g = _gains.value
        if (hz <= frequencies.first()) return g.first()
        if (hz >= frequencies.last()) return g.last()
        val i = frequencies.indexOfLast { it <= hz }
        val lo = frequencies[i]
        val hi = frequencies[i + 1]
        val t = ((ln(hz) - ln(lo)) / (ln(hi) - ln(lo))).toFloat()
        return g[i] + (g[i + 1] - g[i]) * t
    }

    fun release() {
        equalizer?.release()
    }
}
